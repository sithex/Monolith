#[cfg(feature = "test-probes")]
use crate::core::testhooks::{ProbeHost, TestHooks};
use crate::core::{
    contract::{
        approvals::ApprovalChanged,
        clipboard::{ClipSummary, ClipboardAdded, ClipboardStatusChanged},
        events::{
            CueKind, IslandCue, IslandStateChanged, PaletteChanged, PowerChanged, SettingsChanged,
            WeatherChanged,
        },
        island::{GeometryAck, GeometryReport, UiKind},
        settings::Settings,
    },
    error::IslandError,
    integrations::{
        clipboard::{ClipOutlet, Clipboard},
        notifications::hub::{Hub, HubOutlet, Notifications, Outbound},
        pump::RestartPolicy,
        system_services::{SystemEvent, SystemOutlet, SystemServices},
    },
    paths::Paths,
    services::{
        approvals::ApprovalSink,
        click_sound::ClickSound,
        degraded,
        frontend::VisualService,
        shutdown::{run as run_shutdown, Step},
        terminal::Terminal,
        workspace::WorkspaceService,
        ServiceConfig, Services,
    },
    singleton::InstanceGuard,
    state::{
        actor::{self, Handle, MonotonicClock, Sink, Snapshot},
        machine::{Effect, Intent},
    },
};
use crate::{
    events::EventBus,
    window_region::{FocusPlan, QtRegionBackend, QtRegionController},
};
#[cfg(feature = "test-probes")]
use serde_json::json;
use serde_json::Value;
use std::{
    sync::{mpsc, Arc, Mutex},
    time::Duration,
};

pub type ClipboardSetter = Arc<dyn Fn(&str) -> Result<(), IslandError> + Send + Sync>;
pub type QuitCallback = Arc<dyn Fn() + Send + Sync>;

struct QmlActorSink {
    events: Arc<EventBus>,
    terminal: Arc<Terminal>,
    clipboard: Arc<Mutex<Option<Arc<Clipboard>>>>,
    quit_cb: QuitCallback,
    click: ClickSound,
    focus_active: bool,
}

impl Sink for QmlActorSink {
    fn apply(&mut self, effects: &[Effect], snapshot: &Snapshot) -> Result<(), IslandError> {
        if effects.contains(&Effect::EmitState) {
            self.events.emit_with_side_page(
                &IslandStateChanged(snapshot.state.clone()),
                effects.iter().find_map(|effect| match effect {
                    Effect::RevealSidePage(trigger) => Some(*trigger),
                    _ => None,
                }),
            )?;
            crate::bridge::sync_tray_via_qt(&snapshot.state);
        }
        let mut focus_handled = false;
        for effect in effects {
            match effect {
                Effect::SetClipboardPaused(paused) => {
                    let clip = self
                        .clipboard
                        .lock()
                        .map_err(|_| IslandError::internal("clipboard slot poisoned"))?
                        .clone()
                        .ok_or_else(|| {
                            IslandError::unavailable(
                                "Clipboard history is unavailable: it failed to start",
                            )
                        })?;
                    clip.set_paused(*paused)?;
                }
                Effect::EmitState | Effect::RevealSidePage(_) => {}
                Effect::PlayClick => {
                    self.click.play();
                    self.events.emit(&IslandCue {
                        kind: CueKind::Click,
                    })?;
                }
                Effect::RequestFocus => {
                    focus_handled = true;
                    if FocusPlan::plan(snapshot.state.mode, true) == FocusPlan::Activate {
                        self.focus_active = true;
                        crate::bridge::set_focus_mode_via_qt(1);
                    }
                }
                Effect::StartTerminal => {
                    tracing::debug!("Terminal start requested");
                }
                Effect::Quit => {
                    (self.quit_cb)();
                }
                Effect::RestartTerminal => {
                    let terminal = Arc::clone(&self.terminal);
                    crate::core::runtime::spawn_blocking(move || {
                        if let Err(error) = terminal.restart() {
                            tracing::warn!(%error, "Tray terminal restart failed");
                        }
                    });
                }
            }
        }
        if !focus_handled
            && effects.contains(&Effect::EmitState)
            && FocusPlan::plan(snapshot.state.mode, false) == FocusPlan::Release
            && self.focus_active
        {
            self.focus_active = false;
            crate::bridge::set_focus_mode_via_qt(0);
        }
        Ok(())
    }
}

struct QmlApprovalSink {
    events: Arc<EventBus>,
    actor: Handle,
}

impl ApprovalSink for QmlApprovalSink {
    fn changed(&self, change: &ApprovalChanged) {
        if let Err(error) = self.events.emit(change) {
            tracing::warn!(%error, "ApprovalChanged emit failed");
        }
    }

    fn arrived(&self, id: &str) {
        if let Err(error) = self
            .actor
            .try_dispatch(Intent::ApprovalShown(id.to_owned()))
        {
            tracing::debug!(%error, "approval notice intent dropped");
        }
    }

    fn cleared(&self, id: &str) {
        if let Err(error) = self
            .actor
            .try_dispatch(Intent::ApprovalCleared(id.to_owned()))
        {
            tracing::debug!(%error, "approval clear intent dropped");
        }
    }
}

struct QmlHubOutlet(Arc<EventBus>);

impl HubOutlet for QmlHubOutlet {
    fn send(&self, event: Outbound) -> Result<(), IslandError> {
        match event {
            Outbound::Popups(e) => self.0.emit(&e),
            Outbound::Snapshot(e) => self.0.emit(&e),
            Outbound::Received(e) => self.0.emit(&e),
            Outbound::Closed(e) => self.0.emit(&e),
            Outbound::Status(e) => self.0.emit(&e),
        }
    }
}

struct QmlClipOutlet(Arc<EventBus>);

impl ClipOutlet for QmlClipOutlet {
    fn added(&self, item: &ClipSummary) -> Result<(), IslandError> {
        self.0.emit(&ClipboardAdded(item.clone()))
    }

    fn status(&self, status: &ClipboardStatusChanged) -> Result<(), IslandError> {
        self.0.emit(status)
    }
}

struct QmlSystemOutlet(Arc<EventBus>);

impl SystemOutlet for QmlSystemOutlet {
    fn send(&self, event: SystemEvent) {
        let res = match event {
            SystemEvent::Power(s) => self.0.emit(&PowerChanged(s)),
            SystemEvent::Weather(s) => self.0.emit(&WeatherChanged(s)),
            SystemEvent::Bluetooth(s) => self.0.emit(&s),
            SystemEvent::Media(s) => self.0.emit(&s),
            SystemEvent::Lyrics(s) => self.0.emit(&s),
            SystemEvent::Equalizer(s) => self.0.emit(&s),
            SystemEvent::ServiceStatus(s) => self.0.emit(&s),
            SystemEvent::Timer(s) => self.0.emit(&s),
            SystemEvent::Scratchpad(s) => self.0.emit(&s),
            SystemEvent::Downloads(s) => self.0.emit(&s),
            SystemEvent::Transfers(s) => self.0.emit(&s),
            SystemEvent::Shelf(s) => self.0.emit(&s),
            SystemEvent::Autoclicker(s) => self.0.emit(&s),
            SystemEvent::Calendar(s) => self.0.emit(&s),
            SystemEvent::Brightness(s) => self.0.emit(&s),
            SystemEvent::Agents(s) => self.0.emit(&s),
            SystemEvent::Mixer(s) => self.0.emit(&s),
            SystemEvent::Toggles(s) => self.0.emit(&s),
            SystemEvent::Updates(s) => self.0.emit(&s),
            SystemEvent::Tiles(s) => self.0.emit(&*s),
        };
        if let Err(error) = res {
            tracing::warn!(%error, "System event emit failed");
        }
    }
}

#[cfg(feature = "test-probes")]
struct QmlProbeHost {
    terminal: Arc<Terminal>,
}

#[cfg(feature = "test-probes")]
impl ProbeHost for QmlProbeHost {
    fn terminal(&self) -> Value {
        json!({
            "ok": true,
            "pid": self.terminal.pid(),
            "running": self.terminal.pid().is_some(),
        })
    }
}

pub struct ActorHost {
    pub handle: Handle,
    task: Mutex<Option<crate::core::runtime::JoinHandle<Result<(), IslandError>>>>,
}

impl ActorHost {
    pub fn shutdown(&self) -> Result<(), IslandError> {
        self.handle.shutdown();
        let task = self
            .task
            .lock()
            .map_err(|_| IslandError::internal("actor slot is poisoned"))?
            .take();
        let Some(task) = task else {
            return Ok(());
        };
        let stopped = crate::core::runtime::block_on(async move {
            tokio::time::timeout(Duration::from_secs(2), task).await
        });
        match stopped {
            Ok(Ok(result)) => result,
            Ok(Err(error)) => Err(IslandError::internal(format!("actor task failed: {error}"))),
            Err(_) => Err(IslandError::internal("actor did not stop within 2 s")),
        }
    }
}

pub struct AppHost {
    pub paths: Paths,
    pub test_instance: bool,
    pub services: Arc<Services>,
    pub visual: Arc<VisualService>,
    pub workspace: Arc<WorkspaceService>,
    pub actor: ActorHost,
    pub clipboard: Option<Arc<Clipboard>>,
    pub notifications: Option<Arc<Notifications>>,
    pub system: Option<Arc<SystemServices>>,
    pub events: Arc<EventBus>,
    pub region: Arc<Mutex<QtRegionController<QtRegionBackend>>>,
    pub click: ClickSound,
    clipboard_setter: ClipboardSetter,
    native_nudge: Mutex<Option<mpsc::SyncSender<crate::native_host::StatusMsg>>>,
    native_host: Mutex<Option<crate::native_host::NativeHost>>,
    instance_guard: Mutex<Option<InstanceGuard>>,
}

impl AppHost {
    pub fn start(
        paths: Paths,
        cfg: &ServiceConfig,
        guard: Option<InstanceGuard>,
        events: Arc<EventBus>,
        clipboard_setter: ClipboardSetter,
        quit_cb: QuitCallback,
    ) -> Result<Arc<Self>, IslandError> {
        let services = Arc::new(Services::new(cfg));
        let initial_settings = services.settings.get()?;
        let visual = Arc::new(VisualService::new(cfg.config_dir.clone())?);
        let workspace = Arc::new(WorkspaceService::new(
            cfg.config_dir.clone(),
            initial_settings.module_registry.clone(),
        )?);

        // Start coalescing forwarders for SettingsChanged & PaletteChanged (plus Visual/Launcher).
        {
            let svc = Arc::clone(&services);
            let vis = Arc::clone(&visual);
            let ws = Arc::clone(&workspace);
            let bus = Arc::clone(&events);
            let svc_p = Arc::clone(&services);
            let vis_p = Arc::clone(&visual);
            let bus_p = Arc::clone(&events);
            services.start_event_forwarders_with(
                move |s: Settings| {
                    if let Err(error) = bus.emit(&SettingsChanged(s)) {
                        tracing::warn!(%error, "SettingsChanged emit failed");
                    }
                    publish_visual_snapshot(&svc, &vis, &bus);
                    if svc.runtime.ui == UiKind::Island {
                        if let Ok(settings) = svc.settings.get() {
                            if let Ok(snap) = ws.launcher_get(&settings.module_registry) {
                                if let Err(error) = bus.emit(&snap) {
                                    tracing::warn!(%error, "LauncherChanged emit failed");
                                }
                            }
                        }
                    }
                },
                move |p| {
                    if let Err(error) = bus_p.emit(&PaletteChanged(p)) {
                        tracing::warn!(%error, "PaletteChanged emit failed");
                    }
                    publish_visual_snapshot(&svc_p, &vis_p, &bus_p);
                },
            );
        }

        // The real desktop plays click feedback; test instances stay silent.
        let click = ClickSound::new(paths.runtime_dir.clone(), !cfg.test_instance);

        // Start StateActor before optional subsystems.
        let clipboard_slot: Arc<Mutex<Option<Arc<Clipboard>>>> = Arc::new(Mutex::new(None));
        let sink = QmlActorSink {
            events: Arc::clone(&events),
            terminal: Arc::clone(&services.terminal),
            clipboard: Arc::clone(&clipboard_slot),
            quit_cb,
            click: click.clone(),
            focus_active: false,
        };
        let (handle, task) = crate::core::runtime::block_on({
            let settings = initial_settings.clone();
            async move { actor::spawn(settings, Arc::new(MonotonicClock::default()), sink) }
        });
        let actor = ActorHost {
            handle: handle.clone(),
            task: Mutex::new(Some(task)),
        };

        services.approvals.set_sink(Arc::new(QmlApprovalSink {
            events: Arc::clone(&events),
            actor: handle.clone(),
        }));

        let degraded = degraded::Degraded::default();
        let clipboard_real = degraded::optional(
            "clipboard",
            Clipboard::new(paths.data_dir.clone(), initial_settings.clone()).and_then(|c| {
                c.start_events_with(
                    Arc::new(QmlClipOutlet(Arc::clone(&events))),
                    RestartPolicy::standard(),
                )?;
                Ok(c)
            }),
            &degraded,
        );
        if let Some(clip) = &clipboard_real {
            *clipboard_slot
                .lock()
                .map_err(|_| IslandError::internal("clipboard slot poisoned"))? =
                Some(Arc::clone(clip));
        }
        let clipboard = clipboard_real.or_else(|| {
            degraded::optional(
                "clipboard-stand-in",
                Clipboard::unavailable(paths.data_dir.clone()),
                &degraded,
            )
        });

        let notifications = degraded::optional(
            "notifications",
            Notifications::start_with(
                Arc::new(QmlHubOutlet(Arc::clone(&events))),
                handle.clone(),
                Arc::clone(&services.settings),
                &paths.runtime_dir,
                std::env::var("DBUS_SESSION_BUS_ADDRESS").unwrap_or_default(),
                RestartPolicy::standard(),
            ),
            &degraded,
        )
        .map(Arc::new);

        let hub = notifications.as_ref().map_or_else(
            || Hub::new(handle.clone(), Arc::clone(&services.settings)),
            |n| Arc::clone(&n.hub),
        );

        let system = degraded::optional(
            "system-services",
            SystemServices::start_with(
                Arc::new(QmlSystemOutlet(Arc::clone(&events))),
                handle,
                Arc::clone(&services.settings),
                clipboard.clone(),
                &initial_settings,
                cfg.test_instance,
                hub,
                &paths.data_dir,
            ),
            &degraded,
        )
        .map(Arc::new);

        if let Some(sys) = &system {
            if let Ok(layout) = workspace.layout_get() {
                if let Err(error) = sys
                    .apps
                    .side_buttons(layout.layout.buttons.iter().map(|b| &b.action))
                {
                    tracing::warn!(%error, "Side button services not started");
                }
            }
        }

        services.start_palette_watcher(crate::core::services::profile_dir(
            std::env::var_os("HERMES_HOME"),
            &cfg.home,
        ));

        #[cfg(feature = "test-probes")]
        {
            let probe_host = Arc::new(QmlProbeHost {
                terminal: Arc::clone(&services.terminal),
            });
            let hooks = TestHooks::maybe_start(cfg.test_hooks, &paths.data_dir, probe_host)?;
            *services
                .test_hooks
                .lock()
                .map_err(|_| IslandError::internal("test hooks slot is poisoned"))? =
                hooks.map(Arc::new);
        }

        let failed = degraded.failed();
        if !failed.is_empty() {
            tracing::warn!(?failed, "Island started without some optional subsystems");
        }

        Ok(Arc::new(Self {
            paths,
            test_instance: cfg.test_instance,
            services,
            visual,
            workspace,
            actor,
            clipboard,
            notifications,
            system,
            events,
            region: Arc::new(Mutex::new(QtRegionController::new(
                QtRegionBackend::new(),
                false,
                None,
            ))),
            click,
            clipboard_setter,
            native_nudge: Mutex::new(None),
            native_host: Mutex::new(None),
            instance_guard: Mutex::new(guard),
        }))
    }

    pub async fn invoke_json(
        self: &Arc<Self>,
        command: &str,
        args_json: &str,
    ) -> Result<String, IslandError> {
        let trimmed = args_json.trim();
        let args: Value = if trimmed.is_empty() {
            Value::Object(Default::default())
        } else {
            serde_json::from_str(trimmed)
                .map_err(|e| IslandError::invalid(format!("Invalid arguments JSON: {e}")))?
        };
        let value = crate::events::dispatch_generated(Arc::clone(self), command, args).await?;
        serde_json::to_string(&value)
            .map_err(|e| IslandError::internal(format!("Failed to serialize command reply: {e}")))
    }

    pub fn require_notifications(&self) -> Result<&Notifications, IslandError> {
        self.notifications.as_deref().ok_or_else(|| {
            IslandError::unavailable("Notifications are unavailable: they failed to start")
        })
    }
    pub fn notification_hub(&self) -> Result<Arc<Hub>, IslandError> {
        Ok(self.require_notifications()?.hub.clone())
    }
    pub fn require_clipboard(&self) -> Result<Arc<Clipboard>, IslandError> {
        self.clipboard.clone().ok_or_else(|| {
            IslandError::unavailable("Clipboard history is unavailable: it failed to start")
        })
    }
    pub fn require_system(&self) -> Result<&SystemServices, IslandError> {
        self.system.as_deref().ok_or_else(|| {
            IslandError::unavailable("System services are unavailable: they failed to start")
        })
    }
    pub fn terminal_sink(&self) -> Arc<dyn crate::core::services::terminal::TerminalSink> {
        let events = self.events.clone();
        // Terminal output goes out as a Qt event signal.
        Arc::new(move |event| match serde_json::to_string(&event) {
            Ok(json) => {
                events.emit_raw(crate::events::TERMINAL_EVENT_NAME, json);
                true
            }
            Err(_) => false,
        })
    }
    pub fn publish_visual(&self) {
        publish_visual_snapshot(&self.services, &self.visual, &self.events);
    }

    pub fn set_clipboard_text(&self, text: &str) -> Result<(), IslandError> {
        (self.clipboard_setter)(text)
    }

    pub fn take_instance_guard(&self) -> Option<InstanceGuard> {
        self.instance_guard.lock().ok().and_then(|mut g| g.take())
    }

    pub fn set_native_nudge(&self, tx: mpsc::SyncSender<crate::native_host::StatusMsg>) {
        if let Ok(mut slot) = self.native_nudge.lock() {
            *slot = Some(tx);
        }
    }

    pub fn set_native_host(&self, nh: crate::native_host::NativeHost) {
        if let Ok(mut slot) = self.native_host.lock() {
            *slot = Some(nh);
        }
    }

    pub fn nudge_native(&self) {
        if let Ok(slot) = self.native_nudge.lock() {
            if let Some(tx) = slot.as_ref() {
                let _ = tx.try_send(crate::native_host::StatusMsg::Refresh);
            }
        }
    }

    pub fn configure_region(
        &self,
        win_x: i32,
        win_y: i32,
        win_w: i32,
        win_h: i32,
        native_pill: bool,
        pill: Option<crate::core::contract::island::RoundedRect>,
    ) -> Result<(), IslandError> {
        let mut guard = self
            .region
            .lock()
            .map_err(|_| IslandError::internal("region lock poisoned"))?;
        let mut backend = QtRegionBackend::new();
        backend.set_window_bounds(win_x, win_y, win_w, win_h);
        *guard = QtRegionController::new(backend, native_pill, pill);
        guard.install()
    }

    /// Applies a geometry report on the calling thread: the GUI thread uses this so the mask and
    /// blur land in the same frame as the QML. A report for another revision or mode than the
    /// current state changes nothing and answers `applied: false`.
    pub fn report_geometry(&self, report: &GeometryReport) -> Result<GeometryAck, IslandError> {
        let ack = {
            let mut region = self
                .region
                .lock()
                .map_err(|_| IslandError::internal("region lock poisoned"))?;
            // Read the state only after taking the lock, so a newer report cannot slip in between.
            let current = self.actor.handle.state();
            if report.state_rev != current.rev || report.mode != current.mode {
                return Ok(GeometryAck {
                    applied: false,
                    rows: region.applied_row_count(),
                });
            }
            region.report(report)?
        };
        // Unlocked first: the status writer this wakes reads the region too.
        if ack.applied {
            self.nudge_native();
        }
        Ok(ack)
    }

    pub fn reapply_region(&self) -> Result<(), IslandError> {
        let mut guard = self
            .region
            .lock()
            .map_err(|_| IslandError::internal("region lock poisoned"))?;
        guard.reapply()
    }

    pub fn shutdown(&self) {
        let secs = Duration::from_secs;
        let clipboard = self.clipboard.clone();
        let system = self.system.clone();
        let notifications = self.notifications.clone();
        let services = Arc::clone(&self.services);

        let steps = vec![
            Step::new("clipboard", secs(2), move || match clipboard {
                Some(c) => c.shutdown().map_err(|e| e.to_string()),
                None => Ok(()),
            }),
            Step::new("system-services", secs(3), move || {
                if let Some(s) = system {
                    s.shutdown();
                }
                Ok(())
            }),
            Step::new("notifications", secs(5), move || match notifications {
                Some(n) => n.shutdown().map_err(|e| e.to_string()),
                None => Ok(()),
            }),
        ];
        run_shutdown(steps, secs(8));

        if let Err(error) = self.actor.shutdown() {
            tracing::warn!(%error, "State actor shutdown failed");
        }
        if let Ok(mut nh) = self.native_host.lock() {
            if let Some(native) = nh.take() {
                native.shutdown();
            }
        }
        services.shutdown();
        if let Ok(mut guard) = self.instance_guard.lock() {
            guard.take();
        }
    }
}

#[derive(Clone)]
pub struct QmlCommandHost(pub Arc<AppHost>);
impl std::ops::Deref for QmlCommandHost {
    type Target = AppHost;
    fn deref(&self) -> &Self::Target {
        &self.0
    }
}

impl crate::core::commands::shared::CommandHost for QmlCommandHost {
    fn services(&self) -> &Services {
        &self.services
    }
    fn actor(&self) -> &Handle {
        &self.actor.handle
    }
    fn workspace(&self) -> &Arc<WorkspaceService> {
        &self.workspace
    }
    fn visual(&self) -> &VisualService {
        &self.visual
    }
    fn notifications(
        &self,
    ) -> Option<(
        Arc<Hub>,
        Arc<crate::core::integrations::service_status::Reporter>,
    )> {
        self.notifications
            .as_ref()
            .map(|n| (n.hub.clone(), n.status.clone()))
    }
    fn clipboard(&self) -> Option<Arc<Clipboard>> {
        self.clipboard.clone()
    }
    fn system(&self) -> Option<Arc<SystemServices>> {
        self.system.clone()
    }
    fn set_skip_taskbar(&self, _skip: bool) -> Result<(), IslandError> {
        // Layer-shell surfaces have no taskbar entry to toggle.
        Ok(())
    }
    fn emit_visual(
        &self,
        snapshot: &crate::core::contract::frontend::VisualChanged,
    ) -> Result<(), IslandError> {
        self.events.emit(snapshot)
    }
    fn emit_launcher(
        &self,
        snapshot: &crate::core::contract::workspace::LauncherChanged,
    ) -> Result<(), IslandError> {
        self.events.emit(snapshot)
    }
    fn emit_layout(
        &self,
        snapshot: &crate::core::contract::workspace::LayoutChanged,
    ) -> Result<(), IslandError> {
        self.events.emit(snapshot)
    }
    fn scheme_changed(&self) {
        self.publish_visual();
        self.nudge_native();
    }
    fn report_geometry(&self, report: &GeometryReport) -> Result<GeometryAck, IslandError> {
        self.0.report_geometry(report)
    }
    fn write_clipboard(&self, text: &str) -> Result<(), IslandError> {
        // The configured Qt setter marshals selection ownership to the GUI thread.
        self.set_clipboard_text(text)
    }
}

fn publish_visual_snapshot(services: &Services, visual: &VisualService, events: &EventBus) {
    if services.runtime.ui != UiKind::Island {
        return;
    }
    match visual.snapshot(services, None) {
        Ok(snapshot) => {
            if let Err(error) = events.emit(&snapshot) {
                tracing::warn!(%error, "VisualChanged emit failed");
            }
        }
        Err(error) => tracing::warn!(%error, "Visual snapshot unavailable"),
    }
}
