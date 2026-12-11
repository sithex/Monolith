// Module root for the Qt bridge: shared statics, the public free functions the rest of the
// app calls, and the single inline cxx-qt bridge module (which must stay in this file).
mod backend;
mod navigation;
mod shell_object;
mod theme;

pub use backend::BackendRust;
pub use shell_object::ShellRust;
pub use theme::ThemeRust;

use crate::core::contract::island::{
    GeometryReport, IslandMode, IslandState, RoundedRect, UiIntent,
};
use crate::core::error::IslandError;
use crate::core::state::machine::Intent;
use crate::host::{AppHost, QmlCommandHost};
use crate::shell::ShellAnimator;
use crate::tray::{current_autostart_enabled, handle_tray_click, tooltip_text};
use navigation::{
    click_kind, default_nav_hint, page_transition_marker, set_nav_hint, take_nav_hint,
};
use shell_object::sync_shell_properties;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc, Mutex, OnceLock,
};
use std::time::{Duration, Instant};

static INSTALLED_HOST: OnceLock<Arc<AppHost>> = OnceLock::new();
static INSTALLED_TEST_MODE: OnceLock<String> = OnceLock::new();
static INITIAL_SHELL_CONFIG: Mutex<Option<InitialShellConfig>> = Mutex::new(None);
static SHELL_ANIMATOR: Mutex<Option<ShellAnimator>> = Mutex::new(None);
static LAST_STEP_TIME: Mutex<Option<Instant>> = Mutex::new(None);
static QT_RUNNING: AtomicBool = AtomicBool::new(false);

static QT_THREAD: Mutex<Option<cxx_qt::CxxQtThread<qobject::Backend>>> = Mutex::new(None);
static THEME_THREAD: Mutex<Option<cxx_qt::CxxQtThread<qobject::Theme>>> = Mutex::new(None);
static SHELL_THREAD: Mutex<Option<cxx_qt::CxxQtThread<qobject::Shell>>> = Mutex::new(None);

#[derive(Clone)]
pub struct InitialShellConfig {
    pub native_pill: Option<RoundedRect>,
    pub native_output: String,
    pub win_w: f64,
    pub win_h: f64,
    pub scale: f64,
}

pub fn install_host(host: Arc<AppHost>, test_mode: Option<String>) {
    let _ = INSTALLED_HOST.set(host);
    if let Some(mode) = test_mode {
        let _ = INSTALLED_TEST_MODE.set(mode);
    }
}

pub fn install_initial_shell(cfg: InitialShellConfig) {
    if let Ok(mut slot) = INITIAL_SHELL_CONFIG.lock() {
        *slot = Some(cfg);
    }
}

pub fn shutdown_qt_refs() {
    QT_RUNNING.store(false, Ordering::Release);
    if let Ok(mut slot) = QT_THREAD.lock() {
        slot.take();
    }
    if let Ok(mut slot) = THEME_THREAD.lock() {
        slot.take();
    }
    if let Ok(mut slot) = SHELL_THREAD.lock() {
        slot.take();
    }
}

pub fn qt_running() -> bool {
    QT_RUNNING.load(Ordering::Acquire)
}

/// Open the command palette from a worker thread (global KWin shortcut). No-op before the Shell is up.
pub fn queue_open_palette() {
    if !qt_running() {
        return;
    }
    if let Ok(guard) = SHELL_THREAD.lock() {
        if let Some(st) = guard.as_ref() {
            let _ = st.queue(move |mut obj| {
                obj.as_mut().report_palette_open(true);
            });
        }
    }
}

pub fn set_clipboard_via_qt(text: &str) -> Result<(), IslandError> {
    let qt = QT_THREAD
        .lock()
        .map_err(|_| IslandError::internal("qt thread slot poisoned"))?
        .clone()
        .ok_or_else(|| IslandError::unavailable("Qt GUI thread not initialized"))?;
    let owned = text.to_owned();
    let (tx, rx) = std::sync::mpsc::channel();
    qt.queue(move |_| {
        let ok = qobject::set_clipboard_text(&owned);
        let _ = tx.send(if ok {
            Ok(())
        } else {
            Err(IslandError::unavailable("clipboard unavailable"))
        });
    })
    .map_err(|_| IslandError::unavailable("Qt GUI thread stopped"))?;
    rx.recv_timeout(Duration::from_secs(2))
        .map_err(|_| IslandError::timeout("clipboard write timed out"))?
}

struct RegionUpdate {
    input_flat: Vec<i32>,
    blur_flat: Vec<i32>,
}

// Some means one Qt delivery is queued. Producers replace its payload rather
// than queueing frames the GUI has fallen behind on.
static PENDING_QT_REGION: Mutex<Option<RegionUpdate>> = Mutex::new(None);

pub fn apply_region_via_qt(
    input_logical: &[[i32; 4]],
    blur_logical: &[[i32; 4]],
) -> Result<(), IslandError> {
    if !qt_running() {
        return Ok(());
    }
    if qobject::is_gui_thread() {
        // Apply synchronously before Qt commits the Wayland frame so KWin blur
        // arrives with (never after) the first visible translucent frame.
        if let Ok(mut pending) = PENDING_QT_REGION.lock() {
            pending.take();
        }
        let input_flat: Vec<i32> = input_logical.iter().flatten().copied().collect();
        let blur_flat: Vec<i32> = blur_logical.iter().flatten().copied().collect();
        qobject::apply_mask_and_blur(&input_flat, &blur_flat);
        return Ok(());
    }
    let qt = QT_THREAD
        .lock()
        .map_err(|_| IslandError::internal("qt thread slot poisoned"))?
        .clone()
        .ok_or_else(|| IslandError::unavailable("Qt GUI thread not initialized"))?;
    let mut pending = PENDING_QT_REGION
        .lock()
        .map_err(|_| IslandError::internal("Qt region mailbox poisoned"))?;
    let already_queued = pending.is_some();
    let update = pending.get_or_insert_with(|| RegionUpdate {
        input_flat: Vec::new(),
        blur_flat: Vec::new(),
    });
    update.input_flat.clear();
    update.input_flat.extend(input_logical.iter().flatten());
    update.blur_flat.clear();
    update.blur_flat.extend(blur_logical.iter().flatten());
    if already_queued {
        return Ok(());
    }
    // The geometry worker holds the RegionController mutex here. Never wait
    // for Qt: NativeHost::start reads that mutex before QApplication::exec.
    if qt
        .queue(|_| {
            let newest = PENDING_QT_REGION.lock().ok().and_then(|mut p| p.take());
            if let Some(update) = newest {
                qobject::apply_mask_and_blur(&update.input_flat, &update.blur_flat);
            }
        })
        .is_err()
    {
        pending.take();
        return Err(IslandError::unavailable("Qt GUI thread stopped"));
    }
    Ok(())
}

pub fn set_focus_mode_via_qt(mode: i32) {
    if !qt_running() {
        return;
    }
    if let Ok(guard) = QT_THREAD.lock() {
        if let Some(qt) = guard.as_ref() {
            let _ = qt.queue(move |_| qobject::set_focus_mode(mode));
        }
    }
}

pub fn sync_tray_via_qt(state: &IslandState) {
    if !qt_running() {
        return;
    }
    let dnd = state.dnd;
    let game_mode = state.game_mode;
    let tip = tooltip_text(state);
    if let Ok(guard) = QT_THREAD.lock() {
        if let Some(qt) = guard.as_ref() {
            let _ = qt.queue(move |_| {
                let autostart = current_autostart_enabled();
                qobject::update_system_tray(dnd, game_mode, autostart, &tip);
            });
        }
    }
}

pub fn apply_relocation_via_qt(
    win_x: i32,
    win_y: i32,
    win_w: i32,
    win_h: i32,
    pill: Option<RoundedRect>,
    output: &str,
) {
    if !qt_running() {
        return;
    }
    let output_owned = output.to_owned();
    if let Ok(guard) = SHELL_THREAD.lock() {
        if let Some(st) = guard.as_ref() {
            let _ = st.queue(move |mut obj| {
                qobject::configure_window_placement(
                    win_x,
                    win_y,
                    win_w,
                    win_h,
                    false,
                    &output_owned,
                );
                qobject::apply_mask_and_blur(&[], &[]);
                let mut rep_to_send = None;
                if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
                    if let Some(anim) = slot.as_mut() {
                        anim.set_viewport(f64::from(win_w), f64::from(win_h), anim.scale);
                        anim.set_native_pill(pill, output_owned);
                        let frame = anim.step(0.0);
                        rep_to_send = frame.geometry_report.clone();
                        sync_shell_properties(obj.as_mut(), anim, &frame);
                    }
                }
                if let (Some(host), Some(report)) = (INSTALLED_HOST.get(), rep_to_send.as_ref()) {
                    apply_geometry_on_qt_thread(host, report);
                }
                qobject::show_root_window();
            });
        }
    }
}

pub fn request_qt_quit() {
    if let Ok(guard) = QT_THREAD.lock() {
        if let Some(qt) = guard.as_ref() {
            let _ = qt.queue(|_| qobject::exit_qapplication(0));
        }
    }
}

pub fn on_tray_action(id: &str) {
    if let Some(host) = INSTALLED_HOST.get() {
        handle_tray_click(host, id);
    }
}

pub fn on_window_pointer_left() {
    if let Some(host) = INSTALLED_HOST.get() {
        let suppress = SHELL_ANIMATOR.lock().ok().is_some_and(|slot| {
            slot.as_ref()
                .is_some_and(|a| a.native_pill.is_some() && a.state.mode == IslandMode::Still)
        });
        if suppress {
            return;
        }
        let actor = host.actor.handle.clone();
        crate::core::runtime::spawn(async move {
            let _ = actor.dispatch(Intent::PointerLeave).await;
        });
    }
}

/// Applies the geometry report synchronously on the Qt GUI thread so
/// window mask and KWin blur are committed in the same pass as the QML frame.
fn apply_geometry_on_qt_thread(host: &Arc<AppHost>, report: &GeometryReport) {
    use crate::core::commands::shared::{GeometryGuard, GeometryHost};
    let cmd_host = QmlCommandHost(Arc::clone(host));
    let ack = match cmd_host.lock_geometry() {
        Ok(mut controller) => {
            let current = controller.state();
            if controller.actor_geometry()
                && (report.state_rev != current.rev || report.mode != current.mode)
            {
                return;
            }
            controller.apply(report)
        }
        Err(error) => {
            tracing::warn!(%error, "apply_geometry_on_qt_thread lock failed");
            return;
        }
    };
    match ack {
        Ok(ack) if ack.applied => cmd_host.geometry_applied(),
        Ok(_) => {}
        Err(error) => tracing::warn!(%error, "island_report_geometry failed"),
    }
}

fn dispatch_actor_intent(intent: UiIntent) {
    let Some(host) = INSTALLED_HOST.get().cloned() else {
        return;
    };
    let mapped = Intent::from(intent);
    crate::core::runtime::spawn(async move {
        if let Err(error) = host.actor.handle.dispatch(mapped).await {
            tracing::warn!(%error, "Shell intent failed");
        }
    });
}

#[cxx_qt::bridge]
pub mod qobject {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        include!("cxx-qt-lib/qqmlapplicationengine.h");
        type QString = cxx_qt_lib::QString;
        type QQmlApplicationEngine = cxx_qt_lib::QQmlApplicationEngine;
    }

    #[namespace = "monolith"]
    unsafe extern "C++" {
        include!("qt_app.h");
        pub fn create_qapplication() -> bool;
        pub fn exec_qapplication() -> i32;
        pub fn exit_qapplication(code: i32);
        pub fn destroy_qapplication();
        pub fn register_font_bytes(data: &[u8]) -> bool;
        pub fn set_clipboard_text(text: &str) -> bool;
        pub fn is_gui_thread() -> bool;
        pub fn current_thread_id_str() -> String;
        pub fn attach_root_window(engine: Pin<&mut QQmlApplicationEngine>) -> bool;
        pub fn primary_screen_geometry(x: i32, y: i32) -> String;
        pub fn multiple_screens() -> bool;
        pub fn show_root_window();
        pub fn configure_window_placement(
            x: i32,
            y: i32,
            w: i32,
            h: i32,
            centered_top: bool,
            output: &str,
        );
        pub fn apply_mask_and_blur(input_flat: &[i32], blur_flat: &[i32]);
        pub fn set_focus_mode(mode: i32);
        pub fn note_shell_still(still: bool);
        pub fn create_system_tray(icon_png: &[u8], autostart_on: bool);
        pub fn update_system_tray(dnd: bool, game_mode: bool, autostart_on: bool, tooltip: &str);
        pub fn destroy_system_tray();
        pub fn read_window_debug_info(
            corner_x: i32,
            corner_y: i32,
            center_x: i32,
            center_y: i32,
        ) -> String;
        pub fn grab_window_png(path: &str) -> bool;
        pub fn get_frame_timestamps_ns() -> Vec<i64>;
        pub fn clear_frame_timestamps();
        pub fn get_press_positions() -> String;
        pub fn clear_press_positions();
        pub fn release_memory_caches();
    }

    #[namespace = "monolith"]
    extern "Rust" {
        fn on_tray_action(id: &str);
        fn on_window_pointer_left();
    }

    extern "RustQt" {
        #[qobject]
        #[qml_element]
        #[qml_singleton]
        #[qproperty(QString, version)]
        #[qproperty(QString, test_mode)]
        #[qproperty(QString, gui_thread_id)]
        type Backend = super::BackendRust;

        #[qsignal]
        fn result(self: Pin<&mut Backend>, request_id: i32, ok: bool, payload_json: QString);

        #[qsignal]
        fn event(self: Pin<&mut Backend>, name: QString, payload_json: QString);

        #[qinvokable]
        fn core_version(self: Pin<&mut Backend>) -> QString;

        #[qinvokable]
        fn invoke(self: Pin<&mut Backend>, command: QString, args_json: QString) -> i32;

        #[qinvokable]
        fn finish_test(self: Pin<&mut Backend>, ok: bool, summary: QString);
    }

    extern "RustQt" {
        #[qobject]
        #[qml_element]
        #[qml_singleton]
        #[qproperty(QString, scheme_id)]
        #[qproperty(QString, scheme_label)]
        #[qproperty(bool, is_light)]
        #[qproperty(QString, background)]
        #[qproperty(QString, surface)]
        #[qproperty(QString, raised)]
        #[qproperty(QString, border)]
        #[qproperty(QString, dim)]
        #[qproperty(QString, text)]
        #[qproperty(QString, primary)]
        #[qproperty(QString, accent)]
        #[qproperty(QString, error)]
        #[qproperty(QString, island_border)]
        #[qproperty(QString, notch_text)]
        #[qproperty(QString, v_fill)]
        #[qproperty(QString, v_fill_hi)]
        #[qproperty(QString, v_fill_soft)]
        #[qproperty(QString, v_stroke)]
        #[qproperty(QString, v_stroke_hi)]
        #[qproperty(QString, v_hover)]
        #[qproperty(QString, v_track)]
        #[qproperty(QString, text_secondary)]
        #[qproperty(QString, text_hint)]
        #[qproperty(QString, font_family)]
        #[qproperty(QString, mono_family)]
        #[qproperty(bool, translucent)]
        #[qproperty(f64, glass_strength)]
        #[qproperty(bool, reduce_motion)]
        #[qproperty(bool, hermes_theme_sync)]
        #[qproperty(f64, animation_speed)]
        #[qproperty(QString, page_transition)]
        #[qproperty(f64, page_transition_speed)]
        #[qproperty(bool, show_date)]
        #[qproperty(QString, hour_format)]
        #[qproperty(QString, panel_clock_color)]
        #[qproperty(bool, notch_border_enabled)]
        #[qproperty(QString, notch_border_color)]
        #[qproperty(f64, notch_border_opacity)]
        #[qproperty(f64, notch_border_width)]
        #[qproperty(f64, companion_shift)]
        #[qproperty(QString, schemes_json)]
        #[qproperty(QString, glyphs_json)]
        #[qproperty(QString, active_glyphs_json)]
        type Theme = super::ThemeRust;

        #[qinvokable]
        fn select_scheme(self: Pin<&mut Theme>, scheme_id: QString);

        /// P6: artwork seed colour (`#rrggbb`, or empty for none) for the Album scheme.
        #[qinvokable]
        fn set_album_seed(self: Pin<&mut Theme>, seed: QString);

        #[qinvokable]
        fn glyph_paths_json(self: Pin<&mut Theme>, name: QString, active: bool) -> QString;

        /// Emitted once after all resolved theme properties have been updated.
        #[qsignal]
        fn theme_synced(self: Pin<&mut Theme>);
    }

    extern "RustQt" {
        #[qobject]
        #[qml_element]
        #[qml_singleton]
        #[qproperty(QString, mode)]
        #[qproperty(QString, view)]
        #[qproperty(bool, view_navigated)]
        #[qproperty(QString, view_label)]
        #[qproperty(QString, view_icon)]
        #[qproperty(QString, back_view)]
        #[qproperty(QString, back_label)]
        #[qproperty(bool, is_home)]
        #[qproperty(f64, panel_x)]
        #[qproperty(f64, panel_y)]
        #[qproperty(f64, panel_w)]
        #[qproperty(f64, panel_h)]
        #[qproperty(f64, radius)]
        #[qproperty(f64, target_w)]
        #[qproperty(f64, target_h)]
        #[qproperty(f64, viewport_w)]
        #[qproperty(f64, viewport_h)]
        #[qproperty(f64, glass_open)]
        #[qproperty(f64, hand_off_fade)]
        #[qproperty(f64, notch_progress)]
        #[qproperty(QString, notch_path)]
        #[qproperty(bool, is_notching)]
        #[qproperty(bool, arrived)]
        #[qproperty(bool, animating)]
        #[qproperty(bool, panel_anchor)]
        #[qproperty(bool, has_native_pill)]
        #[qproperty(f64, native_pill_w)]
        #[qproperty(f64, native_pill_h)]
        #[qproperty(bool, edge_strip_active)]
        #[qproperty(f64, edge_strip_x)]
        #[qproperty(f64, edge_strip_w)]
        #[qproperty(QString, side_buttons_json)]
        #[qproperty(bool, side_interactive)]
        #[qproperty(QString, views_json)]
        #[qproperty(QString, view_labels_json)]
        #[qproperty(i32, unread)]
        #[qproperty(bool, dnd)]
        #[qproperty(bool, game_mode)]
        #[qproperty(QString, hover_cause)]
        #[qproperty(bool, palette_open)]
        #[qproperty(bool, swipe_navigation)]
        #[qproperty(f64, stage_offset_x)]
        #[qproperty(bool, scheme_wipe_host)]
        type Shell = super::ShellRust;

        #[qinvokable]
        fn step(self: Pin<&mut Shell>, dt_secs: f64);

        #[qinvokable]
        fn report_viewport(self: Pin<&mut Shell>, w: f64, h: f64, scale: f64);

        #[qinvokable]
        fn report_content_size(self: Pin<&mut Shell>, w: f64, h: f64, valid: bool);

        #[qinvokable]
        fn set_pointer_inside(self: Pin<&mut Shell>, inside: bool);

        /// P6: hover-notice surface size (approval / notification popup).
        #[qinvokable]
        fn report_hover_size(self: Pin<&mut Shell>, w: f64, h: f64);

        /// P6: command palette visibility (grows the fit floor while open).
        #[qinvokable]
        fn report_palette_open(self: Pin<&mut Shell>, open: bool);

        /// Docked island extension (colour picker) input/blur rect in window coordinates
        /// (radius `EXTENSION_RADIUS`); `visible = false` clears it.
        #[qinvokable]
        fn report_extension(
            self: Pin<&mut Shell>,
            id: QString,
            visible: bool,
            x: f64,
            y: f64,
            w: f64,
            h: f64,
        );

        #[qinvokable]
        fn open_home(self: Pin<&mut Shell>);

        #[qinvokable]
        fn pin_island(self: Pin<&mut Shell>);

        /// Click feedback for a pressed control. Plays only while the `clickSounds` setting
        /// is on, unless `force` (the preview when that setting is switched on).
        #[qinvokable]
        fn play_click(self: Pin<&mut Shell>, force: bool);

        #[qinvokable]
        fn collapse(self: Pin<&mut Shell>);

        #[qinvokable]
        fn select_view(self: Pin<&mut Shell>, view: QString);

        #[qinvokable]
        fn next_view(self: Pin<&mut Shell>, direction: i32);

        #[qinvokable]
        fn go_back(self: Pin<&mut Shell>);

        #[qinvokable]
        fn run_side_action(
            self: Pin<&mut Shell>,
            action_json: QString,
            x: f64,
            y: f64,
            side: QString,
        );

        /// A click site announces where the next page change comes from: "forward" (tile or
        /// link) or "back", with the clicked element's centre in scene coordinates.
        #[qinvokable]
        fn hint_navigation(self: Pin<&mut Shell>, kind: QString, x: f64, y: f64);

        /// Sent just before a view change while Large. `kind` is the clicked side
        /// ("left"/"right"/"bottom") or "forward"/"back"/"next"/"prev"; x/y are scene
        /// coordinates of the origin, negative when there is none.
        #[qsignal]
        fn prepare_page_transition(
            self: Pin<&mut Shell>,
            x: f64,
            y: f64,
            kind: QString,
            dragged: bool,
        );

        #[qinvokable]
        fn dispatch_intent(self: Pin<&mut Shell>, intent_json: QString);

        #[qinvokable]
        fn begin_drag(self: Pin<&mut Shell>, x: f64, y: f64, now_ms: f64);

        #[qinvokable]
        fn update_drag(self: Pin<&mut Shell>, x: f64, y: f64, now_ms: f64);

        #[qinvokable]
        fn end_drag(self: Pin<&mut Shell>, x: f64, y: f64, cancelled: bool);

        #[qinvokable]
        fn handle_wheel_delta(self: Pin<&mut Shell>, dx: f64, dy: f64, now_ms: f64);

        #[qinvokable]
        fn window_debug_json(
            self: Pin<&mut Shell>,
            corner_x: i32,
            corner_y: i32,
            center_x: i32,
            center_y: i32,
        ) -> QString;

        #[qinvokable]
        fn grab_window_png(self: Pin<&mut Shell>, path: QString) -> bool;

        #[qinvokable]
        fn frame_stats_json(self: Pin<&mut Shell>) -> QString;

        #[qinvokable]
        fn reset_frame_stats(self: Pin<&mut Shell>);

        #[qinvokable]
        fn press_positions_json(self: Pin<&mut Shell>) -> QString;

        #[qinvokable]
        fn reset_press_positions(self: Pin<&mut Shell>);

        #[qinvokable]
        fn release_caches(self: Pin<&mut Shell>);

        #[qinvokable]
        fn perf_counters_json(self: Pin<&mut Shell>) -> QString;

        #[qinvokable]
        fn reset_perf_counters(self: Pin<&mut Shell>);

        /// Registers whether an `IslandSurface` wipe host is mounted to coordinate scheme wipes.
        #[qinvokable]
        fn register_scheme_wipe_host(self: Pin<&mut Shell>, active: bool);

        /// Requests a colour-scheme wipe before applying `scheme_id`. Returns false when no wipe host is active.
        #[qinvokable]
        fn request_scheme_wipe(self: Pin<&mut Shell>, scheme_id: QString) -> bool;

        /// Signals `SchemePicker` that the old surface snapshot is frozen and `scheme_id` may now be applied.
        #[qinvokable]
        fn notify_scheme_wipe_ready(self: Pin<&mut Shell>, scheme_id: QString);

        #[qsignal]
        fn scheme_wipe_requested(self: Pin<&mut Shell>, scheme_id: QString);

        #[qsignal]
        fn scheme_wipe_ready(self: Pin<&mut Shell>, scheme_id: QString);
    }

    impl cxx_qt::Threading for Backend {}
    impl cxx_qt::Initialize for Backend {}
    impl cxx_qt::Threading for Theme {}
    impl cxx_qt::Initialize for Theme {}
    impl cxx_qt::Threading for Shell {}
    impl cxx_qt::Initialize for Shell {}
}
