//! Clipboard commands delegate to the shared command implementation.
use super::shared;
use crate::{
    contract::clipboard::{ClipContent, ClipSummary},
    error::IslandError,
    integrations::clipboard::Clipboard,
    state::host::IslandActor,
};
use std::sync::Arc;

#[tauri::command]
#[specta::specta]
pub async fn clipboard_list(
    query: Option<String>,
    limit: u16,
    clipboard: tauri::State<'_, Arc<Clipboard>>,
) -> Result<Vec<ClipSummary>, IslandError> {
    shared::clipboard_list(clipboard.inner().clone(), query, limit).await
}
#[tauri::command]
#[specta::specta]
pub async fn clipboard_get(
    id: String,
    clipboard: tauri::State<'_, Arc<Clipboard>>,
) -> Result<ClipContent, IslandError> {
    shared::clipboard_get(clipboard.inner().clone(), id).await
}
#[tauri::command]
#[specta::specta]
pub async fn clipboard_copy(
    id: String,
    clipboard: tauri::State<'_, Arc<Clipboard>>,
) -> Result<(), IslandError> {
    shared::clipboard_copy(clipboard.inner().clone(), id).await
}
#[tauri::command]
#[specta::specta]
pub async fn clipboard_pin(
    id: String,
    pinned: bool,
    clipboard: tauri::State<'_, Arc<Clipboard>>,
) -> Result<(), IslandError> {
    shared::clipboard_pin(clipboard.inner().clone(), id, pinned).await
}
#[tauri::command]
#[specta::specta]
pub async fn clipboard_delete(
    id: String,
    clipboard: tauri::State<'_, Arc<Clipboard>>,
) -> Result<(), IslandError> {
    shared::clipboard_delete(clipboard.inner().clone(), id).await
}
#[tauri::command]
#[specta::specta]
pub async fn clipboard_clear(
    clipboard: tauri::State<'_, Arc<Clipboard>>,
) -> Result<(), IslandError> {
    shared::clipboard_clear(clipboard.inner().clone()).await
}
#[tauri::command]
#[specta::specta]
pub async fn clipboard_set_paused(
    paused: bool,
    actor: tauri::State<'_, IslandActor>,
) -> Result<(), IslandError> {
    shared::clipboard_set_paused(&actor.handle, paused).await
}
