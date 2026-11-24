//! App commands: bounded typed inputs; all filesystem/subprocess work uses blocking workers.
use crate::{contract::apps::*, error::IslandError};
#[cfg(feature = "tauri-app")]
use crate::{contract::settings::ObjectOnly, integrations::system_services::SystemServices};
#[cfg(feature = "tauri-app")]
use std::sync::Arc;

pub fn validate_transfer_id(id: &str) -> Result<(), IslandError> {
    if id.is_empty() || id.len() > 512 {
        return Err(IslandError::invalid("Invalid transfer id"));
    }
    Ok(())
}

pub fn validate_shelf_op(op: &ShelfOp) -> Result<(), IslandError> {
    if let ShelfOp::Open { id } | ShelfOp::Reveal { id } | ShelfOp::Remove { id } = op {
        if id.is_empty() || id.len() > 3 * crate::integrations::shelf::core::MAX_URI_BYTES {
            return Err(IslandError::invalid("Invalid shelf item"));
        }
    }
    Ok(())
}

pub fn validate_calendar_query(q: &CalendarQuery) -> Result<(), IslandError> {
    if !q.start_s.is_finite()
        || !q.end_s.is_finite()
        || q.start_s.fract() != 0.
        || q.end_s.fract() != 0.
        || q.start_s.abs() > 253_402_300_800.
        || q.end_s.abs() > 253_402_300_800.
        || q.local_offset_s.unsigned_abs() > 86400
    {
        return Err(IslandError::invalid("Invalid calendar window"));
    }
    Ok(())
}

pub fn validate_calendar_url(url: Option<&str>) -> Result<(), IslandError> {
    if url.is_some_and(|u| u.len() > crate::integrations::calendar::URL_CAP) {
        return Err(IslandError::invalid("Calendar URL too long"));
    }
    Ok(())
}

#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn timer_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<TimerChanged, IslandError> {
    super::shared::timer_get(&system).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn timer_command(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    op: TimerOp,
) -> Result<TimerChanged, IslandError> {
    super::shared::timer_command(&system, op).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn scratchpad_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<ScratchpadChanged, IslandError> {
    super::shared::scratchpad_get(&system).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn scratchpad_command(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    op: ScratchpadOp,
) -> Result<ScratchpadChanged, IslandError> {
    super::shared::scratchpad_command(&system, op).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn downloads_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<DownloadsChanged, IslandError> {
    super::shared::downloads_get(&system).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn downloads_open(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    name: String,
    op: OpenDownload,
) -> Result<(), IslandError> {
    super::shared::downloads_open(&system, name, op).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn transfers_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<TransfersChanged, IslandError> {
    super::shared::transfers_get(&system).await
}
/// "Show in folder" for a running KDE file job; the folder comes from the job, not the page.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn transfer_reveal(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    id: String,
) -> Result<(), IslandError> {
    super::shared::transfer_reveal(&system, id).await
}
/// The drop shelf (paths parked from the notch), each re-checked on disk.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn shelf_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<ShelfChanged, IslandError> {
    super::shared::shelf_get(&system).await
}
/// Open / Reveal / Remove / Clear. Items are named by id; the path comes from the shelf.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn shelf_command(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    op: ShelfOp,
) -> Result<ShelfChanged, IslandError> {
    super::shared::shelf_command(&system, op).await
}
/// Autoclicker settings, run state and hotkey status.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn autoclicker_get(
    system: tauri::State<'_, Arc<SystemServices>>,
) -> Result<AutoclickerChanged, IslandError> {
    super::shared::autoclicker_get(&system).await
}
/// Configure / Arm / Start / Stop.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn autoclicker_command(
    system: tauri::State<'_, Arc<SystemServices>>,
    op: AutoclickerOp,
) -> Result<AutoclickerChanged, IslandError> {
    super::shared::autoclicker_command(&system, op).await
}

#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn calendar_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    query: ObjectOnly<CalendarQuery>,
) -> Result<CalendarChanged, IslandError> {
    super::shared::calendar_get(&system, query.0).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn calendar_command(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    op: CalendarOp,
) -> Result<(), IslandError> {
    super::shared::calendar_command(&system, op).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn calendar_refresh(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<(), IslandError> {
    super::shared::calendar_refresh(&system).await
}
/// Write-only: the subscription link is stored privately and never returned.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn calendar_set_subscription(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    url: Option<String>,
) -> Result<(), IslandError> {
    super::shared::calendar_set_subscription(&system, url).await
}
