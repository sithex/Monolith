//! On-demand desktop application enumeration and detached launching (Linux).
//!
//! Reuse the existing gtk::gio dependency, like notifications/effects.rs. GIO owns XDG
//! precedence, nested desktop-file IDs, TryExec and desktop-entry parsing. No hand-rolled
//! Exec parser, recursive filesystem scan, startup enumeration, or background poller.
//!
//! Launch through a transient user scope: ordinary DesktopAppInfo::launch detaches the
//! process but does not guarantee escape from the island's systemd cgroup. `gio launch`
//! still uses GLib's desktop-entry launcher, with the session environment inherited by
//! the scope. No shell and no unscoped fallback. Never use process::run_bounded here:
//! its process-group cleanup would also kill the newly launched application.

use crate::{contract::desktop_apps::DesktopApp, error::IslandError};

/// Match the layout core's current 64-byte embedded-ID limit, with stricter leading bytes.
/// This is a suffixless desktop-file ID, not a path or an option. Do not trim/normalise it.
pub fn valid_desktop_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 64
        && !id.starts_with(['.', '-'])
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"_.-".contains(&b))
}

fn glyph(categories: &str) -> &'static str {
    let has = |category| categories.split(';').any(|value| value == category);
    if has("Audio") || has("Music") || has("Player") {
        "music"
    } else if has("TerminalEmulator") || has("Development") {
        "terminal"
    } else if has("Monitor") || has("System") {
        "monitor"
    } else if has("WebBrowser") || has("Network") || has("Chat") {
        "network"
    } else if has("Video") || has("AudioVideo") || has("Game") {
        "play"
    } else if has("Graphics") || has("Photography") {
        "camera"
    } else if has("Office") || has("TextEditor") {
        "note"
    } else if has("Settings") {
        "settings"
    } else {
        "grid"
    }
}

#[cfg(target_os = "linux")]
mod linux {
    use super::*;
    use std::{
        collections::HashSet,
        ffi::OsString,
        fs,
        os::unix::process::CommandExt,
        path::{Path, PathBuf},
        process::{Command, Stdio},
        time::{Duration, Instant},
    };

    const SYSTEMD_RUN: &str = "/usr/bin/systemd-run";
    const GIO: &str = "/usr/bin/gio";
    const LAUNCH_TIMEOUT: Duration = Duration::from_secs(10);

    fn app_dirs() -> Vec<PathBuf> {
        let mut dirs = Vec::new();
        if let Some(data_home) = std::env::var_os("XDG_DATA_HOME") {
            let p = PathBuf::from(data_home);
            if p.is_absolute() {
                dirs.push(p.join("applications"));
            }
        } else if let Some(home) = std::env::var_os("HOME") {
            dirs.push(PathBuf::from(home).join(".local/share/applications"));
        }
        let data_dirs = std::env::var("XDG_DATA_DIRS")
            .ok()
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| "/usr/local/share:/usr/share".into());
        for entry in data_dirs.split(':') {
            let p = PathBuf::from(entry);
            if p.is_absolute() {
                dirs.push(p.join("applications"));
            }
        }
        dirs
    }

    const MAX_DESKTOP_DEPTH: usize = 8;

    pub(super) fn collect_desktop_files(
        base: &Path,
        dir: &Path,
        depth: usize,
        out: &mut Vec<(String, PathBuf)>,
    ) {
        if depth > MAX_DESKTOP_DEPTH {
            return;
        }
        let Ok(entries) = fs::read_dir(dir) else {
            return;
        };
        for entry in entries.flatten() {
            let Ok(ft) = entry.file_type() else {
                continue;
            };
            let path = entry.path();
            if ft.is_dir() {
                collect_desktop_files(base, &path, depth + 1, out);
            } else if path.extension().is_some_and(|e| e == "desktop")
                && (ft.is_file() || (ft.is_symlink() && path.is_file()))
            {
                if let Ok(rel) = path.strip_prefix(base) {
                    let s = rel.to_string_lossy().replace('/', "-");
                    if let Some(id) = s.strip_suffix(".desktop") {
                        out.push((id.to_owned(), path));
                    }
                }
            }
        }
    }

    fn parse_entry(path: &Path) -> Option<(String, String, bool, bool, String, String, String)> {
        let text = fs::read_to_string(path).ok()?;
        let mut in_main = false;
        let mut entry_type = String::new();
        let mut name = String::new();
        let mut hidden = false;
        let mut nodisplay = false;
        let mut only_show = String::new();
        let mut not_show = String::new();
        let mut categories = String::new();
        for line in text.lines() {
            let line = line.trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            if line.starts_with('[') && line.ends_with(']') {
                in_main = line == "[Desktop Entry]";
                continue;
            }
            if !in_main {
                continue;
            }
            if let Some((k, v)) = line.split_once('=') {
                let k = k.trim();
                let v = v.trim();
                match k {
                    "Type" => entry_type = v.to_owned(),
                    "Name" => name = v.to_owned(),
                    "Hidden" => hidden = v.eq_ignore_ascii_case("true"),
                    "NoDisplay" => nodisplay = v.eq_ignore_ascii_case("true"),
                    "OnlyShowIn" => only_show = v.to_owned(),
                    "NotShowIn" => not_show = v.to_owned(),
                    "Categories" => categories = v.to_owned(),
                    _ => {}
                }
            }
        }
        Some((
            entry_type, name, hidden, nodisplay, only_show, not_show, categories,
        ))
    }

    fn shows_in_current_desktop(only_show: &str, not_show: &str) -> bool {
        let desktops: Vec<String> = std::env::var("XDG_CURRENT_DESKTOP")
            .unwrap_or_default()
            .split(':')
            .filter(|s| !s.is_empty())
            .map(str::to_owned)
            .collect();
        if !only_show.is_empty() {
            let allowed: Vec<&str> = only_show.split(';').filter(|s| !s.is_empty()).collect();
            if !desktops.iter().any(|d| allowed.contains(&d.as_str())) {
                return false;
            }
        }
        if !not_show.is_empty() {
            let blocked: Vec<&str> = not_show.split(';').filter(|s| !s.is_empty()).collect();
            if desktops.iter().any(|d| blocked.contains(&d.as_str())) {
                return false;
            }
        }
        true
    }

    pub(super) fn list() -> Vec<DesktopApp> {
        let mut seen = HashSet::new();
        let mut apps = Vec::new();
        for dir in app_dirs() {
            let mut found = Vec::new();
            collect_desktop_files(&dir, &dir, 0, &mut found);
            for (id, path) in found {
                if !seen.insert(id.clone()) || !valid_desktop_id(&id) {
                    continue;
                }
                let Some((ty, name, hidden, nodisplay, only_show, not_show, categories)) =
                    parse_entry(&path)
                else {
                    continue;
                };
                if ty != "Application"
                    || hidden
                    || nodisplay
                    || name.trim().is_empty()
                    || !shows_in_current_desktop(&only_show, &not_show)
                {
                    continue;
                }
                apps.push(DesktopApp {
                    id,
                    name,
                    glyph: glyph(&categories).to_owned(),
                });
            }
        }
        apps.sort_by_cached_key(|app| (app.name.to_lowercase(), app.id.clone()));
        apps
    }

    fn resolve(id: &str) -> Result<PathBuf, IslandError> {
        if !valid_desktop_id(id) {
            return Err(IslandError::invalid("Invalid desktop application ID"));
        }
        for dir in app_dirs() {
            let mut found = Vec::new();
            collect_desktop_files(&dir, &dir, 0, &mut found);
            if let Some((_, path)) = found.into_iter().find(|(fid, _)| fid == id) {
                if !path.is_absolute()
                    || path.extension().is_none_or(|ext| ext != "desktop")
                    || !path.is_file()
                {
                    continue;
                }
                let (ty, name, hidden, nodisplay, only_show, not_show, _) = parse_entry(&path)
                    .ok_or_else(|| IslandError::unavailable("Desktop application is invalid"))?;
                if ty != "Application"
                    || hidden
                    || nodisplay
                    || name.trim().is_empty()
                    || !shows_in_current_desktop(&only_show, &not_show)
                {
                    return Err(IslandError::unavailable(
                        "Desktop application is not visible",
                    ));
                }
                return Ok(path);
            }
        }
        Err(IslandError::unavailable(
            "Desktop application is not installed",
        ))
    }

    pub(super) fn launch(id: &str) -> Result<(), IslandError> {
        let path = resolve(id)?;
        let mut args: Vec<OsString> = [
            "--user",
            "--scope",
            "--collect",
            "--quiet",
            "--no-ask-password",
            "--expand-environment=no",
            "--",
            GIO,
            "launch",
        ]
        .map(OsString::from)
        .into();
        args.push(path.as_os_str().to_owned());
        let mut command = Command::new(SYSTEMD_RUN);
        command
            .args(args)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null());
        unsafe {
            command.pre_exec(|| {
                if libc::setsid() < 0 {
                    Err(std::io::Error::last_os_error())
                } else {
                    Ok(())
                }
            });
        }
        let mut child = command
            .spawn()
            .map_err(|_| IslandError::unavailable("Desktop application launcher unavailable"))?;
        let started = Instant::now();
        loop {
            match child.try_wait() {
                Ok(Some(status)) => {
                    return if status.success() {
                        Ok(())
                    } else {
                        Err(IslandError::unavailable(
                            "Could not launch desktop application",
                        ))
                    };
                }
                Ok(None) if started.elapsed() < LAUNCH_TIMEOUT => {
                    std::thread::sleep(Duration::from_millis(10));
                }
                result => {
                    let _ = child.kill();
                    let _ = child.wait();
                    return if result.is_err() {
                        Err(IslandError::io(
                            "Cannot wait for desktop application launcher",
                        ))
                    } else {
                        Err(IslandError::timeout(
                            "Desktop application launcher timed out",
                        ))
                    };
                }
            }
        }
    }
}

/// No cache or service initialisation: call this only for an explicitly opened picker.
pub fn list() -> Vec<DesktopApp> {
    #[cfg(target_os = "linux")]
    {
        linux::list()
    }
    #[cfg(not(target_os = "linux"))]
    {
        Vec::new()
    }
}

pub fn launch(id: &str) -> Result<(), IslandError> {
    if !valid_desktop_id(id) {
        return Err(IslandError::invalid("Invalid desktop application ID"));
    }
    #[cfg(target_os = "linux")]
    {
        linux::launch(id)
    }
    #[cfg(not(target_os = "linux"))]
    {
        Err(IslandError::unsupported(
            "Desktop application launching requires Linux",
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn desktop_ids_are_bounded_suffixless_slugs_not_paths_or_options() {
        for id in [
            "spotifast",
            "io.missioncenter.MissionCenter",
            "kde-org.kde.kate",
            "app_2",
        ] {
            assert!(valid_desktop_id(id), "{id}");
        }
        assert!(valid_desktop_id(&"a".repeat(64)));
        for id in [
            "",
            "/absolute",
            "a/b",
            "../escape",
            ".hidden",
            "-option",
            "--help",
            "x y",
            "a;b",
            "a\0b",
            "é",
        ] {
            assert!(!valid_desktop_id(id), "{id:?}");
        }
        assert!(!valid_desktop_id(&"a".repeat(65)));
    }

    #[test]
    fn glyphs_are_a_fixed_island_allowlist() {
        for (categories, expected) in [
            ("Audio;Music;", "music"),
            ("Development;", "terminal"),
            ("System;Monitor;", "monitor"),
            ("Network;", "network"),
            ("Game;", "play"),
            ("Graphics;", "camera"),
            ("Office;", "note"),
            ("Settings;", "settings"),
            ("MadeUp;", "grid"),
        ] {
            assert_eq!(glyph(categories), expected);
        }
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn collect_desktop_files_skips_dir_symlink_loops_caps_depth_and_keeps_file_symlinks() {
        use std::os::unix::fs::symlink;

        let root = crate::services::scratch("desktop-loop");
        let apps = root.join("applications");
        let target_dir = root.join("targets");
        std::fs::create_dir_all(&apps).unwrap();
        std::fs::create_dir_all(&target_dir).unwrap();

        let real_desktop = target_dir.join("real.desktop");
        std::fs::write(
            &real_desktop,
            "[Desktop Entry]\nType=Application\nName=Real\n",
        )
        .unwrap();

        // Symlinked .desktop file must still be collected.
        symlink(&real_desktop, apps.join("linked.desktop")).unwrap();

        // Directory symlink loop must not recurse.
        symlink(&apps, apps.join("loop")).unwrap();
        let sub = apps.join("sub");
        std::fs::create_dir_all(&sub).unwrap();
        symlink(&apps, sub.join("up")).unwrap();

        // Symlinked directory ending in .desktop must not be collected as a file.
        symlink(&sub, apps.join("dirlink.desktop")).unwrap();

        // Depth > 8 must be capped.
        let mut deep = apps.clone();
        for i in 1..=10 {
            deep = deep.join(format!("d{i}"));
        }
        std::fs::create_dir_all(&deep).unwrap();
        std::fs::write(
            deep.join("too-deep.desktop"),
            "[Desktop Entry]\nType=Application\nName=Deep\n",
        )
        .unwrap();

        let mut found = Vec::new();
        linux::collect_desktop_files(&apps, &apps, 0, &mut found);
        let ids: Vec<&str> = found.iter().map(|(id, _)| id.as_str()).collect();
        assert!(
            ids.contains(&"linked"),
            "symlinked .desktop file missing: {ids:?}"
        );
        assert!(
            !ids.contains(&"dirlink"),
            "symlinked dir named .desktop collected: {ids:?}"
        );
        assert!(
            !ids.iter().any(|id| id.contains("too-deep")),
            "depth cap failed: {ids:?}"
        );

        std::fs::remove_dir_all(root).unwrap();
    }
}
