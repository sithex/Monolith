use super::{shared, tauri_host::TauriHost};
use crate::{
    contract::frontend::{Appearance, VisualChanged},
    error::IslandError,
};
use tauri::AppHandle;

#[tauri::command]
#[specta::specta]
pub async fn visual_get(app: AppHandle) -> Result<VisualChanged, IslandError> {
    shared::visual_get(TauriHost(app)).await
}

#[tauri::command]
#[specta::specta]
pub async fn appearance_set(
    app: AppHandle,
    appearance: Appearance,
) -> Result<VisualChanged, IslandError> {
    shared::appearance_set(TauriHost(app), appearance).await
}
