use super::shared;
use crate::{
    contract::claude_code::{ClaudeCodeRaw, ClaudeCodeRequest},
    error::IslandError,
    services::Services,
};

/// One read-only, bounded poll of Claude Code registry and transcripts.
#[tauri::command]
#[specta::specta]
pub async fn claude_code_raw(
    req: ClaudeCodeRequest,
    services: tauri::State<'_, Services>,
) -> Result<ClaudeCodeRaw, IslandError> {
    shared::claude_code_raw(&services, req).await
}
