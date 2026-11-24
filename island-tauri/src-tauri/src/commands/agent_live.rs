use super::shared;
use crate::{
    contract::agent_live::{AgentLiveBlocks, AgentLiveBlocksOp, AgentLiveRaw, AgentLiveRequest},
    error::IslandError,
    services::Services,
};

/// One read-only poll of the Hermes home for the AI Agents Live page (docs/agent-live.md).
#[tauri::command]
#[specta::specta]
pub async fn agent_live_raw(
    req: AgentLiveRequest,
    services: tauri::State<'_, Services>,
) -> Result<AgentLiveRaw, IslandError> {
    shared::agent_live_raw(&services, req).await
}

/// Get / replace the persisted 5-hour block history (newest 200 kept).
#[tauri::command]
#[specta::specta]
pub async fn agent_live_blocks(
    op: AgentLiveBlocksOp,
    services: tauri::State<'_, Services>,
) -> Result<AgentLiveBlocks, IslandError> {
    shared::agent_live_blocks(&services, op).await
}
