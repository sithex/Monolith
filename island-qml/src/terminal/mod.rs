unsafe extern "C" {
    fn monolith_register_terminal();
}

/// Register the statically linked QMLTermWidget view before loading the QML engine.
pub fn register() {
    // SAFETY: Called once by main, on the Qt GUI thread after QApplication is created.
    unsafe { monolith_register_terminal() }
}
