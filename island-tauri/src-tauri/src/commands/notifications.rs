use super::shared;
use crate::{
    contract::notify::IslandNotification, error::IslandError,
    integrations::notifications::hub::Notifications,
};
#[tauri::command]
#[specta::specta]
pub async fn notifications_list(
    notifications: crate::commands::managed::Managed<'_, Notifications>,
) -> Result<Vec<IslandNotification>, IslandError> {
    shared::notifications_list(&notifications).await
}
#[tauri::command]
#[specta::specta]
pub async fn notifications_dismiss(
    id: String,
    notifications: crate::commands::managed::Managed<'_, Notifications>,
) -> Result<(), IslandError> {
    shared::notifications_dismiss(&notifications, id).await
}
#[tauri::command]
#[specta::specta]
pub async fn notifications_clear(
    notifications: crate::commands::managed::Managed<'_, Notifications>,
) -> Result<(), IslandError> {
    shared::notifications_clear(&notifications).await
}

/// Settings → Notifications: the sound-theme ids installed here, for the sound picker.
#[tauri::command]
#[specta::specta]
pub async fn notification_sounds() -> Result<Vec<String>, IslandError> {
    shared::notification_sounds().await
}
/// Settings → Notifications: play a sound once so the user can hear a choice ("" = default).
#[tauri::command]
#[specta::specta]
pub async fn notification_sound_preview(id: String) -> Result<(), IslandError> {
    shared::notification_sound_preview(id).await
}
