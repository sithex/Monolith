use cxx_qt_lib::{QGuiApplication, QQmlApplicationEngine, QUrl};
use monolith_qml_island::core;

fn main() -> std::process::ExitCode {
    core::memory::limit_malloc_arenas();
    core::memory::install_async_runtime();

    let mut app = QGuiApplication::new();
    let mut engine = QQmlApplicationEngine::new();
    cxx_qt::init_qml_module!("com.monolith.island");

    let Some(mut engine_pin) = engine.as_mut() else {
        eprintln!("FATAL: QQmlApplicationEngine::new() returned null");
        return std::process::ExitCode::from(2);
    };

    let url = QUrl::from("qrc:/qt/qml/com/monolith/island/qml/Main.qml");
    engine_pin.as_mut().load(&url);

    let Some(app_pin) = app.as_mut() else {
        eprintln!("FATAL: QGuiApplication::new() returned null");
        return std::process::ExitCode::from(2);
    };
    let rc = app_pin.exec();
    std::process::ExitCode::from(u8::try_from(rc).unwrap_or(1))
}
