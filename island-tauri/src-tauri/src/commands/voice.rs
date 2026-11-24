use super::shared;
use crate::{
    contract::ai::{VoiceOp, VoicePanel, VoicePanelOp, VoiceStatus},
    error::IslandError,
    services::Services,
};

#[tauri::command]
#[specta::specta]
pub async fn voice_command(
    op: VoiceOp,
    services: tauri::State<'_, Services>,
) -> Result<VoiceStatus, IslandError> {
    shared::voice_command(&services, op).await
}

/// Hermes page voice picker + TTS mute (optional helpers; missing ones report unavailable).
#[tauri::command]
#[specta::specta]
pub async fn voice_panel(
    op: VoicePanelOp,
    services: tauri::State<'_, Services>,
) -> Result<VoicePanel, IslandError> {
    shared::voice_panel(&services, op).await
}
