//! Tray action mapping and autostart helpers (mirrored from `island-tauri/src-tauri/src/tray.rs`).
use crate::core::contract::island::{IslandMode, IslandState, UiIntent};
use std::{
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

pub const TRAY_ICON_PNG: &[u8] = include_bytes!("../../island-tauri/src-tauri/icons/tray.png");

pub fn action(id: &str, state: &IslandState) -> Option<UiIntent> {
    Some(match id {
        "toggle" => {
            if state.mode == IslandMode::Still {
                UiIntent::Pin
            } else {
                UiIntent::Collapse
            }
        }
        "dnd" => UiIntent::SetDnd { on: !state.dnd },
        "restart" => UiIntent::RestartTerminal,
        "quit" => UiIntent::Quit,
        _ => return None,
    })
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SystemAction {
    RestartApp,
    RestartPlasma,
    OpenFolder,
    OpenData,
    ViewLog,
    Autostart,
}

pub fn system_action(id: &str) -> Option<SystemAction> {
    Some(match id {
        "restart-app" => SystemAction::RestartApp,
        "restart-plasma" => SystemAction::RestartPlasma,
        "open-folder" => SystemAction::OpenFolder,
        "open-data" => SystemAction::OpenData,
        "view-log" => SystemAction::ViewLog,
        "autostart" => SystemAction::Autostart,
        _ => return None,
    })
}

pub fn autostart_file() -> Option<PathBuf> {
    let config = std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))?;
    Some(config.join("autostart/hermes-island.desktop"))
}

pub fn autostart_enabled(text: Option<&str>) -> bool {
    text.is_some_and(|t| {
        !t.lines()
            .any(|l| l.trim().eq_ignore_ascii_case("hidden=true"))
    })
}

pub fn autostart_entry(root: &Path) -> String {
    format!(
        "[Desktop Entry]\nType=Application\nName=Monolith\nComment=Monolith dynamic island overlay\n\
         Exec=\"{}/island-qml/scripts/run-qml.sh\" --overlay --ui island\nPath={}\nTerminal=false\n\
         X-KDE-autostart-phase=2\n",
        root.display(),
        root.display()
    )
}

pub fn current_autostart_enabled() -> bool {
    autostart_enabled(
        autostart_file()
            .and_then(|p| std::fs::read_to_string(p).ok())
            .as_deref(),
    )
}

pub fn set_autostart(on: bool, root: &Path) -> std::io::Result<()> {
    let path = autostart_file().ok_or_else(|| std::io::Error::other("no config directory"))?;
    if on {
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir)?;
        }
        std::fs::write(&path, autostart_entry(root))
    } else {
        match std::fs::read_to_string(&path) {
            Ok(text) => {
                let mut kept: Vec<&str> = text
                    .lines()
                    .filter(|l| !l.trim().to_ascii_lowercase().starts_with("hidden="))
                    .collect();
                kept.push("Hidden=true");
                std::fs::write(&path, kept.join("\n") + "\n")
            }
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
            Err(e) => Err(e),
        }
    }
}

fn launch_detached(argv: &[String], unit: Option<&str>) -> std::io::Result<u32> {
    let mut command = Command::new("systemd-run");
    command.args(["--user", "--scope", "--collect", "--quiet"]);
    if let Some(unit) = unit {
        command.arg(format!("--unit={unit}"));
    }
    command.arg("--").args(argv);
    let spawned = command
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .or_else(|_| {
            Command::new(&argv[0])
                .args(&argv[1..])
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .spawn()
        })?;
    let pid = spawned.id();
    std::thread::spawn(move || {
        let mut child = spawned;
        let _ = child.wait();
    });
    Ok(pid)
}

fn cgroup_of(pid: u32) -> Option<String> {
    std::fs::read_to_string(format!("/proc/{pid}/cgroup")).ok()
}

fn command_on_path(name: &str) -> bool {
    #[cfg(unix)]
    use std::os::unix::fs::PermissionsExt;

    let Some(path_var) = std::env::var_os("PATH") else {
        return false;
    };
    std::env::split_paths(&path_var).any(|dir| {
        let candidate = dir.join(name);
        let Ok(meta) = std::fs::metadata(&candidate) else {
            return false;
        };
        if !meta.is_file() {
            return false;
        }
        #[cfg(unix)]
        {
            meta.permissions().mode() & 0o111 != 0
        }
        #[cfg(not(unix))]
        {
            true
        }
    })
}

fn view_log_argv(log: &Path) -> Vec<String> {
    let log_str = log.display().to_string();
    if command_on_path("konsole") {
        vec![
            "konsole".into(),
            "--separate".into(),
            "-p".into(),
            "tabtitle=Monolith log".into(),
            "-e".into(),
            "tail".into(),
            "-n".into(),
            "300".into(),
            "-F".into(),
            log_str,
        ]
    } else if let Some(term) = std::env::var("TERMINAL")
        .ok()
        .map(|t| t.trim().to_owned())
        .filter(|t| !t.is_empty())
    {
        vec![
            term,
            "-e".into(),
            "tail".into(),
            "-n".into(),
            "300".into(),
            "-F".into(),
            log_str,
        ]
    } else {
        vec!["xdg-open".into(), log_str]
    }
}

pub fn run_system_action(
    act: SystemAction,
    repo_root: &Path,
    data_dir: &Path,
    quit: impl FnOnce(),
) -> Result<(), String> {
    let s = |p: &Path| p.display().to_string();
    match act {
        SystemAction::RestartApp => {
            // Mirrors island-tauri tray.rs:155-196: relaunch through the launcher script (never
            // current_exe(), which reads "<path> (deleted)" after a rebuild), then quit this
            // instance once the helper has left our cgroup.
            let pid = std::process::id();
            let run = repo_root.join("island-qml/scripts/run-qml.sh");
            if !run.is_file() {
                return Err(format!("{} missing", run.display()));
            }
            let mut argv = vec![
                "/bin/sh".to_owned(),
                "-c".to_owned(),
                // Wait (bounded) for this instance to release its locks, then relaunch.
                "i=0; while kill -0 \"$1\" 2>/dev/null && [ $i -lt 150 ]; do sleep 0.2; i=$((i+1)); done; shift; exec \"$@\"".to_owned(),
                "monolith-relaunch".to_owned(),
                pid.to_string(),
                s(&run),
            ];
            argv.extend(std::env::args().skip(1));
            let ours = cgroup_of(pid);
            let stamp = std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map(|d| d.as_secs())
                .unwrap_or(0);
            let helper = launch_detached(&argv, Some(&format!("monolith-qml-{pid}-{stamp}")))
                .map_err(|e| format!("relaunch helper: {e}"))?;
            // Quit only after the helper has left our cgroup, or a service-managed instance
            // would take it down on exit.
            let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
            while std::time::Instant::now() < deadline {
                let theirs = cgroup_of(helper);
                if theirs.is_some() && theirs != ours {
                    break;
                }
                std::thread::sleep(std::time::Duration::from_millis(50));
            }
            quit();
            Ok(())
        }
        SystemAction::RestartPlasma => launch_detached(
            &[
                "systemctl".into(),
                "--user".into(),
                "restart".into(),
                "plasma-plasmashell.service".into(),
            ],
            None,
        )
        .map(drop)
        .map_err(|e| e.to_string()),
        SystemAction::OpenFolder => launch_detached(&["xdg-open".into(), s(repo_root)], None)
            .map(drop)
            .map_err(|e| e.to_string()),
        SystemAction::OpenData => launch_detached(&["xdg-open".into(), s(data_dir)], None)
            .map(drop)
            .map_err(|e| e.to_string()),
        SystemAction::ViewLog => {
            launch_detached(&view_log_argv(&data_dir.join("monolith.log")), None)
                .map(drop)
                .map_err(|e| e.to_string())
        }
        SystemAction::Autostart => {
            let now = current_autostart_enabled();
            set_autostart(!now, repo_root).map_err(|e| e.to_string())
        }
    }
}

pub fn tooltip_text(state: &IslandState) -> String {
    format!("Monolith — {} unread", state.unread)
}

pub fn handle_tray_click(host: &std::sync::Arc<crate::host::AppHost>, id: &str) {
    let state = host.actor.handle.state();
    if id == "game-mode" {
        let host = std::sync::Arc::clone(host);
        let cmd_host = crate::host::QmlCommandHost(host);
        let next = !state.game_mode;
        crate::core::runtime::spawn(async move {
            let patch = crate::core::contract::settings::SettingsPatch {
                game_mode: Some(next),
                ..Default::default()
            };
            if let Err(error) = crate::core::commands::shared::settings_patch(cmd_host, patch).await
            {
                tracing::warn!(%error, "Tray game-mode toggle failed");
            }
        });
        return;
    }
    if let Some(intent) = action(id, &state) {
        let actor = host.actor.handle.clone();
        crate::core::runtime::spawn(async move {
            if let Err(error) = actor.dispatch(intent.into()).await {
                tracing::warn!(%error, "Tray action failed");
            }
        });
        return;
    }
    if let Some(sys_act) = system_action(id) {
        let repo_root = crate::core::paths::repo_root();
        let data_dir = host.paths.data_dir.clone();
        let actor = host.actor.handle.clone();
        std::thread::spawn(move || {
            let quit = move || {
                crate::core::runtime::spawn(async move {
                    if let Err(error) = actor.dispatch(UiIntent::Quit.into()).await {
                        tracing::warn!(%error, "Tray restart quit failed");
                    }
                });
            };
            if let Err(error) = run_system_action(sys_act, &repo_root, &data_dir, quit) {
                tracing::warn!(%error, "Tray system action failed");
            }
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::contract::island::IslandView;

    #[test]
    fn tray_actions_map_to_intents_and_system_actions() {
        let mut st = IslandState {
            rev: 1,
            mode: IslandMode::Still,
            view: IslandView::Terminal,
            hover_cause: None,
            dnd: false,
            unread: 3,
            terminal_started: false,
            game_mode: false,
        };
        assert!(matches!(action("toggle", &st), Some(UiIntent::Pin)));
        st.mode = IslandMode::Large;
        assert!(matches!(action("toggle", &st), Some(UiIntent::Collapse)));
        assert!(matches!(
            action("dnd", &st),
            Some(UiIntent::SetDnd { on: true })
        ));
        assert!(matches!(
            action("restart", &st),
            Some(UiIntent::RestartTerminal)
        ));
        assert!(matches!(action("quit", &st), Some(UiIntent::Quit)));
        assert!(action("unknown", &st).is_none());
        assert_eq!(tooltip_text(&st), "Monolith — 3 unread");

        assert_eq!(system_action("restart-app"), Some(SystemAction::RestartApp));
        assert_eq!(system_action("autostart"), Some(SystemAction::Autostart));
        assert_eq!(system_action("quit"), None);
    }

    #[test]
    fn autostart_entry_toggles_cleanly() {
        assert!(!autostart_enabled(None));
        let entry = autostart_entry(Path::new("/opt/Monolith"));
        assert!(entry.contains(
            "Exec=\"/opt/Monolith/island-qml/scripts/run-qml.sh\" --overlay --ui island"
        ));
        assert!(autostart_enabled(Some(&entry)));
        assert!(!autostart_enabled(Some("Hidden=true\n")));
    }
}
