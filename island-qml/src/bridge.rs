use crate::core::{
    commands::shared,
    contract::{
        events::{IslandStateChanged, SettingsChanged},
        frontend::{Appearance, VisualChanged},
        island::{
            GeometryReport, HoverCause, IslandMode, IslandState, IslandView, RoundedRect, UiIntent,
        },
        settings::{Settings, SettingsPatch},
        workspace::{LauncherChanged, LayoutAction, LayoutChanged, LayoutModel},
    },
    error::IslandError,
    state::machine::Intent,
};
use crate::events::ContractEvent;
use crate::host::{AppHost, QmlCommandHost};
use crate::schemes::{glyph_paths_json, resolve_theme, schemes_catalog_json};
use crate::shell::{
    companion_notch_slot, next_view, parse_view, swipe_axis, swipe_direction, swipe_offset,
    update_drag_velocity, view_icon, view_label, view_wire_name, visible_views, ShellAnimator,
    PERF_COUNTERS,
};
use crate::tray::{current_autostart_enabled, handle_tray_click, tooltip_text};
use cxx_qt::CxxQtType;
use cxx_qt::Threading;
use cxx_qt_lib::QString;
use std::pin::Pin;
use std::sync::{
    atomic::{AtomicBool, AtomicI32, Ordering},
    Arc, Mutex, OnceLock,
};
use std::time::{Duration, Instant};

static INSTALLED_HOST: OnceLock<Arc<AppHost>> = OnceLock::new();
static INSTALLED_TEST_MODE: OnceLock<String> = OnceLock::new();
static INITIAL_SHELL_CONFIG: Mutex<Option<InitialShellConfig>> = Mutex::new(None);
static SHELL_ANIMATOR: Mutex<Option<ShellAnimator>> = Mutex::new(None);
/// Island extension changes queued by `Shell::report_extension`, applied on the next event-loop pass.
static PENDING_EXTENSIONS: Mutex<Vec<(String, Option<RoundedRect>)>> = Mutex::new(Vec::new());
static LAST_STEP_TIME: Mutex<Option<Instant>> = Mutex::new(None);
static QT_RUNNING: AtomicBool = AtomicBool::new(false);

static QT_THREAD: Mutex<Option<cxx_qt::CxxQtThread<qobject::Backend>>> = Mutex::new(None);
static THEME_THREAD: Mutex<Option<cxx_qt::CxxQtThread<qobject::Theme>>> = Mutex::new(None);
static SHELL_THREAD: Mutex<Option<cxx_qt::CxxQtThread<qobject::Shell>>> = Mutex::new(None);
static NEXT_REQ_ID: AtomicI32 = AtomicI32::new(1);
static ALBUM_ROLES: Mutex<Option<crate::schemes::SchemeRoles>> = Mutex::new(None);

#[derive(Clone)]
pub struct InitialShellConfig {
    pub native_pill: Option<RoundedRect>,
    pub native_output: String,
    pub win_w: f64,
    pub win_h: f64,
    pub scale: f64,
}

#[derive(Default)]
struct DragState {
    active: bool,
    start_x: f64,
    start_y: f64,
    last_x: f64,
    last_t_ms: f64,
    last_instant: Option<Instant>,
    velocity_px_per_ms: f64,
    axis: &'static str,
    wheel_accum: f64,
    wheel_until_ms: f64,
}

static DRAG_STATE: Mutex<Option<DragState>> = Mutex::new(None);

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
    }

    extern "RustQt" {
        #[qobject]
        #[qml_element]
        #[qml_singleton]
        #[qproperty(QString, mode)]
        #[qproperty(QString, view)]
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
        fn run_side_action(self: Pin<&mut Shell>, action_json: QString);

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
    }

    impl cxx_qt::Threading for Backend {}
    impl cxx_qt::Initialize for Backend {}
    impl cxx_qt::Threading for Theme {}
    impl cxx_qt::Initialize for Theme {}
    impl cxx_qt::Threading for Shell {}
    impl cxx_qt::Initialize for Shell {}
}

pub struct BackendRust {
    version: QString,
    test_mode: QString,
    gui_thread_id: QString,
}

impl Default for BackendRust {
    fn default() -> Self {
        Self {
            version: QString::from(env!("CARGO_PKG_VERSION")),
            test_mode: QString::from(INSTALLED_TEST_MODE.get().map(String::as_str).unwrap_or("")),
            gui_thread_id: QString::from(""),
        }
    }
}

pub struct ThemeRust {
    scheme_id: QString,
    scheme_label: QString,
    is_light: bool,
    background: QString,
    surface: QString,
    raised: QString,
    border: QString,
    dim: QString,
    text: QString,
    primary: QString,
    accent: QString,
    error: QString,
    island_border: QString,
    notch_text: QString,
    v_fill: QString,
    v_fill_hi: QString,
    v_fill_soft: QString,
    v_stroke: QString,
    v_stroke_hi: QString,
    v_hover: QString,
    v_track: QString,
    text_secondary: QString,
    text_hint: QString,
    font_family: QString,
    mono_family: QString,
    translucent: bool,
    glass_strength: f64,
    reduce_motion: bool,
    hermes_theme_sync: bool,
    animation_speed: f64,
    show_date: bool,
    hour_format: QString,
    panel_clock_color: QString,
    notch_border_enabled: bool,
    notch_border_color: QString,
    notch_border_opacity: f64,
    notch_border_width: f64,
    companion_shift: f64,
    schemes_json: QString,
    glyphs_json: QString,
    active_glyphs_json: QString,
}

impl Default for ThemeRust {
    fn default() -> Self {
        Self {
            scheme_id: QString::from("green"),
            scheme_label: QString::from("Green"),
            is_light: false,
            background: QString::from("#050a08"),
            surface: QString::from("#0a1410"),
            raised: QString::from("#101b16"),
            border: QString::from("#193026"),
            dim: QString::from("#507862"),
            text: QString::from("#dceee4"),
            primary: QString::from("#eef8f2"),
            accent: QString::from("#1ed48a"),
            error: QString::from("#ff5c5c"),
            island_border: QString::from("#193026"),
            notch_text: QString::from("#dceee4"),
            v_fill: QString::from("#10ffffff"),
            v_fill_hi: QString::from("#1fffffff"),
            v_fill_soft: QString::from("#0cffffff"),
            v_stroke: QString::from("#10ffffff"),
            v_stroke_hi: QString::from("#29ffffff"),
            v_hover: QString::from("#17ffffff"),
            v_track: QString::from("#24ffffff"),
            text_secondary: QString::from("#b8ffffff"),
            text_hint: QString::from("#a3ffffff"),
            font_family: QString::from("OpenRunde"),
            mono_family: QString::from("DejaVu Sans Mono"),
            translucent: true,
            glass_strength: 0.55,
            reduce_motion: false,
            hermes_theme_sync: false,
            animation_speed: 100.0,
            show_date: true,
            hour_format: QString::from("h24"),
            panel_clock_color: QString::from("#dceee4"),
            notch_border_enabled: true,
            notch_border_color: QString::from("#1ed48a"),
            notch_border_opacity: 0.1,
            notch_border_width: 0.8,
            companion_shift: 0.0,
            schemes_json: QString::from(&schemes_catalog_json()),
            glyphs_json: QString::from(""),
            active_glyphs_json: QString::from(""),
        }
    }
}

pub struct ShellRust {
    mode: QString,
    view: QString,
    view_label: QString,
    view_icon: QString,
    back_view: QString,
    back_label: QString,
    is_home: bool,
    panel_x: f64,
    panel_y: f64,
    panel_w: f64,
    panel_h: f64,
    radius: f64,
    target_w: f64,
    target_h: f64,
    viewport_w: f64,
    viewport_h: f64,
    glass_open: f64,
    hand_off_fade: f64,
    notch_progress: f64,
    notch_path: QString,
    is_notching: bool,
    arrived: bool,
    animating: bool,
    panel_anchor: bool,
    has_native_pill: bool,
    native_pill_w: f64,
    native_pill_h: f64,
    side_buttons_json: QString,
    side_interactive: bool,
    views_json: QString,
    view_labels_json: QString,
    unread: i32,
    dnd: bool,
    game_mode: bool,
    hover_cause: QString,
    palette_open: bool,
    swipe_navigation: bool,
    stage_offset_x: f64,
    last_mode_tag: u8,
    last_view: Option<IslandView>,
    last_back_view: Option<IslandView>,
    last_cause_tag: u8,
    last_notch_path: String,
    last_views_rev: u64,
    last_side_buttons_rev: u64,
}

impl Default for ShellRust {
    fn default() -> Self {
        Self {
            mode: QString::from("still"),
            view: QString::from("terminal"),
            view_label: QString::from("Hermes"),
            view_icon: QString::from("terminal"),
            back_view: QString::from("terminal"),
            back_label: QString::from("Hermes"),
            is_home: true,
            panel_x: 515.0,
            panel_y: 8.0,
            panel_w: 150.0,
            panel_h: 42.0,
            radius: 20.0,
            target_w: 150.0,
            target_h: 42.0,
            viewport_w: 1180.0,
            viewport_h: 800.0,
            glass_open: 1.0,
            hand_off_fade: 1.0,
            notch_progress: 0.0,
            notch_path: QString::from(""),
            is_notching: false,
            arrived: false,
            animating: false,
            panel_anchor: false,
            has_native_pill: false,
            native_pill_w: 150.0,
            native_pill_h: 36.0,
            side_buttons_json: QString::from("[]"),
            side_interactive: false,
            views_json: QString::from("[\"terminal\",\"settings\"]"),
            view_labels_json: QString::from(&ShellAnimator::view_labels_json()),
            unread: 0,
            dnd: false,
            game_mode: false,
            hover_cause: QString::from(""),
            palette_open: false,
            swipe_navigation: true,
            stage_offset_x: 0.0,
            last_mode_tag: 255,
            last_view: None,
            last_back_view: None,
            last_cause_tag: 255,
            last_notch_path: String::new(),
            last_views_rev: 0,
            last_side_buttons_rev: 0,
        }
    }
}

/// Corner radius of docked island extensions (the colour picker's 14 px panel).
const EXTENSION_RADIUS: f64 = 14.0;

fn rgba_from_hex_alpha(hex: &str, alpha: f64) -> String {
    let trimmed = hex.trim().trim_start_matches('#');
    if trimmed.len() == 6 && trimmed.chars().all(|c| c.is_ascii_hexdigit()) {
        let a = (alpha.clamp(0.0, 1.0) * 255.0).round() as u8;
        format!("#{a:02x}{trimmed}")
    } else {
        hex.to_owned()
    }
}

fn sync_theme_properties(
    mut theme: Pin<&mut qobject::Theme>,
    visual: &VisualChanged,
    settings: &Settings,
    native_output: &str,
) {
    let album = ALBUM_ROLES.lock().ok().and_then(|g| g.clone());
    let resolved = resolve_theme(visual.appearance, settings, &visual.palette, album.as_ref());
    let eff = &resolved.effective;
    let label = crate::schemes::scheme_by_id(visual.appearance).name;
    let glass = settings.translucent;

    theme
        .as_mut()
        .set_scheme_id(QString::from(&resolved.wire_id));
    theme.as_mut().set_scheme_label(QString::from(label));
    theme.as_mut().set_is_light(resolved.is_light);
    theme
        .as_mut()
        .set_background(QString::from(&eff.background));
    theme.as_mut().set_surface(QString::from(&eff.surface));
    theme.as_mut().set_raised(QString::from(&resolved.raised));
    theme.as_mut().set_border(QString::from(&eff.border));
    theme.as_mut().set_dim(QString::from(&eff.dim));
    theme.as_mut().set_text(QString::from(&eff.text));
    theme.as_mut().set_primary(QString::from(&eff.primary));
    theme.as_mut().set_accent(QString::from(&eff.accent));
    theme.as_mut().set_error(QString::from(&eff.error));
    theme
        .as_mut()
        .set_island_border(QString::from(&resolved.island_border));
    theme
        .as_mut()
        .set_notch_text(QString::from(&resolved.notch_text));

    let overlay = if resolved.is_light {
        eff.text.as_str()
    } else {
        "#ffffff"
    };
    let ink = if resolved.is_light {
        "#000000"
    } else {
        "#ffffff"
    };
    let v_fill_soft = rgba_from_hex_alpha(overlay, 0.045);
    let v_fill_solid = rgba_from_hex_alpha(overlay, 0.065);
    theme.as_mut().set_v_fill(QString::from(if glass {
        &v_fill_soft
    } else {
        &v_fill_solid
    }));
    theme
        .as_mut()
        .set_v_fill_hi(QString::from(&rgba_from_hex_alpha(overlay, 0.12)));
    theme.as_mut().set_v_fill_soft(QString::from(&v_fill_soft));
    theme
        .as_mut()
        .set_v_stroke(QString::from(&rgba_from_hex_alpha(
            overlay,
            if resolved.is_light { 0.09 } else { 0.065 },
        )));
    theme
        .as_mut()
        .set_v_stroke_hi(QString::from(&rgba_from_hex_alpha(
            overlay,
            if resolved.is_light { 0.18 } else { 0.16 },
        )));
    theme
        .as_mut()
        .set_v_hover(QString::from(&rgba_from_hex_alpha(overlay, 0.09)));
    theme
        .as_mut()
        .set_v_track(QString::from(&rgba_from_hex_alpha(
            overlay,
            if resolved.is_light { 0.16 } else { 0.14 },
        )));
    theme
        .as_mut()
        .set_text_secondary(QString::from(&rgba_from_hex_alpha(ink, 0.72)));
    theme
        .as_mut()
        .set_text_hint(QString::from(&rgba_from_hex_alpha(ink, 0.64)));

    let font_name = if settings.ui_font == crate::core::contract::settings::UiFont::System {
        "Noto Sans"
    } else {
        "OpenRunde"
    };
    theme.as_mut().set_font_family(QString::from(font_name));
    theme.as_mut().set_translucent(glass);
    let strength = (settings.glass_strength / 100.0).clamp(0.0, 1.0);
    theme.as_mut().set_glass_strength(if resolved.is_light {
        crate::schemes::light_glass_strength(&eff.background, &eff.text, strength)
    } else {
        strength
    });
    theme.as_mut().set_reduce_motion(settings.reduce_motion);
    theme
        .as_mut()
        .set_hermes_theme_sync(settings.hermes_theme_sync);
    theme.as_mut().set_animation_speed(settings.animation_speed);
    theme.as_mut().set_show_date(settings.show_date);
    theme.as_mut().set_hour_format(QString::from(
        if settings.hour_format == crate::core::contract::settings::HourFormat::H12 {
            "h12"
        } else {
            "h24"
        },
    ));
    let clock_col = if settings.panel_clock_color.trim().is_empty() {
        eff.surface.as_str()
    } else {
        settings.panel_clock_color.as_str()
    };
    theme
        .as_mut()
        .set_panel_clock_color(QString::from(clock_col));
    theme
        .as_mut()
        .set_notch_border_enabled(settings.notch_border_enabled);
    let nbc = if settings.notch_border_color.trim().is_empty() {
        eff.accent.as_str()
    } else {
        settings.notch_border_color.as_str()
    };
    theme.as_mut().set_notch_border_color(QString::from(nbc));
    theme
        .as_mut()
        .set_notch_border_opacity(settings.notch_border_opacity);
    theme
        .as_mut()
        .set_notch_border_width(settings.notch_border_width);

    let companion_here = settings.companion_enabled
        && (settings.companion_monitor.is_empty() || settings.companion_monitor == native_output);
    let shift = if !native_output.is_empty() && companion_here {
        (companion_notch_slot(settings.companion_character) - 20.0).max(0.0)
    } else {
        0.0
    };
    theme.as_mut().set_companion_shift(shift);
}

fn sync_shell_properties(
    mut shell: Pin<&mut qobject::Shell>,
    anim: &ShellAnimator,
    frame: &crate::shell::ShellFrame,
) {
    PERF_COUNTERS.sync_calls.fetch_add(1, Ordering::Relaxed);
    let (mode_tag, mode_str) = match anim.state.mode {
        IslandMode::Still => (0_u8, "still"),
        IslandMode::Hover => (1_u8, "hover"),
        IslandMode::Large => (2_u8, "large"),
    };
    let back_target = anim.previous_back_view();
    let (cause_tag, cause_str) = match &anim.state.hover_cause {
        Some(HoverCause::Pointer) => (1_u8, "pointer"),
        Some(HoverCause::PanelPill) => (2_u8, "panelPill"),
        Some(HoverCause::Notification { .. }) => (3_u8, "notification"),
        Some(HoverCause::Alert { .. }) => (4_u8, "alert"),
        None => (0_u8, ""),
    };

    qobject::note_shell_still(anim.state.mode == IslandMode::Still);
    if shell.rust().last_mode_tag != mode_tag {
        shell.as_mut().rust_mut().last_mode_tag = mode_tag;
        shell.as_mut().set_mode(QString::from(mode_str));
    }
    if shell.rust().last_view != Some(anim.state.view) {
        shell.as_mut().rust_mut().last_view = Some(anim.state.view);
        let view_str = view_wire_name(anim.state.view);
        shell.as_mut().set_view(QString::from(view_str));
        shell
            .as_mut()
            .set_view_label(QString::from(view_label(anim.state.view)));
        shell
            .as_mut()
            .set_view_icon(QString::from(view_icon(anim.state.view)));
        shell
            .as_mut()
            .set_is_home(anim.state.view == IslandView::Terminal);
    }
    if shell.rust().last_back_view != Some(back_target) {
        shell.as_mut().rust_mut().last_back_view = Some(back_target);
        shell
            .as_mut()
            .set_back_view(QString::from(view_wire_name(back_target)));
        shell
            .as_mut()
            .set_back_label(QString::from(view_label(back_target)));
    }
    if shell.panel_x().to_bits() != frame.panel_x.to_bits() {
        shell.as_mut().set_panel_x(frame.panel_x);
    }
    if shell.panel_y().to_bits() != frame.panel_y.to_bits() {
        shell.as_mut().set_panel_y(frame.panel_y);
    }
    if shell.panel_w().to_bits() != frame.panel_w.to_bits() {
        shell.as_mut().set_panel_w(frame.panel_w);
    }
    if shell.panel_h().to_bits() != frame.panel_h.to_bits() {
        shell.as_mut().set_panel_h(frame.panel_h);
    }
    if shell.radius().to_bits() != frame.radius.to_bits() {
        shell.as_mut().set_radius(frame.radius);
    }
    if shell.target_w().to_bits() != frame.target_w.to_bits() {
        shell.as_mut().set_target_w(frame.target_w);
    }
    if shell.target_h().to_bits() != frame.target_h.to_bits() {
        shell.as_mut().set_target_h(frame.target_h);
    }
    if shell.viewport_w().to_bits() != anim.viewport_w.to_bits() {
        shell.as_mut().set_viewport_w(anim.viewport_w);
    }
    if shell.viewport_h().to_bits() != anim.viewport_h.to_bits() {
        shell.as_mut().set_viewport_h(anim.viewport_h);
    }
    if shell.glass_open().to_bits() != frame.glass_open.to_bits() {
        shell.as_mut().set_glass_open(frame.glass_open);
    }
    if shell.hand_off_fade().to_bits() != frame.hand_off_fade.to_bits() {
        shell.as_mut().set_hand_off_fade(frame.hand_off_fade);
    }
    if shell.notch_progress().to_bits() != frame.notch_progress.to_bits() {
        shell.as_mut().set_notch_progress(frame.notch_progress);
    }
    if shell.rust().last_notch_path != frame.notch_path {
        shell
            .as_mut()
            .rust_mut()
            .last_notch_path
            .clone_from(&frame.notch_path);
        shell
            .as_mut()
            .set_notch_path(QString::from(&frame.notch_path));
    }
    if *shell.is_notching() != frame.is_notching {
        shell.as_mut().set_is_notching(frame.is_notching);
    }
    if *shell.arrived() != frame.arrived {
        shell.as_mut().set_arrived(frame.arrived);
    }
    // A fresh run must never integrate the preceding idle interval. Other
    // callers (layout/content changes) can start the driver without a mode change.
    if frame.animating && !*shell.animating() {
        if let Ok(mut previous) = LAST_STEP_TIME.lock() {
            *previous = Some(Instant::now());
        }
    }
    if *shell.animating() != frame.animating {
        shell.as_mut().set_animating(frame.animating);
    }
    let has_pill = anim.native_pill.is_some();
    if *shell.panel_anchor() != has_pill {
        shell.as_mut().set_panel_anchor(has_pill);
    }
    if *shell.has_native_pill() != has_pill {
        shell.as_mut().set_has_native_pill(has_pill);
    }
    if let Some(p) = anim.native_pill {
        if shell.native_pill_w().to_bits() != p.width.to_bits() {
            shell.as_mut().set_native_pill_w(p.width);
        }
        if shell.native_pill_h().to_bits() != p.height.to_bits() {
            shell.as_mut().set_native_pill_h(p.height);
        }
    }
    if shell.rust().last_side_buttons_rev != frame.side_buttons_rev {
        shell.as_mut().rust_mut().last_side_buttons_rev = frame.side_buttons_rev;
        PERF_COUNTERS
            .side_buttons_json_pushes
            .fetch_add(1, Ordering::Relaxed);
        shell
            .as_mut()
            .set_side_buttons_json(QString::from(anim.side_buttons_json()));
    }
    if *shell.side_interactive() != frame.side_interactive {
        shell.as_mut().set_side_interactive(frame.side_interactive);
    }
    let views_rev = anim.views_rev();
    if shell.rust().last_views_rev != views_rev {
        shell.as_mut().rust_mut().last_views_rev = views_rev;
        PERF_COUNTERS
            .views_json_pushes
            .fetch_add(1, Ordering::Relaxed);
        shell
            .as_mut()
            .set_views_json(QString::from(anim.views_json()));
    }
    let unread = anim.state.unread as i32;
    if *shell.unread() != unread {
        shell.as_mut().set_unread(unread);
    }
    if *shell.dnd() != anim.state.dnd {
        shell.as_mut().set_dnd(anim.state.dnd);
    }
    if *shell.game_mode() != anim.state.game_mode {
        shell.as_mut().set_game_mode(anim.state.game_mode);
    }
    if shell.rust().last_cause_tag != cause_tag {
        shell.as_mut().rust_mut().last_cause_tag = cause_tag;
        shell.as_mut().set_hover_cause(QString::from(cause_str));
    }
    if *shell.palette_open() != anim.palette_open {
        shell.as_mut().set_palette_open(anim.palette_open);
    }
    if *shell.swipe_navigation() != anim.settings.swipe_navigation {
        shell
            .as_mut()
            .set_swipe_navigation(anim.settings.swipe_navigation);
    }
    if anim.state.mode != IslandMode::Large || !anim.settings.swipe_navigation {
        if let Ok(mut slot) = DRAG_STATE.lock() {
            if let Some(ds) = slot.as_mut() {
                ds.active = false;
                ds.axis = "pending";
            }
        }
        if *shell.stage_offset_x() != 0.0 {
            shell.as_mut().set_stage_offset_x(0.0);
        }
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

impl cxx_qt::Initialize for qobject::Backend {
    fn initialize(mut self: Pin<&mut Self>) {
        QT_RUNNING.store(true, Ordering::Release);
        let tid = qobject::current_thread_id_str();
        self.as_mut().set_gui_thread_id(QString::from(&tid));
        if let Some(mode) = INSTALLED_TEST_MODE.get() {
            self.as_mut().set_test_mode(QString::from(mode));
        }

        let qt_thread = self.qt_thread();
        if let Ok(mut slot) = QT_THREAD.lock() {
            *slot = Some(qt_thread.clone());
        }

        if let Some(host) = INSTALLED_HOST.get() {
            #[cfg(debug_assertions)]
            let expected_tid = tid.clone();
            let sink_thread = qt_thread;
            host.events.install_sink(Arc::new(move |name, payload| {
                #[cfg(debug_assertions)]
                let expected_tid = expected_tid.clone();

                // Update Theme and Shell singletons reactively on every host event.
                if name == IslandStateChanged::WIRE_NAME {
                    if let Some(h) = INSTALLED_HOST.get() {
                        let onset = Instant::now();
                        let next = h.actor.handle.state();
                        if let Ok(t) = SHELL_THREAD.lock() {
                            if let Some(st) = t.as_ref() {
                                let _ = st.queue(move |mut obj| {
                                    let mut rep_to_send = None;
                                    let mut animating = false;
                                    let mut retargeted = false;
                                    if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
                                        if let Some(anim) = slot.as_mut() {
                                            retargeted = anim.state.mode != next.mode;
                                            anim.set_state(next);
                                            let frame = anim.step(0.0);
                                            rep_to_send = frame.geometry_report.clone();
                                            animating = frame.animating;
                                            sync_shell_properties(obj.as_mut(), anim, &frame);
                                        }
                                    }
                                    if let (Some(rep), Some(h2)) =
                                        (rep_to_send.as_ref(), INSTALLED_HOST.get())
                                    {
                                        apply_geometry_on_qt_thread(h2, rep);
                                    }
                                    if retargeted && animating {
                                        if let Ok(mut previous) = LAST_STEP_TIME.lock() {
                                            *previous = Some(onset);
                                        }
                                    }
                                });
                            }
                        }
                        h.nudge_native();
                    }
                } else if name == SettingsChanged::WIRE_NAME {
                    if let Some(h) = INSTALLED_HOST.get() {
                        if let Ok(settings) = h.services.settings.get() {
                            let s1 = settings.clone();
                            let s2 = settings;
                            if let Ok(t) = SHELL_THREAD.lock() {
                                if let Some(st) = t.as_ref() {
                                    let _ = st.queue(move |mut obj| {
                                        let mut rep_to_send = None;
                                        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
                                            if let Some(anim) = slot.as_mut() {
                                                anim.set_settings(s1);
                                                let frame = anim.step(0.0);
                                                rep_to_send = frame.geometry_report.clone();
                                                sync_shell_properties(obj.as_mut(), anim, &frame);
                                            }
                                        }
                                        if let (Some(rep), Some(h2)) =
                                            (rep_to_send.as_ref(), INSTALLED_HOST.get())
                                        {
                                            apply_geometry_on_qt_thread(h2, rep);
                                        }
                                    });
                                }
                            }
                            if let Ok(t) = THEME_THREAD.lock() {
                                if let Some(tt) = t.as_ref() {
                                    let _ = tt.queue(move |obj| {
                                        if let Some(h2) = INSTALLED_HOST.get() {
                                            if let Ok(vis) = h2.visual.snapshot(&h2.services, None) {
                                                let out = SHELL_ANIMATOR
                                                    .lock()
                                                    .ok()
                                                    .and_then(|g| g.as_ref().map(|a| a.native_output.clone()))
                                                    .unwrap_or_default();
                                                sync_theme_properties(obj, &vis, &s2, &out);
                                            }
                                        }
                                    });
                                }
                            }
                        }
                        h.nudge_native();
                    }
                } else if name == VisualChanged::WIRE_NAME {
                    if let Some(h) = INSTALLED_HOST.get() {
                        if let (Ok(vis), Ok(settings)) =
                            (h.visual.snapshot(&h.services, None), h.services.settings.get())
                        {
                            if let Ok(t) = THEME_THREAD.lock() {
                                if let Some(tt) = t.as_ref() {
                                    let _ = tt.queue(move |obj| {
                                        let out = SHELL_ANIMATOR
                                            .lock()
                                            .ok()
                                            .and_then(|g| g.as_ref().map(|a| a.native_output.clone()))
                                            .unwrap_or_default();
                                        sync_theme_properties(obj, &vis, &settings, &out);
                                    });
                                }
                            }
                        }
                        h.nudge_native();
                    }
                } else if name == LayoutChanged::WIRE_NAME {
                    if let Some(h) = INSTALLED_HOST.get() {
                        if let Ok(next) = h.workspace.layout_get() {
                            if let Ok(t) = SHELL_THREAD.lock() {
                                if let Some(st) = t.as_ref() {
                                    let _ = st.queue(move |mut obj| {
                                        let mut rep_to_send = None;
                                        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
                                            if let Some(anim) = slot.as_mut() {
                                                anim.set_layout(next);
                                                let frame = anim.step(0.0);
                                                rep_to_send = frame.geometry_report.clone();
                                                sync_shell_properties(obj.as_mut(), anim, &frame);
                                            }
                                        }
                                        if let (Some(rep), Some(h2)) =
                                            (rep_to_send.as_ref(), INSTALLED_HOST.get())
                                        {
                                            apply_geometry_on_qt_thread(h2, rep);
                                        }
                                    });
                                }
                            }
                        }
                    }
                } else if name == LauncherChanged::WIRE_NAME {
                    if let Some(h) = INSTALLED_HOST.get() {
                        if let Ok(settings) = h.services.settings.get() {
                            if let Ok(next) = h.workspace.launcher_get(&settings.module_registry) {
                                if let Ok(t) = SHELL_THREAD.lock() {
                                    if let Some(st) = t.as_ref() {
                                        let _ = st.queue(move |mut obj| {
                                            let mut rep_to_send = None;
                                            if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
                                                if let Some(anim) = slot.as_mut() {
                                                    anim.set_launcher(next);
                                                    let frame = anim.step(0.0);
                                                    rep_to_send = frame.geometry_report.clone();
                                                    sync_shell_properties(obj.as_mut(), anim, &frame);
                                                }
                                            }
                                            if let (Some(rep), Some(h2)) =
                                                (rep_to_send.as_ref(), INSTALLED_HOST.get())
                                            {
                                                apply_geometry_on_qt_thread(h2, rep);
                                            }
                                        });
                                    }
                                }
                            }
                        }
                    }
                }

                let _ = sink_thread.queue(move |mut obj| {
                    #[cfg(debug_assertions)]
                    {
                        let cur_tid = qobject::current_thread_id_str();
                        if cur_tid != expected_tid {
                            eprintln!(
                                "ERROR: event {name} delivered off GUI thread ({cur_tid} != {expected_tid})"
                            );
                        }
                    }
                    obj.as_mut()
                        .event(QString::from(name), QString::from(&payload));
                });
            }));
        }
    }
}

impl cxx_qt::Initialize for qobject::Theme {
    fn initialize(self: Pin<&mut Self>) {
        if let Ok(mut slot) = THEME_THREAD.lock() {
            *slot = Some(self.qt_thread());
        }
        if let Some(host) = INSTALLED_HOST.get() {
            if let (Ok(vis), Ok(settings)) = (
                host.visual.snapshot(&host.services, None),
                host.services.settings.get(),
            ) {
                let out = INITIAL_SHELL_CONFIG
                    .lock()
                    .ok()
                    .and_then(|c| c.as_ref().map(|x| x.native_output.clone()))
                    .unwrap_or_default();
                sync_theme_properties(self, &vis, &settings, &out);
            }
        }
    }
}

impl qobject::Theme {
    pub fn set_album_seed(self: Pin<&mut Self>, seed: QString) {
        let seed = seed.to_string();
        let roles = (!seed.is_empty()).then(|| crate::views::album::album_palette(&seed));
        if let Ok(mut slot) = ALBUM_ROLES.lock() {
            if slot.as_ref().map(|r| (&r.background, &r.accent))
                == roles.as_ref().map(|r| (&r.background, &r.accent))
            {
                return;
            }
            *slot = roles;
        }
        let Some(host) = INSTALLED_HOST.get() else {
            return;
        };
        if let (Ok(vis), Ok(settings)) = (
            host.visual.snapshot(&host.services, None),
            host.services.settings.get(),
        ) {
            let out = INITIAL_SHELL_CONFIG
                .lock()
                .ok()
                .and_then(|c| c.as_ref().map(|x| x.native_output.clone()))
                .unwrap_or_default();
            sync_theme_properties(self, &vis, &settings, &out);
        }
    }

    pub fn select_scheme(self: Pin<&mut Self>, scheme_id: QString) {
        let Some(host) = INSTALLED_HOST.get().cloned() else {
            return;
        };
        let raw = scheme_id.to_string();
        let Ok(appearance) = serde_json::from_value::<Appearance>(serde_json::Value::String(raw))
        else {
            return;
        };
        let cmd_host = QmlCommandHost(host);
        crate::core::runtime::spawn(async move {
            if let Err(error) = shared::appearance_set(cmd_host, appearance).await {
                tracing::warn!(%error, "select_scheme failed");
            }
        });
    }

    pub fn glyph_paths_json(self: Pin<&mut Self>, name: QString, active: bool) -> QString {
        QString::from(glyph_paths_json(&name.to_string(), active))
    }
}

impl cxx_qt::Initialize for qobject::Shell {
    fn initialize(mut self: Pin<&mut Self>) {
        if let Ok(mut slot) = SHELL_THREAD.lock() {
            *slot = Some(self.qt_thread());
        }
        let Some(host) = INSTALLED_HOST.get() else {
            return;
        };
        let cfg = INITIAL_SHELL_CONFIG
            .lock()
            .ok()
            .and_then(|g| g.clone())
            .unwrap_or(InitialShellConfig {
                native_pill: None,
                native_output: String::new(),
                win_w: 1180.0,
                win_h: 800.0,
                scale: 1.0,
            });
        let state = host.actor.handle.state();
        let settings = host.services.settings.get().unwrap_or_default();
        let layout = host
            .workspace
            .layout_get()
            .unwrap_or_else(|_| LayoutChanged {
                rev: 1,
                unchanged_sizing: true,
                layout: LayoutModel {
                    version: 1,
                    preset: crate::core::contract::workspace::LayoutPreset::Spacious {},
                    button_diameter: 38.0,
                    gap: 10.0,
                    buttons: Vec::new(),
                },
            });
        let launcher = host
            .workspace
            .launcher_get(&settings.module_registry)
            .unwrap_or(LauncherChanged {
                rev: 1,
                editing: false,
                items: Vec::new(),
            });

        let mut anim = ShellAnimator::new(
            state,
            settings,
            layout,
            launcher,
            cfg.native_pill,
            cfg.native_output,
            cfg.win_w,
            cfg.win_h,
            cfg.scale,
        );
        let frame = anim.step(0.0);
        if let Some(rep) = frame.geometry_report.as_ref() {
            apply_geometry_on_qt_thread(host, rep);
        }
        sync_shell_properties(self.as_mut(), &anim, &frame);
        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
            *slot = Some(anim);
        }
    }
}

impl qobject::Shell {
    pub fn step(mut self: Pin<&mut Self>, dt_secs: f64) {
        let actual_dt = if dt_secs > 0.0 {
            dt_secs
        } else {
            let now = Instant::now();
            let mut slot = LAST_STEP_TIME.lock().ok();
            let prev = slot.as_ref().and_then(|s| **s);
            if let Some(ref mut s) = slot {
                **s = Some(now);
            }
            prev.map(|p| now.duration_since(p).as_secs_f64())
                .unwrap_or(1.0 / 60.0)
        };

        let mut rep_to_send = None;
        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
            if let Some(anim) = slot.as_mut() {
                let frame = anim.step(actual_dt);
                rep_to_send = frame.geometry_report.clone();
                sync_shell_properties(self.as_mut(), anim, &frame);
            }
        }
        if let (Some(rep), Some(host)) = (rep_to_send.as_ref(), INSTALLED_HOST.get()) {
            apply_geometry_on_qt_thread(host, rep);
        }
    }

    pub fn report_viewport(mut self: Pin<&mut Self>, w: f64, h: f64, scale: f64) {
        let mut rep_to_send = None;
        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
            if let Some(anim) = slot.as_mut() {
                anim.set_viewport(w, h, scale);
                let frame = anim.step(0.0);
                rep_to_send = frame.geometry_report.clone();
                sync_shell_properties(self.as_mut(), anim, &frame);
            }
        }
        if let (Some(rep), Some(host)) = (rep_to_send.as_ref(), INSTALLED_HOST.get()) {
            apply_geometry_on_qt_thread(host, rep);
        }
    }

    pub fn report_content_size(mut self: Pin<&mut Self>, w: f64, h: f64, valid: bool) {
        let mut rep_to_send = None;
        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
            if let Some(anim) = slot.as_mut() {
                anim.set_content_size(valid.then_some(w), valid.then_some(h));
                let frame = anim.step(0.0);
                rep_to_send = frame.geometry_report.clone();
                sync_shell_properties(self.as_mut(), anim, &frame);
            }
        }
        if let (Some(rep), Some(host)) = (rep_to_send.as_ref(), INSTALLED_HOST.get()) {
            apply_geometry_on_qt_thread(host, rep);
        }
    }

    pub fn report_hover_size(mut self: Pin<&mut Self>, w: f64, h: f64) {
        let mut rep_to_send = None;
        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
            if let Some(anim) = slot.as_mut() {
                anim.set_hover_size(w, h);
                let frame = anim.step(0.0);
                rep_to_send = frame.geometry_report.clone();
                sync_shell_properties(self.as_mut(), anim, &frame);
            }
        }
        if let (Some(rep), Some(host)) = (rep_to_send.as_ref(), INSTALLED_HOST.get()) {
            apply_geometry_on_qt_thread(host, rep);
        }
    }

    /// Queues the change and applies it on the next event-loop pass. QML calls this from
    /// `visible`/geometry handlers, which also fire inside `sync_shell_properties` while
    /// `SHELL_ANIMATOR` is locked (closing the island hides an open picker); applying it
    /// synchronously re-locked the mutex on the GUI thread and deadlocked the island.
    pub fn report_extension(
        self: Pin<&mut Self>,
        id: QString,
        visible: bool,
        x: f64,
        y: f64,
        w: f64,
        h: f64,
    ) {
        let rect = visible.then_some(RoundedRect {
            x,
            y,
            width: w,
            height: h,
            radius: EXTENSION_RADIUS,
        });
        if let Ok(mut pending) = PENDING_EXTENSIONS.lock() {
            pending.push((id.to_string(), rect));
        }
        let _ = self
            .qt_thread()
            .queue(|shell: Pin<&mut qobject::Shell>| shell.apply_pending_extensions());
    }

    fn apply_pending_extensions(mut self: Pin<&mut Self>) {
        let pending = match PENDING_EXTENSIONS.lock() {
            Ok(mut p) => std::mem::take(&mut *p),
            Err(_) => return,
        };
        if pending.is_empty() {
            return;
        }
        let mut rep_to_send = None;
        // try_lock: never block the GUI thread on the animator.
        if let Ok(mut slot) = SHELL_ANIMATOR.try_lock() {
            if let Some(anim) = slot.as_mut() {
                let mut changed = false;
                for (id, rect) in &pending {
                    changed |= anim.set_extension(id, *rect);
                }
                if changed {
                    let frame = anim.step(0.0);
                    rep_to_send = frame.geometry_report.clone();
                    sync_shell_properties(self.as_mut(), anim, &frame);
                }
            }
        } else if let Ok(mut p) = PENDING_EXTENSIONS.lock() {
            // Busy (should not happen outside a sync): keep the changes and retry next pass.
            let newer = std::mem::replace(&mut *p, pending);
            p.extend(newer);
            drop(p);
            let _ = self
                .qt_thread()
                .queue(|shell: Pin<&mut qobject::Shell>| shell.apply_pending_extensions());
        }
        if let (Some(rep), Some(host)) = (rep_to_send.as_ref(), INSTALLED_HOST.get()) {
            apply_geometry_on_qt_thread(host, rep);
        }
    }

    pub fn report_palette_open(mut self: Pin<&mut Self>, open: bool) {
        let mut rep_to_send = None;
        if let Ok(mut slot) = SHELL_ANIMATOR.lock() {
            if let Some(anim) = slot.as_mut() {
                anim.set_palette(open);
                let frame = anim.step(0.0);
                rep_to_send = frame.geometry_report.clone();
                sync_shell_properties(self.as_mut(), anim, &frame);
            }
        }
        if let (Some(rep), Some(host)) = (rep_to_send.as_ref(), INSTALLED_HOST.get()) {
            apply_geometry_on_qt_thread(host, rep);
        }
    }

    pub fn set_pointer_inside(self: Pin<&mut Self>, inside: bool) {
        if inside {
            let suppress = SHELL_ANIMATOR.lock().ok().is_some_and(|slot| {
                slot.as_ref()
                    .is_some_and(|a| a.native_pill.is_some() && a.state.mode == IslandMode::Still)
            });
            if !suppress {
                dispatch_actor_intent(UiIntent::PointerEnter);
            }
        } else {
            dispatch_actor_intent(UiIntent::PointerLeave);
        }
    }

    pub fn open_home(self: Pin<&mut Self>) {
        let Some(host) = INSTALLED_HOST.get().cloned() else {
            return;
        };
        crate::core::runtime::spawn(async move {
            let st = host.actor.handle.state();
            if st.mode != IslandMode::Large {
                let _ = host.actor.handle.dispatch(Intent::Pin).await;
            }
            if st.view != IslandView::Terminal {
                let _ = host
                    .actor
                    .handle
                    .dispatch(Intent::SelectView(IslandView::Terminal))
                    .await;
            }
        });
    }

    pub fn pin_island(self: Pin<&mut Self>) {
        dispatch_actor_intent(UiIntent::Pin);
    }

    pub fn play_click(self: Pin<&mut Self>, force: bool) {
        let Some(host) = INSTALLED_HOST.get().cloned() else {
            return;
        };
        // The settings read takes a lock; keep it off the GUI thread.
        crate::core::runtime::spawn_blocking(move || {
            if force || host.services.settings.get().is_ok_and(|s| s.click_sounds) {
                host.click.play();
            }
        });
    }

    pub fn collapse(self: Pin<&mut Self>) {
        dispatch_actor_intent(UiIntent::Collapse);
    }

    pub fn select_view(self: Pin<&mut Self>, view: QString) {
        if let Some(v) = parse_view(&view.to_string()) {
            dispatch_actor_intent(UiIntent::SelectView { view: v });
        }
    }

    pub fn next_view(self: Pin<&mut Self>, direction: i32) {
        let target = SHELL_ANIMATOR.lock().ok().and_then(|slot| {
            slot.as_ref().and_then(|anim| {
                let ids = visible_views(&anim.settings);
                next_view(anim.state.view, direction, &ids)
            })
        });
        if let Some(v) = target {
            dispatch_actor_intent(UiIntent::SelectView { view: v });
        }
    }

    pub fn go_back(self: Pin<&mut Self>) {
        let target = SHELL_ANIMATOR
            .lock()
            .ok()
            .and_then(|mut slot| slot.as_mut().map(ShellAnimator::pop_back_target))
            .unwrap_or(IslandView::Terminal);
        dispatch_actor_intent(UiIntent::SelectView { view: target });
    }

    pub fn run_side_action(mut self: Pin<&mut Self>, action_json: QString) {
        let Ok(action) = serde_json::from_str::<LayoutAction>(&action_json.to_string()) else {
            return;
        };
        let Some(host) = INSTALLED_HOST.get().cloned() else {
            return;
        };
        match action {
            LayoutAction::OpenApp { view } => {
                dispatch_actor_intent(UiIntent::SelectView { view });
            }
            LayoutAction::AppGrid {} => {
                dispatch_actor_intent(UiIntent::SelectView {
                    view: IslandView::Launcher,
                });
            }
            LayoutAction::Settings {} => {
                dispatch_actor_intent(UiIntent::SelectView {
                    view: IslandView::Settings,
                });
            }
            LayoutAction::Volume {} => {
                dispatch_actor_intent(UiIntent::SelectView {
                    view: IslandView::Mixer,
                });
            }
            LayoutAction::NowPlaying {} => {
                dispatch_actor_intent(UiIntent::SelectView {
                    view: IslandView::Music,
                });
            }
            LayoutAction::Timer {} => {
                dispatch_actor_intent(UiIntent::SelectView {
                    view: IslandView::Timer,
                });
            }
            LayoutAction::ToggleDnd {} => {
                let dnd = !host.actor.handle.state().dnd;
                dispatch_actor_intent(UiIntent::SetDnd { on: dnd });
            }
            LayoutAction::Collapse {} => {
                dispatch_actor_intent(UiIntent::Collapse);
            }
            LayoutAction::ToggleGameMode {} => {
                let next = !host.actor.handle.state().game_mode;
                let cmd_host = QmlCommandHost(host);
                crate::core::runtime::spawn(async move {
                    let patch = SettingsPatch {
                        game_mode: Some(next),
                        ..Default::default()
                    };
                    let _ = shared::settings_patch(cmd_host, patch).await;
                });
            }
            LayoutAction::CommandPalette {} => {
                // The QML CommandPalette watches `Shell.palette_open` and opens on the rising edge.
                self.as_mut().report_palette_open(true);
            }
            other => {
                // Remaining quick actions (media, screenshot, launcher desktop, etc.) route through core commands.
                tracing::debug!(?other, "Side action dispatched");
            }
        }
    }

    pub fn dispatch_intent(self: Pin<&mut Self>, intent_json: QString) {
        if let Ok(intent) = serde_json::from_str::<UiIntent>(&intent_json.to_string()) {
            dispatch_actor_intent(intent);
        }
    }

    pub fn begin_drag(mut self: Pin<&mut Self>, x: f64, y: f64, now_ms: f64) {
        let can_drag = SHELL_ANIMATOR
            .lock()
            .ok()
            .and_then(|s| {
                s.as_ref()
                    .map(|a| a.state.mode == IslandMode::Large && a.settings.swipe_navigation)
            })
            .unwrap_or(false);
        if !can_drag {
            if let Ok(mut slot) = DRAG_STATE.lock() {
                if let Some(ds) = slot.as_mut() {
                    ds.active = false;
                }
            }
            if *self.stage_offset_x() != 0.0 {
                self.as_mut().set_stage_offset_x(0.0);
            }
            return;
        }
        if let Ok(mut slot) = DRAG_STATE.lock() {
            let (wheel_accum, wheel_until_ms) = slot
                .as_ref()
                .map(|d| (d.wheel_accum, d.wheel_until_ms))
                .unwrap_or((0.0, 0.0));
            *slot = Some(DragState {
                active: true,
                start_x: x,
                start_y: y,
                last_x: x,
                last_t_ms: now_ms,
                last_instant: Some(Instant::now()),
                velocity_px_per_ms: 0.0,
                axis: "pending",
                wheel_accum,
                wheel_until_ms,
            });
        }
    }

    pub fn update_drag(mut self: Pin<&mut Self>, x: f64, y: f64, now_ms: f64) {
        let mut offset = None;
        if let Ok(mut slot) = DRAG_STATE.lock() {
            let Some(ds) = slot.as_mut().filter(|d| d.active) else {
                return;
            };
            let dx = x - ds.start_x;
            let dy = y - ds.start_y;
            if ds.axis == "pending" {
                ds.axis = swipe_axis(dx, dy);
                if ds.axis == "y" {
                    ds.active = false;
                    offset = Some(0.0);
                }
            }
            if ds.axis == "x" {
                ds.velocity_px_per_ms = update_drag_velocity(
                    ds.velocity_px_per_ms,
                    ds.last_x,
                    x,
                    now_ms - ds.last_t_ms,
                );
                ds.last_x = x;
                ds.last_t_ms = now_ms;
                ds.last_instant = Some(Instant::now());
                let (page, count, width) = SHELL_ANIMATOR
                    .lock()
                    .ok()
                    .and_then(|s| {
                        s.as_ref().map(|a| {
                            let ids = visible_views(&a.settings);
                            let idx = ids.iter().position(|v| *v == a.state.view).unwrap_or(0);
                            (idx, ids.len(), (a.panel_w_cached() - 22.0).max(1.0))
                        })
                    })
                    .unwrap_or((0, 1, 538.0));
                offset = Some(swipe_offset(dx, page, count, width));
            }
        }
        if let Some(next_offset) = offset {
            if (*self.stage_offset_x() - next_offset).abs() > f64::EPSILON {
                self.as_mut().set_stage_offset_x(next_offset);
            }
        }
    }

    pub fn end_drag(mut self: Pin<&mut Self>, x: f64, _y: f64, cancelled: bool) {
        let mut dir = 0;
        if let Ok(mut slot) = DRAG_STATE.lock() {
            if let Some(ds) = slot.as_mut() {
                let was_active = ds.active;
                let axis = ds.axis;
                let start_x = ds.start_x;
                let mut velocity = ds.velocity_px_per_ms;
                let paused = ds
                    .last_instant
                    .is_some_and(|t| t.elapsed() > Duration::from_millis(80));
                ds.active = false;
                ds.axis = "pending";
                if paused {
                    velocity = 0.0;
                }
                if was_active && !cancelled && axis == "x" {
                    let dx = x - start_x;
                    if let Ok(s) = SHELL_ANIMATOR.lock() {
                        if let Some(anim) = s.as_ref() {
                            let ids = visible_views(&anim.settings);
                            let idx = ids.iter().position(|v| *v == anim.state.view).unwrap_or(0);
                            let stage_w = (anim.panel_w_cached() - 22.0).max(1.0);
                            dir = swipe_direction(dx, 0.0, stage_w, velocity, idx, ids.len());
                        }
                    }
                }
            }
        }
        if *self.stage_offset_x() != 0.0 {
            self.as_mut().set_stage_offset_x(0.0);
        }
        if dir != 0 {
            self.next_view(dir);
        }
    }

    pub fn handle_wheel_delta(self: Pin<&mut Self>, dx: f64, dy: f64, now_ms: f64) {
        let can_wheel = SHELL_ANIMATOR
            .lock()
            .ok()
            .and_then(|s| {
                s.as_ref()
                    .map(|a| a.state.mode == IslandMode::Large && a.settings.swipe_navigation)
            })
            .unwrap_or(false);
        if !can_wheel {
            return;
        }
        let mut trigger_dir = 0;
        if let Ok(mut slot) = DRAG_STATE.lock() {
            let ds = slot.get_or_insert_with(DragState::default);
            if now_ms > ds.wheel_until_ms {
                ds.wheel_accum = 0.0;
            }
            if dx.abs() > dy.abs() && dx.abs() >= 4.0 {
                ds.wheel_accum += dx;
                ds.wheel_until_ms = now_ms + 300.0;
                if ds.wheel_accum.abs() >= 120.0 {
                    trigger_dir = if ds.wheel_accum < 0.0 { 1 } else { -1 };
                    ds.wheel_accum = 0.0;
                }
            }
        }
        if trigger_dir != 0 {
            self.next_view(trigger_dir);
        }
    }

    pub fn window_debug_json(
        self: Pin<&mut Self>,
        corner_x: i32,
        corner_y: i32,
        center_x: i32,
        center_y: i32,
    ) -> QString {
        QString::from(&qobject::read_window_debug_info(
            corner_x, corner_y, center_x, center_y,
        ))
    }

    pub fn grab_window_png(self: Pin<&mut Self>, path: QString) -> bool {
        qobject::grab_window_png(&path.to_string())
    }

    pub fn frame_stats_json(self: Pin<&mut Self>) -> QString {
        let stamps = qobject::get_frame_timestamps_ns();
        let deltas_ms: Vec<f64> = stamps
            .windows(2)
            .map(|w| (w[1] - w[0]) as f64 / 1_000_000.0)
            .collect();
        let max_ms = deltas_ms.iter().copied().fold(0.0_f64, f64::max);
        let avg_ms = if deltas_ms.is_empty() {
            0.0
        } else {
            deltas_ms.iter().sum::<f64>() / deltas_ms.len() as f64
        };
        let json = serde_json::json!({
            "count": stamps.len(),
            "avgDeltaMs": avg_ms,
            "maxDeltaMs": max_ms,
            "deltasMs": deltas_ms,
        })
        .to_string();
        QString::from(&json)
    }

    pub fn reset_frame_stats(self: Pin<&mut Self>) {
        qobject::clear_frame_timestamps();
    }

    pub fn press_positions_json(self: Pin<&mut Self>) -> QString {
        QString::from(&qobject::get_press_positions())
    }

    pub fn reset_press_positions(self: Pin<&mut Self>) {
        qobject::clear_press_positions();
    }

    pub fn release_caches(self: Pin<&mut Self>) {
        qobject::release_memory_caches();
    }

    pub fn perf_counters_json(self: Pin<&mut Self>) -> QString {
        QString::from(&PERF_COUNTERS.snapshot_json())
    }

    pub fn reset_perf_counters(self: Pin<&mut Self>) {
        PERF_COUNTERS.reset();
    }
}

impl qobject::Backend {
    pub fn core_version(self: Pin<&mut Self>) -> QString {
        QString::from(env!("CARGO_PKG_VERSION"))
    }

    pub fn invoke(self: Pin<&mut Self>, command: QString, args_json: QString) -> i32 {
        let req_id = NEXT_REQ_ID
            .try_update(Ordering::Relaxed, Ordering::Relaxed, |cur| {
                Some(if cur == i32::MAX { 1 } else { cur + 1 })
            })
            .unwrap_or(1);
        let cmd = command.to_string();
        let args = args_json.to_string();
        let qt_thread = self.qt_thread();
        #[cfg(debug_assertions)]
        let expected_tid = self.rust().gui_thread_id.to_string();

        let Some(host) = INSTALLED_HOST.get().cloned() else {
            let err =
                serde_json::to_string(&IslandError::unavailable("Backend host is not initialized"))
                    .unwrap_or_else(|_| {
                        r#"{"code":"unavailable","message":"host missing"}"#.into()
                    });
            let _ = qt_thread.queue(move |mut obj| {
                obj.as_mut().result(req_id, false, QString::from(&err));
            });
            return req_id;
        };

        crate::core::runtime::spawn(async move {
            let outcome = host.invoke_json(&cmd, &args).await;
            let (ok, payload) = match outcome {
                Ok(json) => (true, json),
                Err(error) => (
                    false,
                    serde_json::to_string(&error).unwrap_or_else(|_| {
                        r#"{"code":"internal","message":"error serialization failed"}"#.into()
                    }),
                ),
            };
            let _ = qt_thread.queue(move |mut obj| {
                #[cfg(debug_assertions)]
                {
                    let cur_tid = qobject::current_thread_id_str();
                    if !expected_tid.is_empty() && cur_tid != expected_tid {
                        eprintln!(
                            "ERROR: invoke reply {req_id} delivered off GUI thread ({cur_tid} != {expected_tid})"
                        );
                    }
                }
                obj.as_mut()
                    .result(req_id, ok, QString::from(&payload));
            });
        });

        req_id
    }

    pub fn finish_test(self: Pin<&mut Self>, ok: bool, summary: QString) {
        println!("QML_TEST_DONE ok={ok} summary={summary}");
        qobject::exit_qapplication(if ok { 0 } else { 1 });
    }
}
