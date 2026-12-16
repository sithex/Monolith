//! Toolkit-independent command implementations. Frontends only decode arguments and supply
//! services or a host; validation, transactions and subsystem effects belong here.
use super::{
    blocking,
    workspace::{serialized_settings, settings_guard},
};
use crate::contract::terminal::TerminalSnapshot;
use crate::{
    contract::{
        agent_live::*,
        ai::*,
        approvals::*,
        apps::*,
        claude_code::*,
        clipboard::*,
        controls::*,
        frontend::*,
        island::*,
        notify::IslandNotification,
        palette::Palette,
        settings::{Settings, SettingsPatch},
        system::*,
        tiles::*,
        workspace::*,
    },
    error::IslandError,
    integrations::{
        clipboard::Clipboard,
        notifications::hub::{Hub, Notifications},
        service_status::Reporter,
        system_services::SystemServices,
    },
    services::{
        frontend::VisualService, terminal::TerminalSink, workspace::WorkspaceService, Services,
    },
    state::{actor::Handle, machine::Intent},
};
use std::sync::Arc;

// These commands were already toolkit-independent before the split.
pub use super::fonts::load_font_families as font_families;
pub use super::settings::query_display_outputs as display_outputs;
pub use super::terminal::open_link as terminal_open_link;
pub use crate::integrations::notifications::popup_commands::execute_popup_op as notification_popup;

/// A host locks its native geometry owner before the shared revision check. This keeps
/// authority sampling serialized with region application, without importing a GUI toolkit.
pub trait GeometryGuard {
    fn state(&self) -> IslandState;
    fn actor_geometry(&self) -> bool;
    fn applied_rows(&self) -> u16;
    fn apply(&mut self, report: &GeometryReport) -> Result<GeometryAck, IslandError>;
}
pub trait GeometryHost: Clone + Send + Sync + 'static {
    type Guard<'a>: GeometryGuard
    where
        Self: 'a;
    fn lock_geometry(&self) -> Result<Self::Guard<'_>, IslandError>;
    fn geometry_applied(&self);
}
pub async fn island_report_geometry<H: GeometryHost>(
    host: H,
    report: GeometryReport,
) -> Result<GeometryAck, IslandError> {
    blocking(move || {
        let mut controller = host.lock_geometry()?;
        // Read authority only AFTER taking the region lock.
        let current = controller.state();
        if controller.actor_geometry()
            && (report.state_rev != current.rev || report.mode != current.mode)
        {
            return Ok(GeometryAck {
                applied: false,
                rows: controller.applied_rows(),
            });
        }
        let ack = controller.apply(&report)?;
        drop(controller);
        if ack.applied {
            host.geometry_applied();
        }
        Ok(ack)
    })
    .await
}

/// Only toolkit ownership/effects live behind this interface. Optional subsystems are
/// snapshots of managed handles so blocking workers never borrow frontend state guards.
pub trait CommandHost: Clone + Send + Sync + 'static {
    fn services(&self) -> &Services;
    fn actor(&self) -> &Handle;
    fn workspace(&self) -> &Arc<WorkspaceService>;
    fn visual(&self) -> &VisualService;
    fn notifications(&self) -> Option<(Arc<Hub>, Arc<Reporter>)>;
    fn clipboard(&self) -> Option<Arc<Clipboard>>;
    fn system(&self) -> Option<Arc<SystemServices>>;
    fn set_skip_taskbar(&self, skip: bool) -> Result<(), IslandError>;
    fn emit_visual(&self, snapshot: &VisualChanged) -> Result<(), IslandError>;
    fn emit_launcher(&self, snapshot: &LauncherChanged) -> Result<(), IslandError>;
    fn emit_layout(&self, snapshot: &LayoutChanged) -> Result<(), IslandError>;
    fn scheme_changed(&self);
}

/// Clipboard ownership differs: GTK queues to its main thread; Qt uses its GUI queue.
pub trait ClipboardHost {
    fn write_clipboard(
        self,
        text: String,
    ) -> impl std::future::Future<Output = Result<(), IslandError>> + Send;
}

pub async fn settings_get(services: &Services) -> Result<Settings, IslandError> {
    let settings = Arc::clone(&services.settings);
    blocking(move || settings.get()).await
}
pub async fn settings_defaults() -> Result<Settings, IslandError> {
    Ok(Settings::default())
}
pub async fn settings_patch<H: CommandHost>(
    host: H,
    patch: SettingsPatch,
) -> Result<Settings, IslandError> {
    let _workspace_transaction = settings_guard().await;
    let service = Arc::clone(&host.services().settings);
    let requested = patch.clone();
    let next = blocking(move || service.patch(&requested)).await?;
    if host.services().overlay && patch.show_in_taskbar.is_some() {
        host.set_skip_taskbar(!next.show_in_taskbar)?;
    }
    host.actor().settings(next.clone()).await?;
    if let Some((hub, _)) = host.notifications() {
        blocking(move || hub.refresh_policy()).await?;
    }
    if let Some(clipboard) = host.clipboard() {
        let settings = host.services().settings.clone();
        blocking(move || clipboard.configure(settings.get()?)).await?;
    }
    if let Some(system) = host.system() {
        let configured = next.clone();
        blocking(move || system.configure(&configured)).await?;
    }
    host.services().settings_topic.publish(next.clone());
    Ok(next)
}
pub async fn palette_get(services: &Services) -> Result<Palette, IslandError> {
    let palette = Arc::clone(&services.palette);
    blocking(move || palette.get()).await
}
pub async fn hermes_theme_sync(
    services: &Services,
    palette: Option<Palette>,
) -> Result<String, IslandError> {
    let service = Arc::clone(&services.palette);
    blocking(move || service.sync_hermes_theme(palette.as_ref())).await
}
pub async fn notch_scheme_set<H: CommandHost>(
    host: H,
    palette: Option<Palette>,
) -> Result<(), IslandError> {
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
        if !roles
            .iter()
            .all(|r| crate::contract::settings::is_hex_color(r))
        {
            return Err(IslandError::invalid("Invalid scheme palette"));
        }
    }
    let mut slot = host
        .services()
        .scheme_palette
        .lock()
        .map_err(|_| IslandError::internal("Scheme palette poisoned"))?;
    let next = crate::services::palette::NotchScheme::from(palette);
    if *slot != next {
        *slot = next;
        drop(slot);
        host.scheme_changed();
    }
    Ok(())
}
pub async fn visual_get<H: CommandHost>(host: H) -> Result<VisualChanged, IslandError> {
    blocking(move || host.visual().snapshot(host.services(), None)).await
}
pub async fn appearance_set<H: CommandHost>(
    host: H,
    appearance: Appearance,
) -> Result<VisualChanged, IslandError> {
    blocking(move || {
        let snapshot = host.visual().snapshot(host.services(), Some(appearance))?;
        host.emit_visual(&snapshot)
            .map_err(|_| IslandError::internal("Cannot publish appearance"))?;
        Ok(snapshot)
    })
    .await
}
pub async fn launcher_get<H: CommandHost>(host: H) -> Result<LauncherChanged, IslandError> {
    let _guard = settings_guard().await;
    blocking(move || {
        host.workspace()
            .launcher_get(&host.services().settings.get()?.module_registry)
    })
    .await
}
pub async fn launcher_command<H: CommandHost>(
    host: H,
    op: LauncherOp,
) -> Result<LauncherChanged, IslandError> {
    serialized_settings(async move {
        let worker = host.clone();
        let snapshot = if matches!(op, LauncherOp::Commit {}) {
            let patch = blocking(move || {
                let current = worker.services().settings.get()?;
                worker.workspace().prepare_commit(&current.module_registry)
            })
            .await?;
            if let Some(patch) = patch {
                let persisted = settings_patch(host.clone(), patch).await?;
                let worker = host.clone();
                blocking(move || worker.workspace().committed(&persisted.module_registry)).await?
            } else {
                let worker = host.clone();
                blocking(move || {
                    worker
                        .workspace()
                        .launcher_get(&worker.services().settings.get()?.module_registry)
                })
                .await?
            }
        } else {
            blocking(move || {
                worker
                    .workspace()
                    .launcher_command(&worker.services().settings.get()?.module_registry, &op)
            })
            .await?
        };
        host.emit_launcher(&snapshot)
            .map_err(|_| IslandError::internal("Cannot publish launcher snapshot"))?;
        Ok(snapshot)
    })
    .await
}
pub async fn layout_get(workspace: Arc<WorkspaceService>) -> Result<LayoutChanged, IslandError> {
    blocking(move || workspace.layout_get()).await
}
pub async fn layout_command<H: CommandHost>(
    host: H,
    op: LayoutOp,
) -> Result<LayoutChanged, IslandError> {
    let workspace = host.workspace().clone();
    let snapshot = blocking(move || workspace.layout_command(op)).await?;
    if let Some(system) = host.system() {
        let buttons = snapshot.layout.buttons.iter().map(|b| &b.action);
        if let Err(error) = system.apps.side_buttons(buttons) {
            tracing::warn!(%error, "Side button services not updated");
        }
    }
    host.emit_layout(&snapshot)
        .map_err(|_| IslandError::internal("Cannot publish layout snapshot"))?;
    Ok(snapshot)
}
pub async fn layout_geometry(
    workspace: Arc<WorkspaceService>,
    query: LayoutGeometryQuery,
) -> Result<LayoutGeometry, IslandError> {
    blocking(move || workspace.layout_geometry(query)).await
}
pub async fn island_bootstrap<H: CommandHost>(host: H) -> Result<BootstrapSnapshot, IslandError> {
    let state = host.actor().snapshot().await?.state;
    let notifications = host.notifications();
    let clipboard = host.clipboard();
    let system = host.system();
    blocking(move || {
        let parts = super::island::optional_parts(notifications, clipboard.as_deref(), system)?;
        Ok(BootstrapSnapshot {
            apps: parts.apps,
            runtime: host.services().runtime.clone(),
            state,
            settings: host.services().settings.get()?,
            palette: host.services().palette.get()?,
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
}
pub async fn island_dispatch(actor: &Handle, intent: UiIntent) -> Result<IslandState, IslandError> {
    Ok(actor.dispatch_ui(intent.into()).await?.state)
}

pub async fn terminal_attach(
    services: &Services,
    sink: Arc<dyn TerminalSink>,
) -> Result<TerminalSnapshot, IslandError> {
    let terminal = Arc::clone(&services.terminal);
    blocking(move || terminal.attach(sink)).await
}
pub async fn terminal_input(services: &Services, data: String) -> Result<(), IslandError> {
    let terminal = Arc::clone(&services.terminal);
    blocking(move || terminal.input(&data)).await
}
pub async fn terminal_resize(services: &Services, cols: u16, rows: u16) -> Result<(), IslandError> {
    let terminal = Arc::clone(&services.terminal);
    blocking(move || terminal.resize(cols, rows)).await
}
pub async fn terminal_copy<H: ClipboardHost>(host: H, text: String) -> Result<(), IslandError> {
    if text.is_empty() {
        return Ok(());
    }
    host.write_clipboard(text).await
}
pub async fn terminal_restart(services: &Services) -> Result<TerminalSnapshot, IslandError> {
    let terminal = Arc::clone(&services.terminal);
    blocking(move || terminal.restart()).await
}
pub async fn terminal_ack(services: &Services, seq: u32) -> Result<(), IslandError> {
    services.terminal.ack(seq);
    Ok(())
}

pub async fn system_stats(services: &Services) -> Result<SystemStats, IslandError> {
    let stats = Arc::clone(&services.stats);
    blocking(move || stats.sample()).await
}
pub async fn monolith_cost(services: &Services) -> Result<MonolithCost, IslandError> {
    let stats = Arc::clone(&services.stats);
    blocking(move || stats.monolith_cost()).await
}
pub async fn process_list(services: &Services) -> Result<ProcessList, IslandError> {
    let stats = Arc::clone(&services.stats);
    blocking(move || stats.processes()).await
}
pub async fn process_kill(
    services: &Services,
    pid: u32,
    start_ticks: f64,
    signal: KillSignal,
) -> Result<(), IslandError> {
    let stats = Arc::clone(&services.stats);
    blocking(move || stats.kill(pid, start_ticks, signal)).await
}
pub async fn ai_usage(services: &Services, force: bool) -> Result<AiUsage, IslandError> {
    let ai = Arc::clone(&services.ai);
    blocking(move || ai.usage_with(force)).await
}
pub async fn ai_connect(
    services: &Services,
    provider: AiProvider,
) -> Result<AiConnectResult, IslandError> {
    let ai = Arc::clone(&services.ai);
    blocking(move || Ok(ai.connect(provider))).await
}
pub async fn agent_live_raw(
    services: &Services,
    req: AgentLiveRequest,
) -> Result<AgentLiveRaw, IslandError> {
    let live = Arc::clone(&services.agent_live);
    let terminal_pid = services.terminal.pid();
    blocking(move || Ok(live.raw(&req, terminal_pid))).await
}
pub async fn agent_live_poll(
    services: &Services,
    req: AgentLivePollRequest,
) -> Result<AgentLivePollResponse, IslandError> {
    match req {
        AgentLivePollRequest::Raw(req) => agent_live_raw(services, req)
            .await
            .map(|raw| AgentLivePollResponse::Raw(Box::new(raw))),
        AgentLivePollRequest::View(req) => {
            let live = Arc::clone(&services.agent_live);
            let terminal_pid = services.terminal.pid();
            blocking(move || {
                Ok(AgentLivePollResponse::View(Box::new(
                    live.view(req.view, terminal_pid),
                )))
            })
            .await
        }
    }
}

pub async fn agent_live_blocks(
    services: &Services,
    op: AgentLiveBlocksOp,
) -> Result<AgentLiveBlocks, IslandError> {
    let live = Arc::clone(&services.agent_live);
    blocking(move || live.blocks(op)).await
}
pub async fn claude_code_raw(
    services: &Services,
    req: ClaudeCodeRequest,
) -> Result<ClaudeCodeRaw, IslandError> {
    let svc = Arc::clone(&services.claude_code);
    blocking(move || Ok(svc.raw(&req))).await
}
pub async fn voice_command(services: &Services, op: VoiceOp) -> Result<VoiceStatus, IslandError> {
    let voice = Arc::clone(&services.voice);
    blocking(move || voice.run(op)).await
}
pub async fn voice_panel(services: &Services, op: VoicePanelOp) -> Result<VoicePanel, IslandError> {
    let voice = Arc::clone(&services.voice);
    blocking(move || voice.panel(op)).await
}
pub async fn approval_get(services: &Services) -> Result<ApprovalChanged, IslandError> {
    Ok(services.approvals.snapshot())
}
pub async fn approval_answer(
    services: &Services,
    answer: ApprovalAnswer,
) -> Result<ApprovalChanged, IslandError> {
    let approvals = Arc::clone(&services.approvals);
    let terminal = Arc::clone(&services.terminal);
    blocking(move || approvals.answer(&answer.prompt_id, &answer.choice, terminal.as_ref())).await
}
pub async fn desktop_apps_list(
) -> Result<Vec<crate::contract::desktop_apps::DesktopApp>, IslandError> {
    blocking(|| Ok(crate::services::desktop_apps::list())).await
}
pub async fn desktop_app_launch(desktop_id: String) -> Result<(), IslandError> {
    blocking(move || crate::services::desktop_apps::launch(&desktop_id)).await
}
pub async fn test_probe_reply(
    _services: &Services,
    _id: u32,
    _ok: bool,
    _value_json: String,
) -> Result<(), IslandError> {
    Err(IslandError::unsupported("test hooks are not enabled"))
}

pub async fn notifications_list(
    notifications: &Notifications,
) -> Result<Vec<IslandNotification>, IslandError> {
    let hub = notifications.hub.clone();
    blocking(move || hub.list()).await
}
pub async fn notifications_dismiss(
    notifications: &Notifications,
    id: String,
) -> Result<(), IslandError> {
    if id.is_empty() || id.len() > 256 {
        return Err(IslandError::invalid("Invalid notification id"));
    }
    let hub = notifications.hub.clone();
    blocking(move || hub.dismiss(&id)).await
}
pub async fn notifications_clear(notifications: &Notifications) -> Result<(), IslandError> {
    let hub = notifications.hub.clone();
    blocking(move || hub.clear()).await
}
pub async fn notification_sounds() -> Result<Vec<String>, IslandError> {
    blocking(|| Ok(crate::integrations::notifications::effects::installed_sounds())).await
}
pub async fn notification_sound_preview(id: String) -> Result<(), IslandError> {
    crate::integrations::notifications::effects::preview(&id)
}
pub async fn clipboard_list(
    clipboard: Arc<Clipboard>,
    query: Option<String>,
    limit: u16,
) -> Result<Vec<ClipSummary>, IslandError> {
    blocking(move || clipboard.list(query.as_deref(), limit)).await
}
pub async fn clipboard_get(
    clipboard: Arc<Clipboard>,
    id: String,
) -> Result<ClipContent, IslandError> {
    blocking(move || clipboard.get(&id)).await
}
pub async fn clipboard_copy(clipboard: Arc<Clipboard>, id: String) -> Result<(), IslandError> {
    blocking(move || clipboard.copy(&id)).await
}
pub async fn clipboard_pin(
    clipboard: Arc<Clipboard>,
    id: String,
    pinned: bool,
) -> Result<(), IslandError> {
    blocking(move || clipboard.pin(&id, pinned)).await
}
pub async fn clipboard_delete(clipboard: Arc<Clipboard>, id: String) -> Result<(), IslandError> {
    blocking(move || clipboard.delete(&id)).await
}
pub async fn clipboard_clear(clipboard: Arc<Clipboard>) -> Result<(), IslandError> {
    blocking(move || clipboard.clear()).await
}
pub async fn clipboard_set_paused(actor: &Handle, paused: bool) -> Result<(), IslandError> {
    actor.dispatch(Intent::SetClipboardPaused(paused)).await?;
    Ok(())
}
pub async fn weather_refresh(system: &SystemServices) -> Result<WeatherState, IslandError> {
    let weather = Arc::clone(&system.weather);
    weather.refresh().await
}
pub async fn weather_geocode(
    system: &SystemServices,
    query: String,
) -> Result<Vec<GeoPlace>, IslandError> {
    let weather = Arc::clone(&system.weather);
    weather.geocode(&query).await
}
pub async fn media_control(system: &SystemServices, cmd: MediaCommand) -> Result<(), IslandError> {
    let media = Arc::clone(&system.media);
    media.control(cmd).await
}
pub async fn media_set_visible(system: &SystemServices, visible: bool) -> Result<(), IslandError> {
    system.equalizer.set_visible(visible);
    Ok(())
}
pub async fn agents_get(system: &SystemServices) -> Result<AgentsChanged, IslandError> {
    system.apps.agents()?.current()
}
pub async fn brightness_get(system: &SystemServices) -> Result<BrightnessChanged, IslandError> {
    Ok(system.apps.brightness()?.current())
}
pub async fn brightness_command(
    system: &SystemServices,
    op: BrightnessOp,
) -> Result<BrightnessChanged, IslandError> {
    system.apps.brightness()?.request(op).await
}
pub async fn mixer_get(system: &SystemServices) -> Result<MixerChanged, IslandError> {
    Ok(system.apps.mixer()?.current())
}
pub async fn mixer_command(
    system: &SystemServices,
    op: MixerOp,
) -> Result<MixerChanged, IslandError> {
    system.apps.mixer()?.request(op).await
}
pub async fn toggles_get(system: &SystemServices) -> Result<TogglesChanged, IslandError> {
    Ok(system.apps.toggles()?.current())
}
pub async fn toggles_command(
    system: &SystemServices,
    op: TogglesOp,
) -> Result<TogglesChanged, IslandError> {
    system.apps.toggles()?.request(op).await
}
pub async fn updates_get(system: &SystemServices) -> Result<UpdatesChanged, IslandError> {
    Ok(system.apps.updates()?.current())
}
pub async fn updates_refresh(system: &SystemServices) -> Result<UpdatesChanged, IslandError> {
    system.apps.updates()?.request(UpdatesOp::Refresh).await
}
pub async fn updates_install(
    system: &SystemServices,
    manager: UpdateManager,
) -> Result<bool, IslandError> {
    let service = system.apps.updates()?;
    let backend = service.current().backend;
    let after = service.clone();
    crate::integrations::updates::install::launch(manager, backend, move || {
        if let Err(error) = crate::runtime::block_on(after.request(UpdatesOp::Refresh)) {
            tracing::debug!(%error, "Re-check after the update window failed");
        }
    })?;
    Ok(true)
}
pub async fn tiles_get(system: &SystemServices) -> Result<TilesChanged, IslandError> {
    Ok(system.apps.tiles()?.current())
}
pub async fn tiles_command(
    system: &SystemServices,
    op: TilesOp,
) -> Result<TilesChanged, IslandError> {
    system.apps.tiles()?.request(op).await
}
pub async fn timer_get(system: &SystemServices) -> Result<TimerChanged, IslandError> {
    system.apps.timer()?.request(None).await
}
pub async fn timer_command(
    system: &SystemServices,
    op: TimerOp,
) -> Result<TimerChanged, IslandError> {
    system.apps.timer()?.request(Some(op)).await
}
pub async fn scratchpad_get(system: &SystemServices) -> Result<ScratchpadChanged, IslandError> {
    let s = system.apps.scratchpad()?;
    blocking(move || s.current()).await
}
pub async fn scratchpad_command(
    system: &SystemServices,
    op: ScratchpadOp,
) -> Result<ScratchpadChanged, IslandError> {
    let s = system.apps.scratchpad()?;
    blocking(move || s.apply(s.now(), op)).await
}
pub async fn downloads_get(system: &SystemServices) -> Result<DownloadsChanged, IslandError> {
    let s = system.apps.downloads()?;
    blocking(move || s.current()).await
}
pub async fn downloads_open(
    system: &SystemServices,
    name: String,
    op: OpenDownload,
) -> Result<(), IslandError> {
    let s = system.apps.downloads()?;
    blocking(move || s.open(&name, op)).await
}
pub async fn transfers_get(system: &SystemServices) -> Result<TransfersChanged, IslandError> {
    Ok(system.apps.transfers.current())
}
pub async fn transfer_reveal(system: &SystemServices, id: String) -> Result<(), IslandError> {
    super::apps::validate_transfer_id(&id)?;
    let s = system.apps.transfers.clone();
    blocking(move || s.reveal(&id)).await
}
pub async fn shelf_get(system: &SystemServices) -> Result<ShelfChanged, IslandError> {
    let s = system.apps.shelf.clone();
    blocking(move || s.current()).await
}
pub async fn shelf_command(
    system: &SystemServices,
    op: ShelfOp,
) -> Result<ShelfChanged, IslandError> {
    super::apps::validate_shelf_op(&op)?;
    let s = system.apps.shelf.clone();
    blocking(move || s.command(op)).await
}
pub async fn autoclicker_get(system: &SystemServices) -> Result<AutoclickerChanged, IslandError> {
    let s = system.apps.autoclicker.clone();
    blocking(move || s.current()).await
}
pub async fn autoclicker_command(
    system: &SystemServices,
    op: AutoclickerOp,
) -> Result<AutoclickerChanged, IslandError> {
    let s = system.apps.autoclicker.clone();
    blocking(move || s.command(op)).await
}
fn now_ms() -> Result<f64, IslandError> {
    Ok(std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_err(|_| IslandError::unavailable("Wall clock unavailable"))?
        .as_secs_f64()
        * 1000.)
}
pub async fn calendar_get(
    system: &SystemServices,
    query: CalendarQuery,
) -> Result<CalendarChanged, IslandError> {
    super::apps::validate_calendar_query(&query)?;
    let now = now_ms()?;
    let s = system.apps.calendar()?;
    blocking(move || {
        s.current(
            now,
            query.start_s as i64,
            query.end_s as i64,
            query.local_offset_s,
        )
    })
    .await
}
pub async fn calendar_command(system: &SystemServices, op: CalendarOp) -> Result<(), IslandError> {
    let s = system.apps.calendar()?;
    blocking(move || s.apply(op)).await
}
pub async fn calendar_refresh(system: &SystemServices) -> Result<(), IslandError> {
    let s = system.apps.calendar()?;
    let now = now_ms()?;
    s.refresh(now).await
}
pub async fn calendar_set_subscription(
    system: &SystemServices,
    url: Option<String>,
) -> Result<(), IslandError> {
    super::apps::validate_calendar_url(url.as_deref())?;
    let s = system.apps.calendar()?;
    let now = now_ms()?;
    s.set_subscription(url, now).await
}
