use cxx_qt_lib::{QQmlApplicationEngine, QUrl};
use monolith_qml_island::{
    bridge::{self, qobject},
    core::{self, singleton::InstanceGuard},
    events::EventBus,
    host::AppHost,
    paths::LaunchOptions,
};
use std::sync::Arc;

fn run() -> Result<std::process::ExitCode, String> {
    core::memory::limit_malloc_arenas();
    core::memory::install_async_runtime();

    let opts = LaunchOptions::from_env_and_args(std::env::args().skip(1))
        .map_err(|e| format!("CLI error: {e}"))?;
    let (paths, cfg) = opts
        .resolve()
        .map_err(|e| format!("Path resolution error: {e}"))?;
    let guard = InstanceGuard::acquire_with_status(&paths.runtime_dir, &paths.data_dir)
        .map_err(|e| format!("Singleton lock error: {e:#}"))?;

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

    bridge::install_host(Arc::clone(&host), opts.test_mode.clone());

    if !qobject::create_qapplication() {
        host.shutdown();
        return Err("QApplication creation failed".into());
    }

    let mut engine = QQmlApplicationEngine::new();
    cxx_qt::init_qml_module!("com.monolith.island");

    {
        let Some(mut engine_pin) = engine.as_mut() else {
            drop(engine);
            host.shutdown();
            qobject::destroy_qapplication();
            return Err("QQmlApplicationEngine::new() returned null".into());
        };
        let url = QUrl::from("qrc:/qt/qml/com/monolith/island/qml/Main.qml");
        engine_pin.as_mut().load(&url);
    }

    let rc = qobject::exec_qapplication();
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
