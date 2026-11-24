use crate::{error::IslandError, services::Services};

/// Page → Rust answer to a `test-control.sock` `eval`. `unsupported` unless the test hooks are
/// enabled (`--test-instance` and `HERMES_ISLAND_TEST=1`).
#[tauri::command]
#[specta::specta]
pub async fn test_probe_reply(
    id: u32,
    ok: bool,
    value_json: String,
    services: tauri::State<'_, Services>,
) -> Result<(), IslandError> {
    super::shared::test_probe_reply(&services, id, ok, value_json).await
}
