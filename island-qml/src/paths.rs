#[cfg(feature = "test-probes")]
use crate::core::testhooks;
use crate::core::{
    cli::{Cli, TEST_ENV},
    data_dirs::DataDirs,
    error::IslandError,
    paths::{self, Paths},
    services::ServiceConfig,
};
use std::path::{Path, PathBuf};

pub const ENV_DATA_DIR: &str = "MONOLITH_DATA_DIR";
pub const ENV_CONFIG_DIR: &str = "MONOLITH_CONFIG_DIR";
pub const ENV_RUNTIME_DIR: &str = "MONOLITH_RUNTIME_DIR";
pub const ENV_REPO_ROOT: &str = "MONOLITH_REPO_ROOT";
pub const ENV_TEST_MODE: &str = "MONOLITH_TEST_MODE";

#[derive(Debug, Clone)]
pub struct LaunchOptions {
    pub cli: Cli,
    pub test_mode: Option<String>,
    pub data_dir_override: Option<PathBuf>,
    pub config_dir_override: Option<PathBuf>,
    pub runtime_dir_override: Option<PathBuf>,
    pub repo_root_override: Option<PathBuf>,
    pub home: PathBuf,
    pub test_env: Option<String>,
}

impl LaunchOptions {
    pub fn from_env_and_args<I, S>(args: I) -> Result<Self, IslandError>
    where
        I: IntoIterator<Item = S>,
        S: Into<String>,
    {
        let mut forward = Vec::new();
        let mut test_mode = env_nonempty(ENV_TEST_MODE);
        let mut iter = args.into_iter().map(Into::into);
        while let Some(arg) = iter.next() {
            if arg == "--test-mode" {
                let value = iter
                    .next()
                    .ok_or_else(|| IslandError::invalid("--test-mode needs a value"))?;
                test_mode = Some(value);
            } else if let Some(value) = arg.strip_prefix("--test-mode=") {
                test_mode = Some(value.to_owned());
            } else {
                forward.push(arg);
            }
        }
        let test_env = env_nonempty(TEST_ENV);
        let cli = Cli::parse_with_env(forward, test_env.as_deref())?;
        Ok(Self {
            cli,
            test_mode,
            data_dir_override: env_path(ENV_DATA_DIR),
            config_dir_override: env_path(ENV_CONFIG_DIR),
            runtime_dir_override: env_path(ENV_RUNTIME_DIR),
            repo_root_override: env_path(ENV_REPO_ROOT),
            home: env_path("HOME").unwrap_or_else(|| PathBuf::from("/")),
            test_env,
        })
    }

    pub fn resolve(&self) -> Result<(Paths, ServiceConfig), IslandError> {
        let repo_root = self
            .repo_root_override
            .clone()
            .unwrap_or_else(paths::repo_root);
        let mut resolved = if let Some(data_override) = &self.data_dir_override {
            paths::resolve_test_dir(data_override, &repo_root)?
        } else {
            paths::resolve(&self.cli, &repo_root)?
        };
        if let Some(config_override) = &self.config_dir_override {
            resolved.config_dir = if self.cli.test_instance || self.data_dir_override.is_some() {
                paths::resolve_test_dir(config_override, &repo_root)?.data_dir
            } else {
                config_override.clone()
            };
        }
        if let Some(runtime_override) = &self.runtime_dir_override {
            resolved.runtime_dir = if self.cli.test_instance || self.data_dir_override.is_some() {
                paths::resolve_test_dir(runtime_override, &repo_root)?.data_dir
            } else {
                runtime_override.clone()
            };
            resolved.panel_sock = resolved.runtime_dir.join("panel.sock");
            resolved.ingest_sock = resolved.runtime_dir.join("ingest.sock");
            resolved.lock = resolved.runtime_dir.join("island.lock");
        }
        if self.cli.test_instance {
            ensure_not_live_path(&resolved.config_dir, &repo_root)?;
            ensure_not_live_path(&resolved.runtime_dir, &repo_root)?;
        }
        #[cfg(feature = "test-probes")]
        let hooks_on = testhooks::hooks_enabled(&self.cli, self.test_env.as_deref());
        #[cfg(not(feature = "test-probes"))]
        let hooks_on = false;
        let mut cfg =
            ServiceConfig::from_cli(&self.cli, repo_root, resolved.data_dir.clone(), hooks_on);
        cfg.config_dir = resolved.config_dir.clone();
        cfg.home = self.home.clone();
        Ok((resolved, cfg))
    }
}

fn env_nonempty(key: &str) -> Option<String> {
    std::env::var(key).ok().filter(|v| !v.trim().is_empty())
}

fn env_path(key: &str) -> Option<PathBuf> {
    std::env::var_os(key)
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
}

fn ensure_not_live_path(path: &Path, repo_root: &Path) -> Result<(), IslandError> {
    // `resolve_test_dir` already validates paths against live repo dirs and XDG dirs,
    // and this double-checks overrides even if XDG env vars were not overridden.
    let _ = paths::resolve_test_dir(path, repo_root)?;
    let _ = DataDirs::from_env();
    Ok(())
}
