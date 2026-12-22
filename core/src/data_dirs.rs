//! Where saved data lives: the XDG config and state folders. Sockets, locks and other runtime
//! files stay in the checkout's runtime folder (see `paths`).
use std::{
    fs, io,
    os::unix::fs::{DirBuilderExt, MetadataExt, PermissionsExt},
    path::{Path, PathBuf},
};

/// Saved preferences, kept in the config folder; everything else belongs to the state folder.
pub const CONFIG_FILES: [&str; 3] = ["settings.json", "layout.json", "appearance.json"];

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DataDirs {
    pub config: PathBuf,
    pub state: PathBuf,
}

impl DataDirs {
    /// XDG values must be absolute. No IO, so callers/tests can supply their own environment.
    pub fn resolve(home: &Path, config: Option<&Path>, state: Option<&Path>) -> Self {
        let base = |value: Option<&Path>, default: &str| {
            value
                .filter(|p| p.is_absolute())
                .map(Path::to_path_buf)
                .unwrap_or_else(|| home.join(default))
                .join("monolith")
        };
        Self {
            config: base(config, ".config"),
            state: base(state, ".local/state"),
        }
    }

    pub fn from_env() -> Self {
        let home = std::env::var_os("HOME")
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
            .unwrap_or_else(|| PathBuf::from("/"));
        let config = std::env::var_os("XDG_CONFIG_HOME").map(PathBuf::from);
        let state = std::env::var_os("XDG_STATE_HOME").map(PathBuf::from);
        Self::resolve(&home, config.as_deref(), state.as_deref())
    }
}

pub(crate) fn private_dir(dir: &Path) -> io::Result<()> {
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(dir)?;
    let m = fs::symlink_metadata(dir)?;
    // SAFETY: geteuid has no preconditions.
    if !m.is_dir() || m.uid() != unsafe { libc::geteuid() } {
        return Err(io::Error::other(
            "Directory is not a real directory owned by this user",
        ));
    }
    fs::set_permissions(dir, fs::Permissions::from_mode(0o700))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{paths::prepare_live_dirs, services::scratch, singleton::InstanceGuard};
    use std::process::Command;

    /// A child spawned by one test briefly holds a copy of every open descriptor, which can make
    /// a lock another test just released look held. The test that re-takes a lock and the test
    /// that spawns children here run one at a time.
    fn test_serial() -> std::sync::MutexGuard<'static, ()> {
        static SERIAL: std::sync::Mutex<()> = std::sync::Mutex::new(());
        SERIAL.lock().unwrap_or_else(|e| e.into_inner())
    }

    #[test]
    fn startup_creates_private_xdg_dirs_and_no_runtime_dir() {
        let root = scratch("xdg-fresh");
        let runtime = root.join("repo/.island-data-overlay");
        let dirs = DataDirs::resolve(&root, None, None);
        let paths = prepare_live_dirs(dirs.clone(), runtime.clone()).unwrap();
        assert_eq!(paths.config_dir, dirs.config);
        assert_eq!(paths.data_dir, dirs.state);
        assert_eq!(paths.status, dirs.state.join("status.json"));
        assert_eq!(paths.panel_sock, runtime.join("panel.sock"));
        assert!(!runtime.exists());
        for dir in [&dirs.config, &dirs.state] {
            assert_eq!(fs::metadata(dir).unwrap().mode() & 0o777, 0o700);
            assert_eq!(fs::read_dir(dir).unwrap().count(), 0);
        }
        fs::remove_dir_all(root).unwrap();
    }

    /// Files the app writes into the runtime folder (the click sound was the one that broke
    /// this) must never send a later start anywhere but the XDG folders, nor be touched by it.
    #[test]
    fn a_second_start_uses_xdg_whatever_the_runtime_folder_holds() {
        let root = scratch("xdg-second-start");
        let runtime = root.join("repo/.island-data-overlay");
        let dirs = DataDirs::resolve(&root, None, None);
        let first = prepare_live_dirs(dirs.clone(), runtime.clone()).unwrap();
        for name in CONFIG_FILES {
            fs::write(first.config_dir.join(name), "saved").unwrap();
        }
        private_dir(&runtime).unwrap();
        // The click sound, plus an old install's own preferences.
        for name in ["click.wav", "settings.json"] {
            fs::write(runtime.join(name), "left alone").unwrap();
        }
        let second = prepare_live_dirs(dirs.clone(), runtime.clone()).unwrap();
        assert_eq!(second, first);
        for name in CONFIG_FILES {
            assert_eq!(fs::read(dirs.config.join(name)).unwrap(), b"saved");
        }
        for name in ["click.wav", "settings.json"] {
            assert_eq!(fs::read(runtime.join(name)).unwrap(), b"left alone");
        }
        assert_eq!(fs::read_dir(&runtime).unwrap().count(), 2);
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn an_unusable_xdg_folder_is_an_error_naming_it() {
        let root = scratch("xdg-unusable");
        let dirs = DataDirs::resolve(&root, None, None);
        fs::create_dir_all(dirs.state.parent().unwrap()).unwrap();
        fs::write(&dirs.state, "a file").unwrap();
        let error = prepare_live_dirs(dirs.clone(), root.join("run")).unwrap_err();
        assert!(
            error.message.contains(&dirs.state.display().to_string()),
            "{}",
            error.message
        );
        assert_eq!(fs::read(&dirs.state).unwrap(), b"a file");
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn rust_and_python_resolvers_agree_for_same_environment() {
        let _serial = test_serial();
        let root = scratch("xdg-python");
        let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("..");
        let client = repo.join("island/anchor-client.py");
        let absolute = (root.join("custom-config"), root.join("custom-state"));
        for (config, state) in [
            (None, None),
            (
                Some(Path::new("relative")),
                Some(Path::new("also-relative")),
            ),
            (Some(Path::new("")), Some(Path::new(""))),
            (Some(absolute.0.as_path()), Some(absolute.1.as_path())),
        ] {
            let dirs = DataDirs::resolve(&root, config, state);
            let mut command = Command::new("/usr/bin/python3");
            command
                .args(["-I", "-S", "-c", "import runpy,sys; m=runpy.run_path(sys.argv[1]); print(*m['resolve_data_dirs'](root=sys.argv[2]), sep='\\n')"])
                .arg(&client)
                .arg(root.join("repo"))
                .env_clear()
                .env("PATH", "/usr/bin:/bin")
                .env("HOME", &root);
            if let Some(config) = config {
                command.env("XDG_CONFIG_HOME", config);
            }
            if let Some(state) = state {
                command.env("XDG_STATE_HOME", state);
            }
            let output = command.output().unwrap();
            assert!(
                output.status.success(),
                "python: {}",
                String::from_utf8_lossy(&output.stderr)
            );
            assert_eq!(
                String::from_utf8(output.stdout).unwrap(),
                format!(
                    "{}\n{}\n{}\n",
                    dirs.config.display(),
                    dirs.state.display(),
                    root.join("repo/.island-data-overlay").display()
                )
            );
        }
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn explicit_test_instance_keeps_all_paths_in_scratch_and_leaves_the_checkout_untouched() {
        let root = scratch("xdg-test-isolation");
        let runtime = root.join("repo/.island-data-overlay");
        private_dir(&runtime).unwrap();
        fs::write(runtime.join("settings.json"), "live").unwrap();
        let instance = root.join("instance");
        let cli = crate::cli::Cli {
            test_instance: true,
            data_dir: Some(instance.clone()),
            ..Default::default()
        };
        let paths = crate::paths::resolve(&cli, &root.join("repo")).unwrap();
        assert_eq!(paths.data_dir, instance);
        assert_eq!(paths.config_dir, instance);
        assert_eq!(paths.runtime_dir, instance);
        assert_eq!(fs::read_dir(runtime).unwrap().count(), 1);
        assert_eq!(fs::read_dir(instance).unwrap().count(), 0);
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn test_resolver_refuses_xdg_directories_and_symlink_aliases() {
        let root = scratch("xdg-test-refusal");
        let dirs = DataDirs::resolve(&root, None, None);
        private_dir(&dirs.config).unwrap();
        private_dir(&dirs.state).unwrap();
        for dir in [&dirs.config, &dirs.state] {
            assert!(crate::paths::refuses_xdg_test_dir(dir, &dirs));
            assert!(crate::paths::refuses_xdg_test_dir(
                &dir.join("nested"),
                &dirs
            ));
        }
        assert!(!crate::paths::refuses_xdg_test_dir(
            &root.join("scratch"),
            &dirs
        ));
        let alias = root.join("state-alias");
        std::os::unix::fs::symlink(&dirs.state, &alias).unwrap();
        let resolved = crate::paths::canonical_lenient(&alias.join("nested")).unwrap();
        assert!(crate::paths::refuses_xdg_test_dir(&resolved, &dirs));
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn different_checkouts_cannot_own_shared_state_simultaneously() {
        let _serial = test_serial();
        let root = scratch("xdg-ownership");
        let state = root.join("state");
        private_dir(&state).unwrap();
        let a = root.join("checkout-a");
        let b = root.join("checkout-b");
        let first = InstanceGuard::acquire_with_status(&a, &state).unwrap();
        assert!(InstanceGuard::acquire_with_status(&b, &state).is_err());
        drop(first);
        assert!(InstanceGuard::acquire_with_status(&b, &state).is_ok());
        fs::remove_dir_all(root).unwrap();
    }
}
