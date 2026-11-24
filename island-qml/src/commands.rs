use crate::core::{
    commands::{
        apps::{
            validate_calendar_query, validate_calendar_url, validate_shelf_op, validate_transfer_id,
        },
        blocking,
        fonts::load_font_families,
        island::optional_parts,
        settings::query_display_outputs,
        terminal::open_link,
        workspace::{serialized_settings, settings_guard},
    },
    contract::{
        agent_live::{AgentLiveBlocksOp, AgentLiveRequest},
        ai::{AiProvider, VoiceOp, VoicePanelOp},
        approvals::ApprovalAnswer,
        apps::{
            AutoclickerOp, CalendarOp, CalendarQuery, OpenDownload, ScratchpadOp, ShelfOp, TimerOp,
        },
        claude_code::ClaudeCodeRequest,
        controls::{BrightnessOp, MixerOp, TogglesOp, UpdateManager},
        frontend::Appearance,
        island::{BootstrapSnapshot, GeometryReport, UiIntent},
        palette::Palette,
        settings::{is_hex_color, ObjectOnly, Settings, SettingsPatch},
        system::{KillSignal, MediaCommand},
        tiles::TilesOp,
        workspace::{LauncherOp, LayoutGeometryQuery, LayoutOp},
    },
    error::IslandError,
    integrations::{
        notifications::popup_commands::{execute_popup_op, PopupOp},
        updates::install as updates_install_helper,
    },
    services::{desktop_apps, palette::NotchScheme, terminal::TerminalSink},
    state::machine::Intent,
};
use crate::{events::TERMINAL_EVENT_NAME, host::AppHost};
use serde::de::DeserializeOwned;
use serde::Serialize;
use serde_json::Value;
use std::{
    future::Future,
    pin::Pin,
    sync::Arc,
    time::{SystemTime, UNIX_EPOCH},
};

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
    let map = as_object(args)?;
    let raw = map
        .get(key)
        .ok_or_else(|| IslandError::invalid(format!("Missing required argument `{key}`")))?;
    serde_json::from_value(raw.clone())
        .map_err(|e| IslandError::invalid(format!("Invalid argument `{key}`: {e}")))
}

fn opt_arg<T: DeserializeOwned>(args: &Value, key: &str) -> Result<Option<T>, IslandError> {
    let map = as_object(args)?;
    match map.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(raw) => serde_json::from_value(raw.clone())
            .map(Some)
            .map_err(|e| IslandError::invalid(format!("Invalid argument `{key}`: {e}"))),
    }
}

fn require_notifications(
    host: &AppHost,
) -> Result<&Arc<crate::core::integrations::notifications::hub::Notifications>, IslandError> {
    host.notifications.as_ref().ok_or_else(|| {
        IslandError::unavailable("Notifications are unavailable: they failed to start")
    })
}

fn require_clipboard(
    host: &AppHost,
) -> Result<&Arc<crate::core::integrations::clipboard::Clipboard>, IslandError> {
    host.clipboard.as_ref().ok_or_else(|| {
        IslandError::unavailable("Clipboard history is unavailable: it failed to start")
    })
}

fn require_system(
    host: &AppHost,
) -> Result<&Arc<crate::core::integrations::system_services::SystemServices>, IslandError> {
    host.system.as_ref().ok_or_else(|| {
        IslandError::unavailable("System services are unavailable: they failed to start")
    })
}

fn now_ms() -> Result<f64, IslandError> {
    Ok(SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|_| IslandError::unavailable("Wall clock unavailable"))?
        .as_secs_f64()
        * 1000.0)
}

async fn apply_settings_patch(
    host: &AppHost,
    patch: SettingsPatch,
) -> Result<Settings, IslandError> {
    let service = Arc::clone(&host.services.settings);
    let requested = patch.clone();
    let next = blocking(move || service.patch(&requested)).await?;
    host.actor.handle.settings(next.clone()).await?;
    if let Some(notifications) = &host.notifications {
        let hub = Arc::clone(&notifications.hub);
        blocking(move || hub.refresh_policy()).await?;
    }
    if let Some(clipboard) = &host.clipboard {
        let clip = Arc::clone(clipboard);
        let settings = Arc::clone(&host.services.settings);
        blocking(move || clip.configure(settings.get()?)).await?;
    }
    if let Some(system) = &host.system {
        let sys = Arc::clone(system);
        let configured = next.clone();
        blocking(move || sys.configure(&configured)).await?;
    }
    host.services.settings_topic.publish(next.clone());
    Ok(next)
}

pub async fn launcher_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let _guard = settings_guard().await;
    blocking(move || {
        let reg = &host.services.settings.get()?.module_registry;
        host.workspace.launcher_get(reg)
    })
    .await
    .and_then(to_json)
}

pub async fn launcher_command(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let ObjectOnly(op): ObjectOnly<LauncherOp> = req_arg(&args, "op")?;
    serialized_settings(async move {
        let snapshot = if matches!(op, LauncherOp::Commit {}) {
            let h = Arc::clone(&host);
            let patch = blocking(move || {
                let current = h.services.settings.get()?;
                h.workspace.prepare_commit(&current.module_registry)
            })
            .await?;
            if let Some(patch) = patch {
                let persisted = apply_settings_patch(&host, patch).await?;
                let h = Arc::clone(&host);
                blocking(move || h.workspace.committed(&persisted.module_registry)).await?
            } else {
                let h = Arc::clone(&host);
                blocking(move || {
                    h.workspace
                        .launcher_get(&h.services.settings.get()?.module_registry)
                })
                .await?
            }
        } else {
            let h = Arc::clone(&host);
            blocking(move || {
                h.workspace
                    .launcher_command(&h.services.settings.get()?.module_registry, &op)
            })
            .await?
        };
        host.events.emit(&snapshot)?;
        to_json(snapshot)
    })
    .await
}

pub async fn layout_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    blocking(move || host.workspace.layout_get())
        .await
        .and_then(to_json)
}

pub async fn layout_command(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let ObjectOnly(op): ObjectOnly<LayoutOp> = req_arg(&args, "op")?;
    let ws = Arc::clone(&host.workspace);
    let snapshot = blocking(move || ws.layout_command(op)).await?;
    if let Some(system) = &host.system {
        let buttons = snapshot.layout.buttons.iter().map(|b| &b.action);
        if let Err(error) = system.apps.side_buttons(buttons) {
            tracing::warn!(%error, "Side button services not updated");
        }
    }
    host.events.emit(&snapshot)?;
    to_json(snapshot)
}

pub async fn layout_geometry(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let ObjectOnly(query): ObjectOnly<LayoutGeometryQuery> = req_arg(&args, "query")?;
    blocking(move || host.workspace.layout_geometry(query))
        .await
        .and_then(to_json)
}

pub async fn visual_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    blocking(move || host.visual.snapshot(&host.services, None))
        .await
        .and_then(to_json)
}

pub async fn appearance_set(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let appearance: Appearance = req_arg(&args, "appearance")?;
    let h = Arc::clone(&host);
    let snapshot = blocking(move || h.visual.snapshot(&h.services, Some(appearance))).await?;
    host.events.emit(&snapshot)?;
    to_json(snapshot)
}

pub async fn island_bootstrap(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let settings = Arc::clone(&host.services.settings);
    let palette = Arc::clone(&host.services.palette);
    let runtime = host.services.runtime.clone();
    let state = host.actor.handle.snapshot().await?.state;
    let notifications = host
        .notifications
        .as_ref()
        .map(|n| (Arc::clone(&n.hub), Arc::clone(&n.status)));
    let clipboard = host.clipboard.clone();
    let system = host.system.clone();
    blocking(move || {
        let parts = optional_parts(notifications, clipboard.as_deref(), system)?;
        Ok(BootstrapSnapshot {
            apps: parts.apps,
            runtime,
            state,
            settings: settings.get()?,
            palette: palette.get()?,
            capabilities: parts.capabilities,
            power: parts.power,
            weather: parts.weather,
            media: parts.media,
            media_rev: parts.media_rev,
            lyrics: parts.lyrics,
            bluetooth: parts.bluetooth,
            bluetooth_rev: parts.bluetooth_rev,
            notifications: parts.notifications,
        })
    })
    .await
    .and_then(to_json)
}

pub async fn island_dispatch(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let intent: UiIntent = req_arg(&args, "intent")?;
    let state = host.actor.handle.dispatch_ui(intent.into()).await?.state;
    to_json(state)
}

pub async fn island_report_geometry(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let report: GeometryReport = req_arg(&args, "report")?;
    blocking(move || host.report_geometry(report))
        .await
        .and_then(to_json)
}

pub async fn settings_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let settings = Arc::clone(&host.services.settings);
    blocking(move || settings.get()).await.and_then(to_json)
}

pub async fn settings_patch(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let ObjectOnly(patch): ObjectOnly<SettingsPatch> = req_arg(&args, "patch")?;
    let _workspace_transaction = settings_guard().await;
    apply_settings_patch(&host, patch).await.and_then(to_json)
}

pub async fn palette_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let palette = Arc::clone(&host.services.palette);
    blocking(move || palette.get()).await.and_then(to_json)
}

pub async fn hermes_theme_sync(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let palette: Option<Palette> = opt_arg(&args, "palette")?;
    let service = Arc::clone(&host.services.palette);
    blocking(move || service.sync_hermes_theme(palette.as_ref()))
        .await
        .and_then(to_json)
}

pub async fn notch_scheme_set(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let palette: Option<Palette> = opt_arg(&args, "palette")?;
    if let Some(p) = &palette {
        let roles = [
            &p.background,
            &p.accent,
            &p.text,
            &p.primary,
            &p.dim,
            &p.border,
            &p.surface,
            &p.error,
        ];
        if !roles.iter().all(|r| is_hex_color(r)) {
            return Err(IslandError::invalid("Invalid scheme palette"));
        }
    }
    let mut slot = host
        .services
        .scheme_palette
        .lock()
        .map_err(|_| IslandError::internal("Scheme palette poisoned"))?;
    let next = NotchScheme::from(palette);
    if *slot != next {
        *slot = next;
        drop(slot);
        host.publish_visual();
    }
    Ok(Value::Null)
}

pub async fn settings_defaults(_host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    to_json(Settings::default())
}

pub async fn display_outputs(_host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    query_display_outputs().await.and_then(to_json)
}

pub async fn font_families(_host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    load_font_families().await.and_then(to_json)
}

pub async fn desktop_apps_list(_host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    blocking(|| Ok(desktop_apps::list()))
        .await
        .and_then(to_json)
}

pub async fn desktop_app_launch(_host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let desktop_id: String = req_arg(&args, "desktopId")?;
    blocking(move || desktop_apps::launch(&desktop_id))
        .await
        .map(|()| Value::Null)
}

pub async fn terminal_attach(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let terminal = Arc::clone(&host.services.terminal);
    let events = Arc::clone(&host.events);
    let sink: Arc<dyn TerminalSink> = Arc::new(move |event| {
        if let Ok(json) = serde_json::to_string(&event) {
            events.emit_raw(TERMINAL_EVENT_NAME, json);
            true
        } else {
            false
        }
    });
    blocking(move || terminal.attach(sink))
        .await
        .and_then(to_json)
}

pub async fn terminal_input(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let data: String = req_arg(&args, "data")?;
    let terminal = Arc::clone(&host.services.terminal);
    blocking(move || terminal.input(&data))
        .await
        .map(|()| Value::Null)
}

pub async fn terminal_copy(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let text: String = req_arg(&args, "text")?;
    if text.is_empty() {
        return Ok(Value::Null);
    }
    host.set_clipboard_text(&text)?;
    Ok(Value::Null)
}

pub async fn terminal_resize(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let cols: u16 = req_arg(&args, "cols")?;
    let rows: u16 = req_arg(&args, "rows")?;
    let terminal = Arc::clone(&host.services.terminal);
    blocking(move || terminal.resize(cols, rows))
        .await
        .map(|()| Value::Null)
}

pub async fn terminal_restart(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let terminal = Arc::clone(&host.services.terminal);
    blocking(move || terminal.restart()).await.and_then(to_json)
}

pub async fn terminal_ack(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let seq: u32 = req_arg(&args, "seq")?;
    host.services.terminal.ack(seq);
    Ok(Value::Null)
}

pub async fn terminal_open_link(_host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let uri: String = req_arg(&args, "uri")?;
    open_link(uri).await.map(|()| Value::Null)
}

pub async fn system_stats(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let stats = Arc::clone(&host.services.stats);
    blocking(move || stats.sample()).await.and_then(to_json)
}

pub async fn monolith_cost(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let stats = Arc::clone(&host.services.stats);
    blocking(move || stats.monolith_cost())
        .await
        .and_then(to_json)
}

pub async fn process_list(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let stats = Arc::clone(&host.services.stats);
    blocking(move || stats.processes()).await.and_then(to_json)
}

pub async fn process_kill(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let pid: u32 = req_arg(&args, "pid")?;
    let start_ticks: f64 = req_arg(&args, "startTicks")?;
    let signal: KillSignal = req_arg(&args, "signal")?;
    let stats = Arc::clone(&host.services.stats);
    blocking(move || stats.kill(pid, start_ticks, signal))
        .await
        .map(|()| Value::Null)
}

pub async fn ai_usage(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let ai = Arc::clone(&host.services.ai);
    blocking(move || ai.usage()).await.and_then(to_json)
}

pub async fn ai_connect(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let provider: AiProvider = req_arg(&args, "provider")?;
    let ai = Arc::clone(&host.services.ai);
    blocking(move || Ok(ai.connect(provider)))
        .await
        .and_then(to_json)
}

pub async fn agent_live_raw(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let req: AgentLiveRequest = req_arg(&args, "req")?;
    let live = Arc::clone(&host.services.agent_live);
    let terminal_pid = host.services.terminal.pid();
    blocking(move || Ok(live.raw(&req, terminal_pid)))
        .await
        .and_then(to_json)
}

pub async fn agent_live_blocks(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let op: AgentLiveBlocksOp = req_arg(&args, "op")?;
    let live = Arc::clone(&host.services.agent_live);
    blocking(move || live.blocks(op)).await.and_then(to_json)
}

pub async fn claude_code_raw(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let req: ClaudeCodeRequest = req_arg(&args, "req")?;
    let svc = Arc::clone(&host.services.claude_code);
    blocking(move || Ok(svc.raw(&req))).await.and_then(to_json)
}

pub async fn voice_command(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let op: VoiceOp = req_arg(&args, "op")?;
    let voice = Arc::clone(&host.services.voice);
    blocking(move || voice.run(op)).await.and_then(to_json)
}

pub async fn voice_panel(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let op: VoicePanelOp = req_arg(&args, "op")?;
    let voice = Arc::clone(&host.services.voice);
    blocking(move || voice.panel(op)).await.and_then(to_json)
}

pub async fn approval_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    to_json(host.services.approvals.snapshot())
}

pub async fn approval_answer(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let answer: ApprovalAnswer = req_arg(&args, "answer")?;
    let approvals = Arc::clone(&host.services.approvals);
    let terminal = Arc::clone(&host.services.terminal);
    blocking(move || approvals.answer(&answer.prompt_id, &answer.choice, terminal.as_ref()))
        .await
        .and_then(to_json)
}

pub async fn notifications_list(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let hub = Arc::clone(&require_notifications(&host)?.hub);
    blocking(move || hub.list()).await.and_then(to_json)
}

pub async fn notifications_dismiss(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let id: String = req_arg(&args, "id")?;
    if id.is_empty() || id.len() > 256 {
        return Err(IslandError::invalid("Invalid notification id"));
    }
    let hub = Arc::clone(&require_notifications(&host)?.hub);
    blocking(move || hub.dismiss(&id))
        .await
        .map(|()| Value::Null)
}

pub async fn notifications_clear(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let hub = Arc::clone(&require_notifications(&host)?.hub);
    blocking(move || hub.clear()).await.map(|()| Value::Null)
}

pub async fn notification_popup(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let op: PopupOp = req_arg(&args, "op")?;
    let hub = Arc::clone(&require_notifications(&host)?.hub);
    execute_popup_op(op, hub).await.and_then(to_json)
}

pub async fn notification_sounds(_host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    blocking(|| Ok(crate::core::integrations::notifications::effects::installed_sounds()))
        .await
        .and_then(to_json)
}

pub async fn notification_sound_preview(
    _host: Arc<AppHost>,
    args: Value,
) -> Result<Value, IslandError> {
    let id: String = req_arg(&args, "id")?;
    crate::core::integrations::notifications::effects::preview(&id)?;
    Ok(Value::Null)
}

pub async fn clipboard_list(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let query: Option<String> = opt_arg(&args, "query")?;
    let limit: u16 = req_arg(&args, "limit")?;
    let service = Arc::clone(require_clipboard(&host)?);
    blocking(move || service.list(query.as_deref(), limit))
        .await
        .and_then(to_json)
}

pub async fn clipboard_get(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let id: String = req_arg(&args, "id")?;
    let service = Arc::clone(require_clipboard(&host)?);
    blocking(move || service.get(&id)).await.and_then(to_json)
}

pub async fn clipboard_copy(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let id: String = req_arg(&args, "id")?;
    let service = Arc::clone(require_clipboard(&host)?);
    blocking(move || service.copy(&id))
        .await
        .map(|()| Value::Null)
}

pub async fn clipboard_pin(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let id: String = req_arg(&args, "id")?;
    let pinned: bool = req_arg(&args, "pinned")?;
    let service = Arc::clone(require_clipboard(&host)?);
    blocking(move || service.pin(&id, pinned))
        .await
        .map(|()| Value::Null)
}

pub async fn clipboard_delete(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let id: String = req_arg(&args, "id")?;
    let service = Arc::clone(require_clipboard(&host)?);
    blocking(move || service.delete(&id))
        .await
        .map(|()| Value::Null)
}

pub async fn clipboard_clear(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let service = Arc::clone(require_clipboard(&host)?);
    blocking(move || service.clear())
        .await
        .map(|()| Value::Null)
}

pub async fn clipboard_set_paused(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let paused: bool = req_arg(&args, "paused")?;
    host.actor
        .handle
        .dispatch(Intent::SetClipboardPaused(paused))
        .await?;
    Ok(Value::Null)
}

pub async fn weather_refresh(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let weather = Arc::clone(&require_system(&host)?.weather);
    weather.refresh().await.and_then(to_json)
}

pub async fn weather_geocode(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let query: String = req_arg(&args, "query")?;
    let weather = Arc::clone(&require_system(&host)?.weather);
    weather.geocode(&query).await.and_then(to_json)
}

pub async fn media_control(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let cmd: MediaCommand = req_arg(&args, "cmd")?;
    let media = Arc::clone(&require_system(&host)?.media);
    media.control(cmd).await.map(|()| Value::Null)
}

pub async fn media_set_visible(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let visible: bool = req_arg(&args, "visible")?;
    require_system(&host)?.equalizer.set_visible(visible);
    Ok(Value::Null)
}

pub async fn timer_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    require_system(&host)?
        .apps
        .timer()?
        .request(None)
        .await
        .and_then(to_json)
}

pub async fn timer_command(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let op: TimerOp = req_arg(&args, "op")?;
    require_system(&host)?
        .apps
        .timer()?
        .request(Some(op))
        .await
        .and_then(to_json)
}

pub async fn scratchpad_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let s = require_system(&host)?.apps.scratchpad()?;
    blocking(move || s.current()).await.and_then(to_json)
}

pub async fn scratchpad_command(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let op: ScratchpadOp = req_arg(&args, "op")?;
    let s = require_system(&host)?.apps.scratchpad()?;
    blocking(move || s.apply(s.now(), op))
        .await
        .and_then(to_json)
}

pub async fn downloads_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let s = require_system(&host)?.apps.downloads()?;
    blocking(move || s.current()).await.and_then(to_json)
}

pub async fn downloads_open(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let name: String = req_arg(&args, "name")?;
    let op: OpenDownload = req_arg(&args, "op")?;
    let s = require_system(&host)?.apps.downloads()?;
    blocking(move || s.open(&name, op))
        .await
        .map(|()| Value::Null)
}

pub async fn transfers_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    to_json(require_system(&host)?.apps.transfers.current())
}

pub async fn transfer_reveal(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let id: String = req_arg(&args, "id")?;
    validate_transfer_id(&id)?;
    let s = Arc::clone(&require_system(&host)?.apps.transfers);
    blocking(move || s.reveal(&id)).await.map(|()| Value::Null)
}

pub async fn shelf_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let s = Arc::clone(&require_system(&host)?.apps.shelf);
    blocking(move || s.current()).await.and_then(to_json)
}

pub async fn shelf_command(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let op: ShelfOp = req_arg(&args, "op")?;
    validate_shelf_op(&op)?;
    let s = Arc::clone(&require_system(&host)?.apps.shelf);
    blocking(move || s.command(op)).await.and_then(to_json)
}

pub async fn autoclicker_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let s = Arc::clone(&require_system(&host)?.apps.autoclicker);
    blocking(move || s.current()).await.and_then(to_json)
}

pub async fn autoclicker_command(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let op: AutoclickerOp = req_arg(&args, "op")?;
    let s = Arc::clone(&require_system(&host)?.apps.autoclicker);
    blocking(move || s.command(op)).await.and_then(to_json)
}

pub async fn calendar_get(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let ObjectOnly(q): ObjectOnly<CalendarQuery> = req_arg(&args, "query")?;
    validate_calendar_query(&q)?;
    let now = now_ms()?;
    let s = require_system(&host)?.apps.calendar()?;
    blocking(move || s.current(now, q.start_s as i64, q.end_s as i64, q.local_offset_s))
        .await
        .and_then(to_json)
}

pub async fn calendar_command(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let op: CalendarOp = req_arg(&args, "op")?;
    let s = require_system(&host)?.apps.calendar()?;
    blocking(move || s.apply(op)).await.map(|()| Value::Null)
}

pub async fn calendar_refresh(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    let s = require_system(&host)?.apps.calendar()?;
    s.refresh(now_ms()?).await.map(|()| Value::Null)
}

pub async fn calendar_set_subscription(
    host: Arc<AppHost>,
    args: Value,
) -> Result<Value, IslandError> {
    let url: Option<String> = opt_arg(&args, "url")?;
    validate_calendar_url(url.as_deref())?;
    let s = require_system(&host)?.apps.calendar()?;
    s.set_subscription(url, now_ms()?)
        .await
        .map(|()| Value::Null)
}

pub async fn brightness_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    to_json(require_system(&host)?.apps.brightness()?.current())
}

pub async fn brightness_command(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let ObjectOnly(op): ObjectOnly<BrightnessOp> = req_arg(&args, "op")?;
    require_system(&host)?
        .apps
        .brightness()?
        .request(op)
        .await
        .and_then(to_json)
}

pub async fn agents_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    require_system(&host)?
        .apps
        .agents()?
        .current()
        .and_then(to_json)
}

pub async fn mixer_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    to_json(require_system(&host)?.apps.mixer()?.current())
}

pub async fn mixer_command(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let ObjectOnly(op): ObjectOnly<MixerOp> = req_arg(&args, "op")?;
    require_system(&host)?
        .apps
        .mixer()?
        .request(op)
        .await
        .and_then(to_json)
}

pub async fn toggles_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    to_json(require_system(&host)?.apps.toggles()?.current())
}

pub async fn toggles_command(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let ObjectOnly(op): ObjectOnly<TogglesOp> = req_arg(&args, "op")?;
    require_system(&host)?
        .apps
        .toggles()?
        .request(op)
        .await
        .and_then(to_json)
}

pub async fn updates_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    to_json(require_system(&host)?.apps.updates()?.current())
}

pub async fn updates_refresh(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    require_system(&host)?
        .apps
        .updates()?
        .request(crate::core::contract::controls::UpdatesOp::Refresh)
        .await
        .and_then(to_json)
}

pub async fn updates_install(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let manager: UpdateManager = req_arg(&args, "manager")?;
    let service = require_system(&host)?.apps.updates()?;
    let backend = service.current().backend;
    let after = Arc::clone(&service);
    updates_install_helper::launch(manager, backend, move || {
        if let Err(error) = crate::core::runtime::block_on(
            after.request(crate::core::contract::controls::UpdatesOp::Refresh),
        ) {
            tracing::debug!(%error, "Re-check after the update window failed");
        }
    })?;
    Ok(Value::Bool(true))
}

pub async fn tiles_get(host: Arc<AppHost>, _args: Value) -> Result<Value, IslandError> {
    to_json(require_system(&host)?.apps.tiles()?.current())
}

pub async fn tiles_command(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let ObjectOnly(op): ObjectOnly<TilesOp> = req_arg(&args, "op")?;
    require_system(&host)?
        .apps
        .tiles()?
        .request(op)
        .await
        .and_then(to_json)
}

pub async fn test_probe_reply(host: Arc<AppHost>, args: Value) -> Result<Value, IslandError> {
    let id: u32 = req_arg(&args, "id")?;
    let ok: bool = req_arg(&args, "ok")?;
    let value_json: String = req_arg(&args, "valueJson")?;
    let hooks = host
        .services
        .test_hooks
        .lock()
        .map_err(|_| IslandError::internal("test hooks are poisoned"))?
        .clone();
    match hooks {
        Some(hooks) => hooks.reply(id, ok, value_json).map(|()| Value::Null),
        None => Err(IslandError::unsupported("test hooks are not enabled")),
    }
}
