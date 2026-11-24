use cxx_qt_build::{CxxQtBuilder, QmlModule};

fn main() {
    println!("cargo:rerun-if-changed=qml/Main.qml");

    CxxQtBuilder::new_qml_module(QmlModule::new("com.monolith.island").qml_files(["qml/Main.qml"]))
        .qt_module("Gui")
        .qt_module("Quick")
        .qt_module("QuickControls2")
        .file("src/bridge.rs")
        .build();
}
