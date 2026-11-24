//! Controls IPC adapters; all subsystem behavior is shared.
use crate::{
    contract::{
        controls::{
            AgentsChanged, BrightnessChanged, BrightnessOp, MixerChanged, MixerOp, TogglesChanged,
            TogglesOp, UpdateManager, UpdatesChanged,
        },
        settings::ObjectOnly,
        tiles::{TilesChanged, TilesOp},
    },
    error::IslandError,
    integrations::system_services::SystemServices,
};
use std::sync::Arc;
#[tauri::command]
#[specta::specta]
pub async fn agents_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<AgentsChanged, IslandError> {
    super::shared::agents_get(&system).await
}
#[tauri::command]
#[specta::specta]
pub async fn brightness_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<BrightnessChanged, IslandError> {
    super::shared::brightness_get(&system).await
}
#[tauri::command]
#[specta::specta]
pub async fn brightness_command(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    op: ObjectOnly<BrightnessOp>,
) -> Result<BrightnessChanged, IslandError> {
    super::shared::brightness_command(&system, op.0).await
}
#[tauri::command]
#[specta::specta]
pub async fn mixer_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<MixerChanged, IslandError> {
    super::shared::mixer_get(&system).await
}
#[tauri::command]
#[specta::specta]
pub async fn mixer_command(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    op: ObjectOnly<MixerOp>,
) -> Result<MixerChanged, IslandError> {
    super::shared::mixer_command(&system, op.0).await
}
#[tauri::command]
#[specta::specta]
pub async fn toggles_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<TogglesChanged, IslandError> {
    super::shared::toggles_get(&system).await
}
#[tauri::command]
#[specta::specta]
pub async fn toggles_command(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    op: ObjectOnly<TogglesOp>,
) -> Result<TogglesChanged, IslandError> {
    super::shared::toggles_command(&system, op.0).await
}
#[tauri::command]
#[specta::specta]
pub async fn updates_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<UpdatesChanged, IslandError> {
    super::shared::updates_get(&system).await
}
#[tauri::command]
#[specta::specta]
pub async fn updates_refresh(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<UpdatesChanged, IslandError> {
    super::shared::updates_refresh(&system).await
}
/// Opens Konsole running the full upgrade for `manager`; the list is re-checked once the
/// window closes. Returns as soon as the window is open.
#[tauri::command]
#[specta::specta]
pub async fn updates_install(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    manager: UpdateManager,
) -> Result<bool, IslandError> {
    super::shared::updates_install(&system, manager).await
}
#[tauri::command]
#[specta::specta]
pub async fn tiles_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<TilesChanged, IslandError> {
    super::shared::tiles_get(&system).await
}
#[tauri::command]
#[specta::specta]
pub async fn tiles_command(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    op: ObjectOnly<TilesOp>,
) -> Result<TilesChanged, IslandError> {
    super::shared::tiles_command(&system, op.0).await
}
