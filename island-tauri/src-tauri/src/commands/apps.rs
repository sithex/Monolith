//! App commands: bounded typed inputs; all filesystem/subprocess work uses blocking workers.
use crate::{contract::apps::*, error::IslandError};
#[cfg(feature = "tauri-app")]
use crate::{contract::settings::ObjectOnly, integrations::system_services::SystemServices};
#[cfg(feature = "tauri-app")]
use std::{
    sync::Arc,
    time::{SystemTime, UNIX_EPOCH},
};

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
    system.apps.timer()?.request(None).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn timer_command(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    op: TimerOp,
) -> Result<TimerChanged, IslandError> {
    system.apps.timer()?.request(Some(op)).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn scratchpad_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<ScratchpadChanged, IslandError> {
    let s = system.apps.scratchpad()?;
    super::blocking(move || s.current()).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn scratchpad_command(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    op: ScratchpadOp,
) -> Result<ScratchpadChanged, IslandError> {
    let s = system.apps.scratchpad()?;
    super::blocking(move || s.apply(s.now(), op)).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn downloads_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<DownloadsChanged, IslandError> {
    let s = system.apps.downloads()?;
    super::blocking(move || s.current()).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn downloads_open(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    name: String,
    op: OpenDownload,
) -> Result<(), IslandError> {
    let s = system.apps.downloads()?;
    super::blocking(move || s.open(&name, op)).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn transfers_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<TransfersChanged, IslandError> {
    Ok(system.apps.transfers.current())
}
/// "Show in folder" for a running KDE file job; the folder comes from the job, not the page.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn transfer_reveal(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    id: String,
) -> Result<(), IslandError> {
    validate_transfer_id(&id)?;
    let s = system.apps.transfers.clone();
    super::blocking(move || s.reveal(&id)).await
}
/// The drop shelf (paths parked from the notch), each re-checked on disk.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn shelf_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<ShelfChanged, IslandError> {
    let s = system.apps.shelf.clone();
    super::blocking(move || s.current()).await
}
/// Open / Reveal / Remove / Clear. Items are named by id; the path comes from the shelf.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn shelf_command(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    op: ShelfOp,
) -> Result<ShelfChanged, IslandError> {
    validate_shelf_op(&op)?;
    let s = system.apps.shelf.clone();
    super::blocking(move || s.command(op)).await
}
/// Autoclicker settings, run state and hotkey status.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn autoclicker_get(
    system: tauri::State<'_, Arc<SystemServices>>,
) -> Result<AutoclickerChanged, IslandError> {
    let s = system.apps.autoclicker.clone();
    super::blocking(move || s.current()).await
}
/// Configure / Arm / Start / Stop.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn autoclicker_command(
    system: tauri::State<'_, Arc<SystemServices>>,
    op: AutoclickerOp,
) -> Result<AutoclickerChanged, IslandError> {
    let s = system.apps.autoclicker.clone();
    super::blocking(move || s.command(op)).await
}

#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn calendar_get(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    query: ObjectOnly<CalendarQuery>,
) -> Result<CalendarChanged, IslandError> {
    let q = query.0;
    validate_calendar_query(&q)?;
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| IslandError::unavailable("Wall clock unavailable"))?
        .as_secs_f64()
        * 1000.;
    let s = system.apps.calendar()?;
    super::blocking(move || s.current(now, q.start_s as i64, q.end_s as i64, q.local_offset_s))
        .await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn calendar_command(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    op: CalendarOp,
) -> Result<(), IslandError> {
    let s = system.apps.calendar()?;
    super::blocking(move || s.apply(op)).await
}
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn calendar_refresh(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
) -> Result<(), IslandError> {
    let s = system.apps.calendar()?;
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| IslandError::unavailable("Wall clock unavailable"))?
        .as_secs_f64()
        * 1000.;
    s.refresh(now).await
}
/// Write-only: the subscription link is stored privately and never returned.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn calendar_set_subscription(
    system: crate::commands::managed::Managed<'_, Arc<SystemServices>>,
    url: Option<String>,
) -> Result<(), IslandError> {
    validate_calendar_url(url.as_deref())?;
    let s = system.apps.calendar()?;
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| IslandError::unavailable("Wall clock unavailable"))?
        .as_secs_f64()
        * 1000.;
    s.set_subscription(url, now).await
}
