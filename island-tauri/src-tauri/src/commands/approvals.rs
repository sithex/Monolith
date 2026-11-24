use super::shared;
use crate::{
    contract::approvals::{ApprovalAnswer, ApprovalChanged},
    error::IslandError,
    services::Services,
};

/// The prompt to show right now (the page also hears every change as `ApprovalChanged`).
#[tauri::command]
#[specta::specta]
pub async fn approval_get(
    services: tauri::State<'_, Services>,
) -> Result<ApprovalChanged, IslandError> {
    shared::approval_get(&services).await
}

/// Answer the prompt the page saw. The prompt id must still be the pending one; every guard
/// is re-checked in the service before the quick-pick digit is typed into the PTY.
#[tauri::command]
#[specta::specta]
pub async fn approval_answer(
    answer: ApprovalAnswer,
    services: tauri::State<'_, Services>,
) -> Result<ApprovalChanged, IslandError> {
    shared::approval_answer(&services, answer).await
}
