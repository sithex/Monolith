use super::shared;
use crate::{
    contract::ai::{AiConnectResult, AiProvider, AiUsage},
    error::IslandError,
    services::Services,
};

/// Cached 60 s; concurrent callers are coalesced behind one refresh.
#[tauri::command]
#[specta::specta]
pub async fn ai_usage(services: tauri::State<'_, Services>) -> Result<AiUsage, IslandError> {
    shared::ai_usage(&services).await
}

/// `provider` is an enum allow-list: anything else is rejected before this runs.
#[tauri::command]
#[specta::specta]
pub async fn ai_connect(
    provider: AiProvider,
    services: tauri::State<'_, Services>,
) -> Result<AiConnectResult, IslandError> {
    shared::ai_connect(&services, provider).await
}
