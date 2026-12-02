use cxx_qt_lib::{QQmlApplicationEngine, QUrl};
use monolith_qml_island::{
    bridge::{self, qobject, InitialShellConfig},
    core::{self, contract::island::UiKind, singleton::InstanceGuard},
    events::EventBus,
    host::AppHost,
    native_host::{
        discover_initial_anchor, initial_region_backend_bounds, placement_for_anchor, NativeHost,
        OVERLAY_HEIGHT, OVERLAY_WIDTH,
    },
    paths::LaunchOptions,
    tray::{current_autostart_enabled, TRAY_ICON_PNG},
};
mod terminal;

use serde::Deserialize;
use std::sync::Arc;

#[path = "views/p8_kwin.rs"]
mod p8_kwin;

const FONT_REGULAR: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/OpenRunde-Regular.ttf"));
const FONT_MEDIUM: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/OpenRunde-Medium.ttf"));
const FONT_SEMIBOLD: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/OpenRunde-Semibold.ttf"));
const FONT_BOLD: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/OpenRunde-Bold.ttf"));

#[derive(Deserialize)]
struct ScreenGeo {
    x: i32,
    y: i32,
    width: i32,
    height: i32,
    dpr: f64,
}

fn run() -> Result<std::process::ExitCode, String> {
    core::memory::limit_malloc_arenas();
    #[cfg(all(target_os = "linux", target_env = "gnu"))]
    unsafe {
        libc::mallopt(libc::M_ARENA_MAX, 1);
    }
    core::memory::install_async_runtime();

    let opts = LaunchOptions::from_env_and_args(std::env::args().skip(1))
        .map_err(|e| format!("CLI error: {e}"))?;
    let (paths, cfg) = opts
        .resolve()
        .map_err(|e| format!("Path resolution error: {e}"))?;
    let guard = InstanceGuard::acquire_with_status(&paths.runtime_dir, &paths.data_dir)
        .map_err(|e| format!("Singleton lock error: {e:#}"))?;
    let initial_anchor = discover_initial_anchor(cfg.test_instance);

    if !qobject::create_qapplication() {
        return Err("QApplication creation failed".into());
    }
    for font in [FONT_REGULAR, FONT_MEDIUM, FONT_SEMIBOLD, FONT_BOLD] {
        if !qobject::register_font_bytes(font) {
            tracing::warn!("Failed to register bundled OpenRunde font face");
        }
    }

    // Tauri already shares the bounded Plasma startup discovery with this port.
    // If it expires on a multi-output Plasma desktop, don't map a generic pill
    // on an unrelated output. The native host keeps looking and maps on recovery.
    let waiting_for_anchor = initial_anchor.is_none()
        && !cfg.test_instance
        && qobject::multiple_screens()
        && core::integrations::plasma::anchor::plasma_session(
            std::env::var("XDG_CURRENT_DESKTOP").ok().as_deref(),
        );
    let output = initial_anchor
        .as_ref()
        .map_or("", |anchor| anchor.output.as_str());
    let screen: ScreenGeo = initial_anchor
        .as_ref()
        .map(|a| {
            serde_json::from_str(&qobject::primary_screen_geometry(
                a.screen.x.round() as i32,
                a.screen.y.round() as i32,
            ))
        })
        .unwrap_or_else(|| serde_json::from_str(&qobject::primary_screen_geometry(0, 0)))
        .unwrap_or(ScreenGeo {
            x: 0,
            y: 0,
            width: 1280,
            height: 800,
            dpr: 1.0,
        });

    let (win_x, win_y, win_w, win_h, native_pill, native_output) = if let Some(ref anchor) =
        initial_anchor
    {
        match placement_for_anchor(anchor) {
            Ok((x, y, w, h, pill)) => (x, y, w as i32, h as i32, Some(pill), anchor.output.clone()),
            Err(error) => {
                tracing::warn!(%error, "Anchor placement invalid; falling back to top-center");
                let w = (OVERLAY_WIDTH as i32).min(screen.width.max(320));
                let h = (OVERLAY_HEIGHT as i32).min(screen.height.max(240));
                (
                    screen.x + (screen.width - w) / 2,
                    screen.y,
                    w,
                    h,
                    None,
                    String::new(),
                )
            }
        }
    } else {
        let w = (OVERLAY_WIDTH as i32).min(screen.width.max(320));
        let h = (OVERLAY_HEIGHT as i32).min(screen.height.max(240));
        (
            screen.x + (screen.width - w) / 2,
            screen.y,
            w,
            h,
            None,
            String::new(),
        )
    };

    let events = EventBus::new();
    let host = AppHost::start(
        paths,
        &cfg,
        Some(guard),
        events,
        Arc::new(bridge::set_clipboard_via_qt),
        Arc::new(bridge::request_qt_quit),
    )
    .map_err(|e| format!("Host startup error: {e}"))?;

    if let Ok(mut reg) = host.region.lock() {
        initial_region_backend_bounds(reg.backend_mut(), win_x, win_y, win_w, win_h);
    }

    bridge::install_host(Arc::clone(&host), opts.test_mode.clone());
    bridge::install_initial_shell(InitialShellConfig {
        native_pill,
        native_output,
        win_w: f64::from(win_w),
        win_h: f64::from(win_h),
        scale: screen.dpr.max(1.0),
    });
    // Configure the region controller before QML initializes Shell so its initial
    // GeometryReport is never overwritten by an empty controller install.
    if let Err(error) = host.configure_region(
        win_x,
        win_y,
        win_w,
        win_h,
        native_pill.is_some(),
        native_pill,
    ) {
        tracing::warn!(%error, "Initial region install failed");
    }

    if opts.cli.ui == UiKind::Island {
        qobject::create_system_tray(TRAY_ICON_PNG, current_autostart_enabled());
    }

    terminal::register();
    let mut engine = QQmlApplicationEngine::new();
    cxx_qt::init_qml_module!("com.monolith.island");
    {
        let Some(mut engine_pin) = engine.as_mut() else {
            drop(engine);
            host.shutdown();
            qobject::destroy_qapplication();
            return Err("QQmlApplicationEngine::new() returned null".into());
        };
        engine_pin
            .as_mut()
            .add_import_path(&cxx_qt_lib::QString::from("qrc:/qt/qml"));
        let url = QUrl::from("qrc:/qt/qml/com/monolith/island/qml/Main.qml");
        engine_pin.as_mut().load(&url);
        if !qobject::attach_root_window(engine_pin.as_mut()) {
            drop(engine);
            host.shutdown();
            qobject::destroy_qapplication();
            return Err("Failed to load root window from Main.qml".into());
        }
        qobject::configure_window_placement(
            win_x,
            win_y,
            win_w,
            win_h,
            initial_anchor.is_none(),
            output,
        );
        if let Err(error) = host.reapply_region() {
            tracing::warn!(%error, "Initial region sync failed");
            if native_pill.is_some() || waiting_for_anchor {
                qobject::apply_mask_and_blur(&[], &[]);
            }
        }
        if !waiting_for_anchor {
            qobject::show_root_window();
        }
    }

    if let Some(guard) = host.take_instance_guard() {
        match NativeHost::start(Arc::clone(&host), guard, initial_anchor) {
            Ok(nh) => host.set_native_host(nh),
            Err(error) => tracing::warn!(%error, "NativeHost startup failed"),
        }
    }

    let kwin_services = p8_kwin::KWinServices::start(host.clone());
    let rc = qobject::exec_qapplication();
    if let Some(services) = kwin_services {
        services.shutdown();
    }
    bridge::shutdown_qt_refs();
    drop(engine);
    host.shutdown();
    qobject::destroy_qapplication();
    Ok(std::process::ExitCode::from(u8::try_from(rc).unwrap_or(1)))
}

fn main() -> std::process::ExitCode {
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("warn")),
        )
        .with_writer(std::io::stderr)
        .init();

    match run() {
        Ok(code) => code,
        Err(err) => {
            eprintln!("monolith-qml-island: {err}");
            std::process::ExitCode::from(2)
        }
    }
}
