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
    testhooks::{ProbeHost, TestHooks},
};
use crate::events::EventBus;
use serde_json::{json, Value};
use std::{
    sync::{Arc, Mutex},
    time::Duration,
};

pub type ClipboardSetter = Arc<dyn Fn(&str) -> Result<(), IslandError> + Send + Sync>;
pub type QuitCallback = Arc<dyn Fn() + Send + Sync>;

struct QmlActorSink {
    events: Arc<EventBus>,
    terminal: Arc<Terminal>,
    clipboard: Mutex<Option<Arc<Clipboard>>>,
    quit_cb: QuitCallback,
}

impl Sink for QmlActorSink {
    fn apply(&mut self, effects: &[Effect], snapshot: &Snapshot) -> Result<(), IslandError> {
        if effects.contains(&Effect::EmitState) {
            self.events
                .emit(&IslandStateChanged(snapshot.state.clone()))?;
        }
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
                Effect::EmitState => {}
                Effect::PlayClick => {
                    self.events.emit(&IslandCue {
                        kind: CueKind::Click,
                    })?;
                }
                Effect::RequestFocus => {
                    tracing::debug!("Island focus requested (P3 bridge)");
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

struct QmlProbeHost {
    terminal: Arc<Terminal>,
}

impl ProbeHost for QmlProbeHost {
    fn eval(&self, _script: &str) -> Result<(), IslandError> {
        Err(IslandError::unsupported(
            "QML eval probe is not active in P3",
        ))
    }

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
    pub services: Arc<Services>,
    pub visual: Arc<VisualService>,
    pub workspace: Arc<WorkspaceService>,
    pub actor: ActorHost,
    pub clipboard: Option<Arc<Clipboard>>,
    pub notifications: Option<Arc<Notifications>>,
    pub system: Option<Arc<SystemServices>>,
    pub events: Arc<EventBus>,
    clipboard_setter: ClipboardSetter,
    geometry: Mutex<Option<GeometryReport>>,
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

        // Start StateActor before optional subsystems.
        let sink = QmlActorSink {
            events: Arc::clone(&events),
            terminal: Arc::clone(&services.terminal),
            clipboard: Mutex::new(None),
            quit_cb,
        };
        let clipboard_slot_init = Arc::clone(&services);
        let _ = clipboard_slot_init;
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
        let clipboard = degraded::optional(
            "clipboard",
            Clipboard::new(paths.data_dir.clone(), initial_settings.clone()).and_then(|c| {
                c.start_events_with(
                    Arc::new(QmlClipOutlet(Arc::clone(&events))),
                    RestartPolicy::standard(),
                )?;
                Ok(c)
            }),
            &degraded,
        )
        .or_else(|| {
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

        let probe_host = Arc::new(QmlProbeHost {
            terminal: Arc::clone(&services.terminal),
        });
        let hooks = TestHooks::maybe_start(cfg.test_hooks, &paths.data_dir, probe_host)?;
        *services
            .test_hooks
            .lock()
            .map_err(|_| IslandError::internal("test hooks slot is poisoned"))? =
            hooks.map(Arc::new);

        let failed = degraded.failed();
        if !failed.is_empty() {
            tracing::warn!(?failed, "Island started without some optional subsystems");
        }

        Ok(Arc::new(Self {
            paths,
            services,
            visual,
            workspace,
            actor,
            clipboard,
            notifications,
            system,
            events,
            clipboard_setter,
            geometry: Mutex::new(None),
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

    pub fn publish_visual(&self) {
        publish_visual_snapshot(&self.services, &self.visual, &self.events);
    }

    pub fn report_geometry(&self, report: GeometryReport) -> Result<GeometryAck, IslandError> {
        let current = self.actor.handle.state();
        if report.state_rev != current.rev || report.mode != current.mode {
            return Ok(GeometryAck {
                applied: false,
                rows: 0,
            });
        }
        let rows = report.rects.len().min(u16::MAX as usize) as u16;
        let mut slot = self
            .geometry
            .lock()
            .map_err(|_| IslandError::internal("geometry slot poisoned"))?;
        *slot = Some(report);
        Ok(GeometryAck {
            applied: true,
            rows,
        })
    }

    pub fn set_clipboard_text(&self, text: &str) -> Result<(), IslandError> {
        (self.clipboard_setter)(text)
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
        services.shutdown();
        if let Ok(mut guard) = self.instance_guard.lock() {
            guard.take();
        }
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
