//! Plasma panel socket & `status.json` lifecycle for the Qt/QML port
//! (mirrored from `island-tauri/src-tauri/src/integrations/plasma/runtime.rs`).

use crate::{
    core::{
        contract::{
            island::{IslandMode, RoundedRect},
            palette::EffectiveNotchColors,
        },
        integrations::plasma::{
            anchor::{self, Anchor, Rect},
            game_effects::GameEffects,
            notch_live::{timer_live, NotchLive},
            panel_socket::{PanelCommand, PanelSocket},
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
    sync::{mpsc, Arc, Mutex},
    thread::{self, JoinHandle},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

pub const OVERLAY_WIDTH: u32 = 1960;
pub const OVERLAY_HEIGHT: u32 = 1360;

const HEARTBEAT: Duration = Duration::from_secs(2);
const STATUS_REFRESH: Duration = Duration::from_millis(3500);
const MIN_WRITE_INTERVAL: Duration = Duration::from_millis(100);

#[derive(Debug, Clone)]
pub enum StatusMsg {
    Stop,
    Refresh,
    PinAt(u32),
    Moved,
}

pub struct NativeHost {
    panel: Mutex<Option<PanelSocket>>,
    stop: mpsc::SyncSender<StatusMsg>,
    worker: Mutex<Option<JoinHandle<()>>>,
}

fn qdbus_program() -> std::path::PathBuf {
    if let Some(over) = std::env::var_os("MONOLITH_TEST_QDBUS") {
        return std::path::PathBuf::from(over);
    }
    const CANDIDATES: [&str; 4] = [
        "/usr/bin/qdbus6",
        "/usr/lib/qt6/bin/qdbus",
        "/usr/bin/qdbus-qt6",
        "/usr/lib64/qt6/bin/qdbus",
    ];
    CANDIDATES
        .iter()
        .map(std::path::PathBuf::from)
        .find(|p| p.exists())
        .unwrap_or_else(|| std::path::PathBuf::from(CANDIDATES[0]))
}

pub fn panel_style_payload(raw: &Value) -> Value {
    let keys = [
        "appearanceReady",
        "background",
        "accent",
        "text",
        "dim",
        "showDate",
        "stealth",
        "notchBorder",
        "notchWidth",
        "companion",
        "companionCharacter",
        "companionReactive",
        "companionFrozen",
        "companionMonitor",
        "waitingPulse",
        "copyProgress",
        "shelf",
        "hoverPeek",
        "hoverDelay",
        "live",
    ];
    Value::Object(
        keys.into_iter()
            .filter_map(|key| raw.get(key).map(|v| (key.to_owned(), v.clone())))
            .collect(),
    )
}

pub fn panel_style_script(targets: &[(u32, u32)], style: &Value) -> String {
    let encoded = json!(style.to_string());
    let targets = json!(targets.iter().map(|(p, w)| [*p, *w]).collect::<Vec<_>>());
    format!(
        "var t={targets};var n=0;panels().forEach(function(p){{p.widgets().forEach(function(w){{if(!t.some(function(x){{return x[0]===p.id&&x[1]===w.id}}))return;if(['local.hermes.island.notch3','local.hermes.island.notch2','local.hermes.island.notch'].indexOf(w.type)<0)return;w.currentConfigGroup=['General'];w.writeConfig('notchAppearance',{encoded});w.reloadConfig();n++;}})}});print('notch-style-applied '+n);"
    )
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

fn live_state(host: &AppHost) -> NotchLive {
    let shows_waiting = host
        .services
        .settings
        .get()
        .is_ok_and(|s| s.notch_waiting_pulse || (s.companion_enabled && s.companion_reactive));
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
    live: &NotchLive,
) -> Result<Value, String> {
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

    Ok(json!({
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
        "stealth": settings.stealth,
        "accent": colors["accent"],
        "notchWidth": settings.notch_width,
        "appearanceReady": colors["appearanceReady"],
        "gameMode": state.game_mode,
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
    }))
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

        let initial_live = live_state(&host);
        let initial_snap = snapshot(&host, &initial_anchor, &initial_bounds, &initial_live)?;
        guard
            .update_status(&initial_snap)
            .map_err(|e| format!("Initial status.json write failed: {e:#}"))?;

        let (tx, rx) = mpsc::sync_channel::<StatusMsg>(16);
        let host_for_sock = Arc::clone(&host);
        let tx_for_sock = tx.clone();
        let cached = Arc::new(Mutex::new(initial_snap));
        let cached_for_sock = Arc::clone(&cached);

        let panel = PanelSocket::start(&mut guard, move |cmd| {
            let mut mutated = false;
            match cmd {
                PanelCommand::Status => {}
                PanelCommand::Enter => {
                    mutated = true;
                    let actor = host_for_sock.actor.handle.clone();
                    crate::core::runtime::spawn(async move {
                        let _ = actor.dispatch(Intent::PanelEnter).await;
                    });
                }
                PanelCommand::Leave => {
                    mutated = true;
                    let actor = host_for_sock.actor.handle.clone();
                    crate::core::runtime::spawn(async move {
                        let _ = actor.dispatch(Intent::PanelLeave).await;
                    });
                }
                PanelCommand::Pin => {
                    mutated = true;
                    let actor = host_for_sock.actor.handle.clone();
                    crate::core::runtime::spawn(async move {
                        let _ = actor.dispatch(Intent::PanelPin).await;
                    });
                }
                PanelCommand::PinAt(widget) => {
                    mutated = true;
                    let _ = tx_for_sock.try_send(StatusMsg::PinAt(widget));
                }
                PanelCommand::Moved => {
                    let _ = tx_for_sock.try_send(StatusMsg::Moved);
                }
                PanelCommand::ReloadUi => {
                    host_for_sock.publish_visual();
                    return Ok(json!({"ok": true}));
                }
            }
            let mut response = cached_for_sock
                .lock()
                .ok()
                .map(|v| v.clone())
                .unwrap_or_else(|| json!({}));
            response["mode"] = json!(legacy_mode_name(host_for_sock.actor.handle.state().mode));
            if mutated {
                response["ok"] = json!(true);
            }
            Ok(response)
        })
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
                let mut extra_anchors: Vec<Anchor> = Vec::new();
                let mut anchors_loaded = false;
                let mut last_write = Instant::now();
                let mut last_live = initial_live;
                let mut last_body = Value::Null;
                let mut last_panel_style = Value::Null;
                let mut last_status_write: Option<Instant> = None;

                'worker: loop {
                    let msg = rx.recv_timeout(HEARTBEAT);
                    let mut moved = matches!(msg, Ok(StatusMsg::Moved));
                    let mut pin_widget = match msg {
                        Ok(StatusMsg::Stop) | Err(mpsc::RecvTimeoutError::Disconnected) => break,
                        Ok(StatusMsg::PinAt(w)) => Some(w),
                        Ok(StatusMsg::Refresh | StatusMsg::Moved)
                        | Err(mpsc::RecvTimeoutError::Timeout) => None,
                    };
                    while let Ok(next_msg) = rx.try_recv() {
                        match next_msg {
                            StatusMsg::Stop => break 'worker,
                            StatusMsg::PinAt(w) => pin_widget = Some(w),
                            StatusMsg::Moved => moved = true,
                            StatusMsg::Refresh => {}
                        }
                    }

                    std::thread::sleep(MIN_WRITE_INTERVAL.saturating_sub(last_write.elapsed()));

                    if pin_widget.is_some() {
                        if let Err(error) = crate::core::runtime::block_on(
                            host_worker.actor.handle.dispatch(Intent::PanelPin),
                        ) {
                            tracing::warn!(%error, "panel.sock PinAt dispatch failed");
                        }
                    }

                    let desktop = std::env::var("XDG_CURRENT_DESKTOP").ok();
                    let plasma_active = anchor::plasma_session(desktop.as_deref());
                    let allow_panel_push =
                        (!is_test && plasma_active) || std::env::var_os("MONOLITH_TEST_QDBUS").is_some();
                    if moved && !is_test && plasma_active {
                        if let Ok(fresh) = crate::core::runtime::block_on(
                            anchor::discover_at_startup(anchor::STARTUP_WAIT),
                        ) {
                            if anchor.as_ref() != Some(&fresh) {
                                if let Ok((x, y, w, h, pill)) = placement_for_anchor(&fresh) {
                                    crate::bridge::apply_relocation_via_qt(
                                        x,
                                        y,
                                        w as i32,
                                        h as i32,
                                        fresh.native,
                                        Some(pill),
                                        &fresh.output,
                                    );
                                    if let Ok(mut region) = host_worker.region.lock() {
                                        region
                                            .backend_mut()
                                            .set_window_bounds(x, y, w as i32, h as i32);
                                        let _ = region.relocated(Some(pill));
                                    }
                                    anchor = Some(fresh);
                                }
                            }
                        }
                        if let Ok((all, _)) = anchor::discover_all() {
                            extra_anchors = all;
                            anchors_loaded = true;
                        }
                    } else if !anchors_loaded && !is_test && plasma_active {
                        anchors_loaded = true;
                        if let Ok((all, _)) = anchor::discover_all() {
                            extra_anchors = all;
                        }
                    }

                    let bounds = host_worker
                        .region
                        .lock()
                        .ok()
                        .map(|r| r.backend().bounds_json())
                        .unwrap_or(Value::Null);
                    let live = live_state(&host_worker).stabilised(Some(&last_live));
                    if let Ok(next) = snapshot(&host_worker, &anchor, &bounds, &live) {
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
                        let style = panel_style_payload(&next);
                        if allow_panel_push
                            && style["appearanceReady"] == true
                            && style != last_panel_style
                        {
                            let mut targets: Vec<(u32, u32)> = anchor
                                .iter()
                                .chain(extra_anchors.iter())
                                .filter(|a| a.native)
                                .map(|a| (a.panel, a.widget))
                                .collect();
                            targets.sort_unstable();
                            targets.dedup();
                            if !targets.is_empty() {
                                let mut command = std::process::Command::new(qdbus_program());
                                command.args([
                                    "org.kde.plasmashell",
                                    "/PlasmaShell",
                                    "org.kde.PlasmaShell.evaluateScript",
                                    &panel_style_script(&targets, &style),
                                ]);
                                match crate::core::services::process::run_bounded(
                                    command,
                                    Duration::from_secs(1),
                                    4096,
                                    false,
                                ) {
                                    Ok(_) => {
                                        last_panel_style = style;
                                    }
                                    Err(error) => {
                                        tracing::debug!(%error, "Native notch appearance push unavailable")
                                    }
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

        Ok(Self {
            panel: Mutex::new(Some(panel)),
            stop: tx,
            worker: Mutex::new(Some(worker)),
        })
    }

    pub fn shutdown(&self) {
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
