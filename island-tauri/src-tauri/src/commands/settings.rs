#[cfg(feature = "tauri-app")]
use super::{shared, tauri_host::TauriHost};
use crate::error::IslandError;
#[cfg(feature = "tauri-app")]
use crate::{
    contract::{
        palette::Palette,
        settings::{ObjectOnly, Settings, SettingsPatch},
    },
    services::Services,
    state::host::IslandActor,
};
#[cfg(feature = "tauri-app")]
use tauri::Manager;

#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn settings_get(services: tauri::State<'_, Services>) -> Result<Settings, IslandError> {
    shared::settings_get(&services).await
}

/// Atomic: any invalid key rejects the whole patch. Side effects after success:
/// the taskbar flag is applied to the live window (overlay only) and `SettingsChanged` is
/// published (coalesced, ≤ 100 ms).
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn settings_patch(
    patch: ObjectOnly<SettingsPatch>,
    app: tauri::AppHandle,
    services: tauri::State<'_, Services>,
    actor: tauri::State<'_, IslandActor>,
) -> Result<Settings, IslandError> {
    let _ = (services, actor); // Keep the IPC state extraction contract unchanged.
    shared::settings_patch(TauriHost(app), patch.0).await
}

/// Host-side settings change (tray): the exact `settings_patch` path, side effects included.
#[cfg(feature = "tauri-app")]
pub async fn patch_from_host(
    app: &tauri::AppHandle,
    patch: SettingsPatch,
) -> Result<Settings, IslandError> {
    settings_patch(
        ObjectOnly(patch),
        app.clone(),
        app.state::<Services>(),
        app.state::<IslandActor>(),
    )
    .await
}

/// Nov 5: the schema defaults, so the UI's per-section Reset never duplicates them.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn settings_defaults() -> Result<Settings, IslandError> {
    shared::settings_defaults().await
}

/// Connected, enabled output names (`kscreen-doctor -j`) for the notch monitor checklist.
pub async fn query_display_outputs() -> Result<Vec<String>, IslandError> {
    #[cfg(target_os = "linux")]
    {
        super::blocking(|| {
            let mut command = std::process::Command::new("kscreen-doctor");
            command.arg("-j");
            let raw = crate::services::process::run_bounded(
                command,
                std::time::Duration::from_secs(3),
                1024 * 1024,
                false,
            )?;
            let value: serde_json::Value = serde_json::from_slice(&raw)
                .map_err(|_| IslandError::invalid("Invalid display helper JSON"))?;
            Ok(output_names(&value))
        })
        .await
    }
    #[cfg(not(target_os = "linux"))]
    Ok(Vec::new())
}

/// Nov 5: connected, enabled output names (`kscreen-doctor -j`) for the notch monitor
/// checklist. Read-only, bounded (3 s, 1 MiB); empty when KScreen is unavailable.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn display_outputs() -> Result<Vec<String>, IslandError> {
    shared::display_outputs().await
}

/// Names of connected, enabled outputs that pass the settings' output-name rule, deduped,
/// in KScreen order (at most `MAX_NOTCH_MONITORS`).
pub fn output_names(value: &serde_json::Value) -> Vec<String> {
    let mut names: Vec<String> = Vec::new();
    for output in value["outputs"].as_array().into_iter().flatten() {
        if output["connected"] != true || output["enabled"] == false {
            continue;
        }
        if let Some(name) = output["name"].as_str() {
            if crate::contract::settings::is_output_name(name) && !names.iter().any(|n| n == name) {
                names.push(name.to_owned());
            }
        }
        if names.len() == crate::contract::settings::MAX_NOTCH_MONITORS {
            break;
        }
    }
    names
}

#[cfg(test)]
mod tests {
    use super::output_names;
    use serde_json::json;

    #[test]
    fn output_names_keep_connected_enabled_valid_unique_outputs() {
        let value = json!({"outputs":[
            {"name":"DP-1","connected":true,"enabled":true},
            {"name":"HDMI-A-1","connected":true},
            {"name":"eDP-1","connected":true,"enabled":false},
            {"name":"DP-2","connected":false,"enabled":true},
            {"name":"bad name;","connected":true,"enabled":true},
            {"name":"DP-1","connected":true,"enabled":true}]});
        assert_eq!(output_names(&value), ["DP-1", "HDMI-A-1"]);
        assert!(output_names(&json!({})).is_empty());
        assert!(output_names(&json!([1, 2])).is_empty());
        // Exercise the public Tauri wrapper, not a second implementation of defaults.
        #[cfg(feature = "tauri-app")]
        {
            let defaults = crate::runtime::block_on(super::settings_defaults()).unwrap();
            assert_eq!(
                serde_json::to_value(defaults).unwrap(),
                serde_json::to_value(crate::contract::settings::Settings::default()).unwrap()
            );
        }
    }
}

/// Last known palette; computed (bounded) only when nothing is cached yet.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn palette_get(services: tauri::State<'_, Services>) -> Result<Palette, IslandError> {
    shared::palette_get(&services).await
}

/// Nov 2: mirror the island colour scheme into the Hermes skin (`Some`), or restore the skin
/// that was active before (`None`). Returns the active skin name.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn hermes_theme_sync(
    services: tauri::State<'_, Services>,
    palette: Option<Palette>,
) -> Result<String, IslandError> {
    shared::hermes_theme_sync(&services, palette).await
}

/// Nov 2: the island's active colour-scheme roles for the native notch (`None` = follow the
/// Hermes skin). Not persisted: the island page re-sends it on every load.
#[cfg(feature = "tauri-app")]
#[tauri::command]
#[specta::specta]
pub async fn notch_scheme_set(
    app: tauri::AppHandle,
    services: tauri::State<'_, Services>,
    palette: Option<Palette>,
) -> Result<(), IslandError> {
    let _ = services;
    shared::notch_scheme_set(TauriHost(app), palette).await
}
