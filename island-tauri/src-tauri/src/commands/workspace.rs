//! Thin IPC adapters. Launcher commit uses the shared settings transaction.
#[cfg(feature = "tauri-app")]
use super::{shared, tauri_host::TauriHost};
#[cfg(feature = "tauri-app")]
use crate::{
    contract::{settings::ObjectOnly, workspace::*},
    error::IslandError,
    services::{workspace::WorkspaceService, Services},
    window::ISLAND_LABEL,
};
use std::future::Future;
#[cfg(feature = "tauri-app")]
use std::sync::Arc;
#[cfg(feature = "tauri-app")]
use tauri::Manager;
#[cfg(feature = "tauri-app")]
use tauri_specta::Event;

static SETTINGS_GATE: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());
tokio::task_local! { static SETTINGS_TRANSACTION: (); }

/// settings_patch takes this guard too. The only re-entry is its direct call from a scoped
/// launcher transaction, on the same task. Spawned tasks never inherit the scope.
pub async fn settings_guard() -> Option<tokio::sync::MutexGuard<'static, ()>> {
    if SETTINGS_TRANSACTION.try_with(|()| ()).is_ok() {
        None
    } else {
        Some(SETTINGS_GATE.lock().await)
    }
}
pub async fn serialized_settings<F: Future>(future: F) -> F::Output {
    let _guard = SETTINGS_GATE.lock().await;
    SETTINGS_TRANSACTION.scope((), future).await
}

#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn launcher_get(app: tauri::AppHandle) -> Result<LauncherChanged, IslandError> {
    shared::launcher_get(TauriHost(app)).await
}

#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn launcher_command(
    op: ObjectOnly<LauncherOp>,
    app: tauri::AppHandle,
) -> Result<LauncherChanged, IslandError> {
    shared::launcher_command(TauriHost(app), op.0).await
}

#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn layout_get(
    workspace: tauri::State<'_, Arc<WorkspaceService>>,
) -> Result<LayoutChanged, IslandError> {
    shared::layout_get(workspace.inner().clone()).await
}

#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn layout_command(
    op: ObjectOnly<LayoutOp>,
    app: tauri::AppHandle,
) -> Result<LayoutChanged, IslandError> {
    shared::layout_command(TauriHost(app), op.0).await
}

#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn layout_geometry(
    query: ObjectOnly<LayoutGeometryQuery>,
    workspace: tauri::State<'_, Arc<WorkspaceService>>,
) -> Result<LayoutGeometry, IslandError> {
    shared::layout_geometry(workspace.inner().clone(), query.0).await
}

/// External registry changes invalidate the edit draft and publish a fresh authoritative value.
/// Delayed settings wakeups sample current state rather than replaying an obsolete registry.
#[cfg(feature = "tauri-app")]
pub fn publish(app: &tauri::AppHandle) {
    if app.state::<Services>().runtime.ui != crate::contract::island::UiKind::Island {
        return;
    }
    let app = app.clone();
    tauri::async_runtime::spawn(async move {
        match launcher_get(app.clone()).await {
            Ok(snapshot) => {
                if let Err(error) = snapshot.emit_to(&app, ISLAND_LABEL) {
                    tracing::warn!(%error, "LauncherChanged emit failed");
                }
            }
            Err(error) => tracing::warn!(%error, "Launcher snapshot unavailable"),
        }
    });
}
