//! Plasma anchor dispatch and `status.json` lifecycle for the Qt/QML host.

use crate::{
    core::{
        contract::{
            island::{IslandMode, RoundedRect},
            palette::EffectiveNotchColors,
            settings::Settings,
        },
        integrations::plasma::{
            anchor::{self, Anchor, Rect},
            game_effects::GameEffects,
            notch_live::{timer_live, NotchLive},
            panel_socket::{
                anchor_bus::{AnchorDispatch, AnchorRegistration},
                PanelCommand, PanelSocket,
            },
        },
        services::palette::{scheme_palette, NotchScheme, PaletteService},
        singleton::InstanceGuard,
        state::machine::Intent,
        window::{placement::over_panel, shape::band_rows},
    },
    host::AppHost,
    window_region::QtRegionBackend,
};
use serde::Deserialize;
use serde_json::{json, Value};
use std::{
    sync::{
        atomic::{AtomicBool, Ordering},
        mpsc, Arc, Mutex,
    },
    thread::{self, JoinHandle},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

pub const OVERLAY_WIDTH: u32 = 1960;
pub const OVERLAY_HEIGHT: u32 = 800;

const HEARTBEAT: Duration = Duration::from_secs(2);
const STATUS_REFRESH: Duration = Duration::from_millis(3500);
const MIN_WRITE_INTERVAL: Duration = Duration::from_millis(100);

#[derive(Debug, Clone)]
pub enum StatusMsg {
    Stop,
    Refresh,
    Moved,
}

pub struct NativeHost {
    anchor: Mutex<Option<AnchorRegistration>>,
    panel: Mutex<Option<PanelSocket>>,
    stop: mpsc::SyncSender<StatusMsg>,
    stop_flag: Arc<AtomicBool>,
    worker: Mutex<Option<JoinHandle<()>>>,
}

fn legacy_mode_name(mode: IslandMode) -> &'static str {
    match mode {
        IslandMode::Still => "idle",
        IslandMode::Hover => "preview",
        IslandMode::Large => "pinned",
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct TestRectJson {
    x: f64,
    y: f64,
    width: f64,
    height: f64,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct TestAnchorJson {
    output: String,
    panel: u32,
    widget: u32,
    #[serde(default = "default_true")]
    native: bool,
    center: f64,
    top: f64,
    #[serde(default = "default_panel_h")]
    panel_height: f64,
    #[serde(default)]
    left: f64,
    screen_width: f64,
    screen_height: f64,
    screen: TestRectJson,
    pill: TestRectJson,
    #[serde(default = "default_radius")]
    pill_radius: f64,
}

fn default_true() -> bool {
    true
}
fn default_panel_h() -> f64 {
    44.0
}
fn default_radius() -> f64 {
    18.0
}

pub fn discover_initial_anchor(test_instance: bool) -> Option<Anchor> {
    if test_instance {
        if let Ok(raw) = std::env::var("MONOLITH_TEST_ANCHOR_JSON") {
            let trimmed = raw.trim();
            if !trimmed.is_empty() {
                match serde_json::from_str::<TestAnchorJson>(trimmed) {
                    Ok(a) => {
                        return Some(Anchor {
                            output: a.output,
                            panel: a.panel,
                            widget: a.widget,
                            native: a.native,
                            center: a.center,
                            top: a.top,
                            panel_height: a.panel_height,
                            left: a.left,
                            screen_width: a.screen_width,
                            screen_height: a.screen_height,
                            screen: Rect {
                                x: a.screen.x,
                                y: a.screen.y,
                                width: a.screen.width,
                                height: a.screen.height,
                            },
                            pill: Rect {
                                x: a.pill.x,
                                y: a.pill.y,
                                width: a.pill.width,
                                height: a.pill.height,
                            },
                            pill_radius: a.pill_radius,
                        });
                    }
                    Err(error) => {
                        tracing::warn!(%error, "Invalid MONOLITH_TEST_ANCHOR_JSON");
                    }
                }
            }
        }
        return None;
    }
    let desktop = std::env::var("XDG_CURRENT_DESKTOP").ok();
    if !anchor::plasma_session(desktop.as_deref()) {
        return None;
    }
    match crate::core::runtime::block_on(anchor::discover_at_startup(anchor::STARTUP_WAIT)) {
        Ok(a) => Some(a),
        Err(error) => {
            tracing::info!(%error, "Starting in standalone top-center mode without Plasma notch anchor");
            None
        }
    }
}

pub fn pill_in_window(anchor: &Anchor, wx: i32, wy: i32) -> RoundedRect {
    RoundedRect {
        x: anchor.pill.x - f64::from(wx),
        y: anchor.pill.y - f64::from(wy),
        width: anchor.pill.width,
        height: anchor.pill.height,
        radius: anchor.pill_radius,
    }
}

pub fn placement_for_anchor(anchor: &Anchor) -> Result<(i32, i32, u32, u32, RoundedRect), String> {
    let target = over_panel(anchor, OVERLAY_WIDTH, OVERLAY_HEIGHT).map_err(|e| e.to_string())?;
    let pill = pill_in_window(anchor, target.x, target.y);
    Ok((target.x, target.y, target.width, target.height, pill))
}

fn live_state(host: &AppHost, settings: &Settings) -> NotchLive {
    let shows_waiting =
        settings.notch_waiting_pulse || (settings.companion_enabled && settings.companion_reactive);
    let mut live = NotchLive {
        working: host.services.terminal.working(),
        waiting: shows_waiting && host.services.terminal.waiting(),
        ..Default::default()
    };
    if let Some(system) = host.system.as_ref() {
        if let Some((t, age)) = system.apps.timer().ok().and_then(|t| t.latest()) {
            let now = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_millis() as i64)
                .unwrap_or(0);
            live.timer = timer_live(
                &t.countdown_status,
                t.remaining_ms,
                &t.pomodoro_status,
                t.phase_remaining_ms,
                age,
                now,
            );
        }
        live.mic_muted = system
            .apps
            .toggles()
            .is_ok_and(|t| t.current().mic_muted == Some(true));
    }
    live
}

fn panel_colors(
    settings: &crate::core::contract::settings::Settings,
    skin: &PaletteService,
    scheme: &NotchScheme,
    selected: Option<crate::core::contract::frontend::Appearance>,
) -> Value {
    let cached = skin.cached();
    let Some(p) = scheme_palette(scheme, selected, cached.as_ref()) else {
        return json!({
            "appearanceReady": false,
            "background": null,
            "accent": null,
            "text": null,
            "dim": null,
            "notchBorder": {
                "enabled": settings.notch_border_enabled,
                "color": null,
                "opacity": settings.notch_border_opacity,
                "width": settings.notch_border_width,
            }
        });
    };
    let effective = EffectiveNotchColors::from_palette(settings, p);
    json!({
        "appearanceReady": true,
        "background": effective.background,
        "accent": effective.accent,
        "text": p.text,
        "dim": p.dim,
        "notchBorder": {
            "enabled": settings.notch_border_enabled,
            "color": effective.border_color,
            "opacity": settings.notch_border_opacity,
            "width": settings.notch_border_width,
        }
    })
}

fn snapshot(
    host: &AppHost,
    anchor: &Option<Anchor>,
    bounds: &Value,
    previous: Option<&NotchLive>,
) -> Result<(Value, NotchLive), String> {
    let rectangles: Vec<Value> = {
        let controller = host
            .region
            .lock()
            .map_err(|_| "Region lock poisoned".to_owned())?;
        band_rows(&controller.applied_input_bands())
            .into_iter()
            .map(|r| json!({"x": r.x, "y": r.y, "width": r.width, "height": r.height}))
            .collect()
    };
    let state = host.actor.handle.state();
    let settings = host.services.settings.get().map_err(|e| e.to_string())?;
    let live = live_state(host, &settings).stabilised(previous);
    let selected = host.visual.appearance();
    let scheme = host
        .services
        .scheme_palette
        .lock()
        .ok()
        .map(|s| s.clone())
        .unwrap_or_default();
    let colors = panel_colors(&settings, &host.services.palette, &scheme, selected);
    let game_effects = GameEffects::plan(state.game_mode, &settings);
    let now_s = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0);

    let status = json!({
        "online": true,
        "pid": std::process::id(),
        "updated": now_s,
        "mode": legacy_mode_name(state.mode),
        "view": serde_json::to_value(state.view).map_err(|e| e.to_string())?,
        "stateRev": state.rev,
        "anchor": anchor,
        "bounds": bounds,
        "windowId": Value::Null,
        "rectangles": rectangles,
        "pty": host.services.terminal.pid().unwrap_or(0),
        "showDate": settings.show_date,
        "hourFormat": settings.hour_format,
        "stealth": settings.stealth,
        "accent": colors["accent"],
        "notchWidth": settings.notch_width,
        "appearanceReady": colors["appearanceReady"],
        "gameMode": state.game_mode,
        "fullscreen": state.fullscreen,
        "dataMigrationError": host.paths.migration_error,
        "companionFrozen": game_effects.freeze_companion,
        "companion": settings.companion_enabled,
        "companionCharacter": settings.companion_character,
        "companionReactive": settings.companion_reactive,
        "companionMonitor": settings.companion_monitor,
        "copyProgress": settings.notch_copy_progress,
        "shelf": settings.shelf_enabled,
        "waitingPulse": settings.notch_waiting_pulse,
        "hoverPeek": settings.notch_hover_peek,
        "hoverDelay": settings.hover_delay,
        "notchBorder": colors["notchBorder"],
        "background": colors["background"],
        "text": colors["text"],
        "dim": colors["dim"],
        "live": live.to_json(),
    });
    Ok((status, live))
}

impl NativeHost {
    pub fn start(
        host: Arc<AppHost>,
        mut guard: InstanceGuard,
        initial_anchor: Option<Anchor>,
    ) -> Result<Self, String> {
        let initial_bounds = host
            .region
            .lock()
            .ok()
            .map(|r| r.backend().bounds_json())
            .unwrap_or(Value::Null);

        let (initial_snap, initial_live) = snapshot(&host, &initial_anchor, &initial_bounds, None)?;
        guard
            .update_status(&initial_snap)
            .map_err(|e| format!("Initial status.json write failed: {e:#}"))?;

        let (tx, rx) = mpsc::sync_channel::<StatusMsg>(16);
        let stop_flag = Arc::new(AtomicBool::new(false));
        let stop_flag_worker = Arc::clone(&stop_flag);
        let dispatch_host = Arc::clone(&host);
        let dispatch_tx = tx.clone();
        let cached = Arc::new(Mutex::new(initial_snap));
        let dispatch_cache = Arc::clone(&cached);

        let dispatch: Arc<AnchorDispatch> = Arc::new(move |cmd| {
            let mut mutated = false;
            match cmd {
                PanelCommand::Status => {}
                PanelCommand::Enter => {
                    mutated = true;
                    let actor = dispatch_host.actor.handle.clone();
                    crate::core::runtime::spawn(async move {
                        let _ = actor.dispatch(Intent::PanelEnter).await;
                    });
                }
                PanelCommand::Leave => {
                    mutated = true;
                    let actor = dispatch_host.actor.handle.clone();
                    crate::core::runtime::spawn(async move {
                        let _ = actor.dispatch(Intent::PanelLeave).await;
                    });
                }
                // This host has one attached notch. Dispatch every press here rather than coalescing it with status writes.
                PanelCommand::Pin | PanelCommand::PinAt(_) => {
                    dispatch_host.actor.handle.try_dispatch(Intent::PanelPin)?;
                    mutated = true;
                }
                PanelCommand::Moved => {
                    let _ = dispatch_tx.try_send(StatusMsg::Moved);
                }
                PanelCommand::ReloadUi => {
                    dispatch_host.publish_visual();
                    return Ok(json!({"ok": true}));
                }
            }
            let mut response = dispatch_cache
                .lock()
                .ok()
                .map(|v| v.clone())
                .unwrap_or_else(|| json!({}));
            response["mode"] = json!(legacy_mode_name(dispatch_host.actor.handle.state().mode));
            if mutated {
                response["ok"] = json!(true);
            }
            Ok(response)
        });
        let socket_dispatch = Arc::clone(&dispatch);
        let panel = PanelSocket::start(&mut guard, move |cmd| socket_dispatch(cmd))
            .map_err(|e| format!("Failed to start panel.sock: {e:#}"))?;

        host.set_native_nudge(tx.clone());

        let guard = Arc::new(Mutex::new(guard));
        let guard_worker = Arc::clone(&guard);
        let host_worker = Arc::clone(&host);
        let cached_worker = Arc::clone(&cached);
        let is_test = host.test_instance;

        let worker = thread::Builder::new()
            .name("monolith-native-status".into())
            .spawn(move || {
                let mut anchor = initial_anchor;
                let mut last_write = Instant::now();
                let mut last_live = initial_live;
                let mut last_body = Value::Null;
                let mut last_status_write: Option<Instant> = None;
                let mut next_discovery = Instant::now() + HEARTBEAT;
                let plasma = !is_test
                    && anchor::plasma_session(std::env::var("XDG_CURRENT_DESKTOP").ok().as_deref());

                'worker: loop {
                    if stop_flag_worker.load(Ordering::Acquire) {
                        break 'worker;
                    }
                    let msg = rx.recv_timeout(HEARTBEAT);
                    if stop_flag_worker.load(Ordering::Acquire) {
                        break 'worker;
                    }
                    let mut moved = matches!(msg, Ok(StatusMsg::Moved));
                    if matches!(
                        msg,
                        Ok(StatusMsg::Stop) | Err(mpsc::RecvTimeoutError::Disconnected)
                    ) {
                        break 'worker;
                    }
                    while let Ok(next_msg) = rx.try_recv() {
                        match next_msg {
                            StatusMsg::Stop => break 'worker,
                            StatusMsg::Moved => moved = true,
                            StatusMsg::Refresh => {}
                        }
                    }
                    if stop_flag_worker.load(Ordering::Acquire) {
                        break 'worker;
                    }

                    std::thread::sleep(MIN_WRITE_INTERVAL.saturating_sub(last_write.elapsed()));

                    let retry_startup = anchor.is_none() && Instant::now() >= next_discovery;
                    if plasma && (moved || retry_startup) {
                        let discovered = crate::core::runtime::block_on(anchor::discover());
                        next_discovery = Instant::now() + HEARTBEAT;
                        if let Ok(fresh) = discovered {
                            if anchor.as_ref() != Some(&fresh) {
                                if let Ok((x, y, w, h, pill)) = placement_for_anchor(&fresh) {
                                    if let Ok(mut region) = host_worker.region.lock() {
                                        region
                                            .backend_mut()
                                            .set_window_bounds(x, y, w as i32, h as i32);
                                        let _ = region.relocated(Some(pill));
                                    }
                                    crate::bridge::apply_relocation_via_qt(
                                        x,
                                        y,
                                        w as i32,
                                        h as i32,
                                        Some(pill),
                                        &fresh.output,
                                    );
                                    anchor = Some(fresh);
                                }
                            }
                        }
                    }

                    let bounds = host_worker
                        .region
                        .lock()
                        .ok()
                        .map(|r| r.backend().bounds_json())
                        .unwrap_or(Value::Null);
                    if let Ok((next, live)) =
                        snapshot(&host_worker, &anchor, &bounds, Some(&last_live))
                    {
                        last_live = live;
                        let mut body = next.clone();
                        if let Some(fields) = body.as_object_mut() {
                            fields.remove("updated");
                        }
                        if body != last_body
                            || last_status_write.is_none_or(|t| t.elapsed() >= STATUS_REFRESH)
                        {
                            if let Ok(mut g) = guard_worker.lock() {
                                if let Err(error) = g.update_status(&next) {
                                    tracing::warn!(%error, "status.json update failed");
                                } else {
                                    last_body = body;
                                    last_status_write = Some(Instant::now());
                                }
                            }
                        }
                        if let Ok(mut slot) = cached_worker.lock() {
                            *slot = next;
                        }
                    }
                    last_write = Instant::now();
                }

                let _ = guard_worker;
            })
            .map_err(|e| format!("Failed to spawn native status thread: {e}"))?;

        let anchor = if host.services.overlay && !is_test {
            match AnchorRegistration::attach(dispatch) {
                Ok(registration) => Some(registration),
                Err(error) => {
                    tracing::warn!(%error, "Failed to attach anchor D-Bus dispatch");
                    None
                }
            }
        } else {
            None
        };
        Ok(Self {
            anchor: Mutex::new(anchor),
            panel: Mutex::new(Some(panel)),
            stop: tx,
            stop_flag,
            worker: Mutex::new(Some(worker)),
        })
    }

    pub fn shutdown(&self) {
        if let Ok(mut anchor) = self.anchor.lock() {
            anchor.take();
        }
        self.stop_flag.store(true, Ordering::Release);
        let _ = self.stop.try_send(StatusMsg::Stop);
        if let Ok(mut panel) = self.panel.lock() {
            panel.take();
        }
        if let Ok(mut worker) = self.worker.lock() {
            if let Some(handle) = worker.take() {
                let _ = handle.join();
            }
        }
    }
}

pub fn initial_region_backend_bounds(
    backend: &mut QtRegionBackend,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
) {
    backend.set_window_bounds(x, y, w, h);
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;
    use crate::{
        core::{cli::Cli, singleton::InstanceGuard},
        events::EventBus,
        paths::LaunchOptions,
    };
    use std::fs;

    #[test]
    fn status_uses_one_settings_snapshot_for_live_and_panel_fields() {
        let source = include_str!("native_host.rs")
            .split("#[cfg(test)]")
            .next()
            .unwrap();
        let compact: String = source.split_whitespace().collect();
        assert_eq!(compact.matches(".settings.get()").count(), 1);
    }

    #[test]
    fn shutdown_returns_promptly_even_when_status_channel_is_full() {
        let dir = std::env::temp_dir().join(format!(
            "monolith-nh-stop-{}-{}",
            std::process::id(),
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_nanos())
                .unwrap_or(0)
        ));
        let data = dir.join("data");
        let config = dir.join("config");
        let runtime = dir.join("run");
        let repo = dir.join("repo");
        fs::create_dir_all(&repo).unwrap();

        let opts = LaunchOptions {
            cli: Cli::parse_with_env(
                ["--test-instance", "--data-dir", data.to_str().unwrap()],
                Some("1"),
            )
            .unwrap(),
            test_mode: None,
            data_dir_override: Some(data),
            config_dir_override: Some(config),
            runtime_dir_override: Some(runtime),
            repo_root_override: Some(repo),
            home: dir.join("home"),
            test_env: Some("1".into()),
        };
        let (paths, mut cfg) = opts.resolve().unwrap();
        cfg.test_instance = true;

        let guard =
            InstanceGuard::acquire_with_status(&paths.runtime_dir, &paths.data_dir).unwrap();
        let host = AppHost::start(
            paths,
            &cfg,
            Some(guard),
            EventBus::new(),
            Arc::new(|_| Ok(())),
            Arc::new(|| {}),
        )
        .unwrap();
        let guard_taken = host.take_instance_guard().unwrap();
        let nh = Arc::new(NativeHost::start(Arc::clone(&host), guard_taken, None).unwrap());

        // Wake the worker into its MIN_WRITE_INTERVAL sleep, then saturate the 16-slot channel.
        let _ = nh.stop.try_send(StatusMsg::Refresh);
        thread::sleep(Duration::from_millis(10));
        while nh.stop.try_send(StatusMsg::Refresh).is_ok() {}
        assert!(matches!(
            nh.stop.try_send(StatusMsg::Refresh),
            Err(mpsc::TrySendError::Full(_))
        ));

        let (done_tx, done_rx) = mpsc::channel();
        let nh_stop = Arc::clone(&nh);
        thread::spawn(move || {
            nh_stop.shutdown();
            let _ = done_tx.send(());
        });

        let finished = done_rx.recv_timeout(Duration::from_secs(1));
        host.shutdown();
        let _ = fs::remove_dir_all(&dir);
        assert!(
            finished.is_ok(),
            "NativeHost::shutdown deadlocked when status channel was full"
        );
    }
}
