use super::shared;
use crate::{contract::desktop_apps::DesktopApp, error::IslandError};

/// Enumerate only when the action picker opens; no startup hook, watcher, or polling task.
#[tauri::command]
#[specta::specta]
pub async fn desktop_apps_list() -> Result<Vec<DesktopApp>, IslandError> {
    shared::desktop_apps_list().await
}

/// Request an installed application launch, not arbitrary command execution.
#[tauri::command]
#[specta::specta]
pub async fn desktop_app_launch(desktop_id: String) -> Result<(), IslandError> {
    shared::desktop_app_launch(desktop_id).await
}
