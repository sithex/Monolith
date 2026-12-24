//! Adapters only: parse args -> shared fn -> to_json. Never put service logic here.
use crate::core::{
    commands::shared::{self, CommandHost},
    contract::{controls::MixerOp, settings::ObjectOnly, tiles::TilesOp},
    error::IslandError,
};
use crate::host::{AppHost, QmlCommandHost};
use serde::{de::DeserializeOwned, Serialize};
use serde_json::Value;
use std::{future::Future, pin::Pin, sync::Arc};

pub type CommandFuture = Pin<Box<dyn Future<Output = Result<Value, IslandError>> + Send>>;

fn to_json<T: Serialize>(value: T) -> Result<Value, IslandError> {
    serde_json::to_value(value)
        .map_err(|e| IslandError::internal(format!("Failed to encode reply: {e}")))
}
fn as_object(args: &Value) -> Result<&serde_json::Map<String, Value>, IslandError> {
    match args {
        Value::Object(map) => Ok(map),
        Value::Null => {
            static EMPTY: std::sync::OnceLock<serde_json::Map<String, Value>> =
                std::sync::OnceLock::new();
            Ok(EMPTY.get_or_init(serde_json::Map::new))
        }
        _ => Err(IslandError::invalid(
            "Command arguments must be a JSON object",
        )),
    }
}
fn req_arg<T: DeserializeOwned>(args: &Value, key: &str) -> Result<T, IslandError> {
    let raw = as_object(args)?
        .get(key)
        .ok_or_else(|| IslandError::invalid(format!("Missing required argument `{key}`")))?;
    serde_json::from_value(raw.clone())
        .map_err(|e| IslandError::invalid(format!("Invalid argument `{key}`: {e}")))
}
fn opt_arg<T: DeserializeOwned>(args: &Value, key: &str) -> Result<Option<T>, IslandError> {
    match as_object(args)?.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(raw) => serde_json::from_value(raw.clone())
            .map(Some)
            .map_err(|e| IslandError::invalid(format!("Invalid argument `{key}`: {e}"))),
    }
}

/// Named so tests can check these arguments without waiting for a real audio server.
pub(crate) fn mixer_op(args: &Value) -> Result<MixerOp, IslandError> {
    Ok(req_arg::<ObjectOnly<_>>(args, "op")?.0)
}
pub(crate) fn tiles_op(args: &Value) -> Result<TilesOp, IslandError> {
    Ok(req_arg::<ObjectOnly<_>>(args, "op")?.0)
}

// Keep the identical JSON envelope mechanical, while every typed implementation is shared.
macro_rules! adapter {
    ($name:ident($host:ident, $args:ident) => $call:expr) => {
        pub async fn $name($host: Arc<AppHost>, $args: Value) -> Result<Value, IslandError> {
            let $host = QmlCommandHost($host);
            $call.await.and_then(to_json)
        }
    };
}

adapter!(launcher_get(host, _args) => shared::launcher_get(host));
adapter!(launcher_command(host, args) => shared::launcher_command(host, req_arg::<ObjectOnly<_>>(&args, "op")?.0));
adapter!(layout_get(host, _args) => shared::layout_get(host.workspace().clone()));
adapter!(layout_command(host, args) => shared::layout_command(host, req_arg::<ObjectOnly<_>>(&args, "op")?.0));
adapter!(layout_geometry(host, args) => shared::layout_geometry(host.workspace().clone(), req_arg::<ObjectOnly<_>>(&args, "query")?.0));
adapter!(visual_get(host, _args) => shared::visual_get(host));
adapter!(appearance_set(host, args) => shared::appearance_set(host, req_arg(&args, "appearance")?));
adapter!(island_bootstrap(host, _args) => shared::island_bootstrap(host));
adapter!(island_dispatch(host, args) => shared::island_dispatch(host.actor(), req_arg(&args, "intent")?));
adapter!(island_report_geometry(host, args) => shared::island_report_geometry(host, req_arg(&args, "report")?));
adapter!(settings_get(host, _args) => shared::settings_get(host.services()));
adapter!(settings_patch(host, args) => shared::settings_patch(host, req_arg::<ObjectOnly<_>>(&args, "patch")?.0));
adapter!(settings_defaults(_host, _args) => shared::settings_defaults());
adapter!(display_outputs(_host, _args) => shared::display_outputs());
adapter!(font_families(_host, _args) => shared::font_families());
adapter!(palette_get(host, _args) => shared::palette_get(host.services()));
adapter!(hermes_theme_sync(host, args) => shared::hermes_theme_sync(host.services(), opt_arg(&args, "palette")?));
adapter!(notch_scheme_set(host, args) => shared::notch_scheme_set(host, opt_arg(&args, "palette")?));
adapter!(desktop_apps_list(_host, _args) => shared::desktop_apps_list());
adapter!(desktop_app_launch(_host, args) => shared::desktop_app_launch(req_arg(&args, "desktopId")?));
adapter!(terminal_attach(host, _args) => shared::terminal_attach(host.services(), host.terminal_sink()));
adapter!(terminal_input(host, args) => shared::terminal_input(host.services(), req_arg(&args, "data")?));
adapter!(terminal_resize(host, args) => shared::terminal_resize(host.services(), req_arg(&args, "cols")?, req_arg(&args, "rows")?));
adapter!(terminal_copy(host, args) => shared::terminal_copy(host, req_arg(&args, "text")?));
adapter!(terminal_restart(host, _args) => shared::terminal_restart(host.services()));
adapter!(terminal_ack(host, args) => shared::terminal_ack(host.services(), req_arg(&args, "seq")?));
adapter!(terminal_open_link(_host, args) => shared::terminal_open_link(req_arg(&args, "uri")?));
adapter!(system_stats(host, _args) => shared::system_stats(host.services()));
adapter!(monolith_cost(host, _args) => shared::monolith_cost(host.services()));
adapter!(process_list(host, _args) => shared::process_list(host.services()));
adapter!(process_kill(host, args) => shared::process_kill(host.services(), req_arg(&args, "pid")?, req_arg(&args, "startTicks")?, req_arg(&args, "signal")?));
adapter!(ai_usage(host, args) => shared::ai_usage(host.services(), opt_arg::<bool>(&args, "force")?.unwrap_or(false)));
adapter!(ai_connect(host, args) => shared::ai_connect(host.services(), req_arg(&args, "provider")?));
adapter!(agent_live_raw(host, args) => shared::agent_live_poll(host.services(), req_arg(&args, "req")?));
adapter!(agent_live_blocks(host, args) => shared::agent_live_blocks(host.services(), req_arg(&args, "op")?));
adapter!(claude_code_raw(host, args) => shared::claude_code_raw(host.services(), req_arg(&args, "req")?));
adapter!(voice_command(host, args) => shared::voice_command(host.services(), req_arg(&args, "op")?));
adapter!(voice_panel(host, args) => shared::voice_panel(host.services(), req_arg(&args, "op")?));
adapter!(approval_get(host, _args) => shared::approval_get(host.services()));
adapter!(approval_answer(host, args) => shared::approval_answer(host.services(), req_arg(&args, "answer")?));
adapter!(notifications_list(host, _args) => shared::notifications_list(host.require_notifications()?));
adapter!(notifications_dismiss(host, args) => shared::notifications_dismiss(host.require_notifications()?, req_arg(&args, "id")?));
adapter!(notifications_clear(host, _args) => shared::notifications_clear(host.require_notifications()?));
adapter!(notification_popup(host, args) => shared::notification_popup(req_arg(&args, "op")?, host.notification_hub()?));
adapter!(notification_sounds(_host, _args) => shared::notification_sounds());
adapter!(notification_sound_preview(_host, args) => shared::notification_sound_preview(req_arg(&args, "id")?));
adapter!(clipboard_list(host, args) => shared::clipboard_list(host.require_clipboard()?, opt_arg(&args, "query")?, req_arg(&args, "limit")?));
adapter!(clipboard_get(host, args) => shared::clipboard_get(host.require_clipboard()?, req_arg(&args, "id")?));
adapter!(clipboard_copy(host, args) => shared::clipboard_copy(host.require_clipboard()?, req_arg(&args, "id")?));
adapter!(clipboard_pin(host, args) => shared::clipboard_pin(host.require_clipboard()?, req_arg(&args, "id")?, req_arg(&args, "pinned")?));
adapter!(clipboard_delete(host, args) => shared::clipboard_delete(host.require_clipboard()?, req_arg(&args, "id")?));
adapter!(clipboard_clear(host, _args) => shared::clipboard_clear(host.require_clipboard()?));
adapter!(clipboard_set_paused(host, args) => shared::clipboard_set_paused(host.actor(), req_arg(&args, "paused")?));
adapter!(weather_refresh(host, _args) => shared::weather_refresh(host.require_system()?));
adapter!(weather_geocode(host, args) => shared::weather_geocode(host.require_system()?, req_arg(&args, "query")?));
adapter!(media_control(host, args) => shared::media_control(host.require_system()?, req_arg(&args, "cmd")?));
adapter!(media_set_visible(host, args) => shared::media_set_visible(host.require_system()?, req_arg(&args, "visible")?));
adapter!(agents_get(host, _args) => shared::agents_get(host.require_system()?));
adapter!(brightness_get(host, _args) => shared::brightness_get(host.require_system()?));
adapter!(brightness_command(host, args) => shared::brightness_command(host.require_system()?, req_arg::<ObjectOnly<_>>(&args, "op")?.0));
adapter!(mixer_get(host, _args) => shared::mixer_get(host.require_system()?));
adapter!(mixer_command(host, args) => shared::mixer_command(host.require_system()?, mixer_op(&args)?));
adapter!(toggles_get(host, _args) => shared::toggles_get(host.require_system()?));
adapter!(toggles_command(host, args) => shared::toggles_command(host.require_system()?, req_arg::<ObjectOnly<_>>(&args, "op")?.0));
adapter!(updates_get(host, _args) => shared::updates_get(host.require_system()?));
adapter!(updates_refresh(host, _args) => shared::updates_refresh(host.require_system()?));
adapter!(updates_install(host, args) => shared::updates_install(host.require_system()?, req_arg(&args, "manager")?));
adapter!(tiles_get(host, _args) => shared::tiles_get(host.require_system()?));
adapter!(tiles_command(host, args) => shared::tiles_command(host.require_system()?, tiles_op(&args)?));
adapter!(timer_get(host, _args) => shared::timer_get(host.require_system()?));
adapter!(timer_command(host, args) => shared::timer_command(host.require_system()?, req_arg(&args, "op")?));
adapter!(scratchpad_get(host, _args) => shared::scratchpad_get(host.require_system()?));
adapter!(scratchpad_command(host, args) => shared::scratchpad_command(host.require_system()?, req_arg(&args, "op")?));
adapter!(downloads_get(host, _args) => shared::downloads_get(host.require_system()?));
adapter!(downloads_open(host, args) => shared::downloads_open(host.require_system()?, req_arg(&args, "name")?, req_arg(&args, "op")?));
adapter!(transfers_get(host, _args) => shared::transfers_get(host.require_system()?));
adapter!(transfer_reveal(host, args) => shared::transfer_reveal(host.require_system()?, req_arg(&args, "id")?));
adapter!(shelf_get(host, _args) => shared::shelf_get(host.require_system()?));
adapter!(shelf_command(host, args) => shared::shelf_command(host.require_system()?, req_arg(&args, "op")?));
adapter!(autoclicker_get(host, _args) => shared::autoclicker_get(host.require_system()?));
adapter!(autoclicker_command(host, args) => shared::autoclicker_command(host.require_system()?, req_arg(&args, "op")?));
adapter!(palette_usage_get(host, _args) => shared::palette_usage_get(host.require_system()?));
adapter!(palette_usage_record(host, args) => shared::palette_usage_record(host.require_system()?, req_arg(&args, "id")?));
adapter!(calendar_get(host, args) => shared::calendar_get(host.require_system()?, req_arg::<ObjectOnly<_>>(&args, "query")?.0));
adapter!(calendar_command(host, args) => shared::calendar_command(host.require_system()?, req_arg(&args, "op")?));
adapter!(calendar_refresh(host, _args) => shared::calendar_refresh(host.require_system()?));
adapter!(calendar_set_subscription(host, args) => shared::calendar_set_subscription(host.require_system()?, opt_arg(&args, "url")?));
adapter!(test_probe_reply(host, args) => shared::test_probe_reply(host.services(), req_arg(&args, "id")?, req_arg(&args, "ok")?, req_arg(&args, "valueJson")?));
