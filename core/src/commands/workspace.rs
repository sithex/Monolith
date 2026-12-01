//! Launcher commit uses the shared settings transaction.
use std::future::Future;

static SETTINGS_GATE: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());
tokio::task_local! { static SETTINGS_TRANSACTION: (); }

/// settings_patch takes this guard too. The only re-entry is its direct call from a scoped
/// launcher transaction, on the same task. Spawned tasks never inherit the scope.
pub async fn settings_guard() -> Option<tokio::sync::MutexGuard<'static, ()>> {
    if SETTINGS_TRANSACTION.try_with(|()| ()).is_ok() {
        None
    } else {
        Some(SETTINGS_GATE.lock().await)
    }
}
pub async fn serialized_settings<F: Future>(future: F) -> F::Output {
    let _guard = SETTINGS_GATE.lock().await;
    SETTINGS_TRANSACTION.scope((), future).await
}
