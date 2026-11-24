//! Tauri commands (SPEC §4.3). Blocking work always runs on `spawn_blocking`; every command
//! returns `Result<_, IslandError>`. Keep `lib.rs::specta_builder`, `build.rs::COMMANDS` and
//! `permissions/island.toml` in sync (`command_lists_match` fails otherwise).

#[cfg(feature = "tauri-app")]
pub mod agent_live;
#[cfg(feature = "tauri-app")]
pub mod ai;
#[cfg(feature = "tauri-app")]
pub mod approvals;
pub mod apps;
#[cfg(feature = "tauri-app")]
pub mod claude_code;
#[cfg(feature = "tauri-app")]
pub mod clipboard;
#[cfg(feature = "tauri-app")]
pub mod controls;
#[cfg(feature = "tauri-app")]
pub mod desktop_apps;
pub mod fonts;
#[cfg(feature = "tauri-app")]
pub mod frontend;
pub mod island;
#[cfg(feature = "tauri-app")]
pub mod managed;
#[cfg(feature = "tauri-app")]
pub mod media;
#[cfg(feature = "tauri-app")]
pub mod notifications;
#[cfg(feature = "tauri-app")]
pub mod probe;
pub mod settings;
#[cfg(feature = "tauri-app")]
pub mod system;
pub mod terminal;
#[cfg(feature = "tauri-app")]
pub mod voice;
pub mod workspace;

pub mod shared;
#[cfg(feature = "tauri-app")]
pub mod tauri_host;

use crate::error::IslandError;

/// Run blocking work off the async runtime and flatten the join error.
pub async fn blocking<T, F>(work: F) -> Result<T, IslandError>
where
    T: Send + 'static,
    F: FnOnce() -> Result<T, IslandError> + Send + 'static,
{
    crate::runtime::spawn_blocking(work)
        .await
        .map_err(|e| IslandError::internal(format!("worker failed: {e}")))?
}
