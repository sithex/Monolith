//! Shared async runtime facade replacing `tauri::async_runtime` in core/service modules so
//! `hermes-island` compiles without Tauri while keeping `island-tauri`'s single capped tokio
//! runtime (`memory::install_async_runtime`).

use std::{
    future::Future,
    sync::OnceLock,
};

pub type JoinHandle<T> = tokio::task::JoinHandle<T>;

static INSTALLED: OnceLock<tokio::runtime::Handle> = OnceLock::new();
static FALLBACK: OnceLock<tokio::runtime::Runtime> = OnceLock::new();

/// Register the process-wide tokio handle created by `memory::install_async_runtime`.
pub fn set(handle: tokio::runtime::Handle) {
    let _ = INSTALLED.set(handle);
}

fn process_handle() -> &'static tokio::runtime::Handle {
    if let Some(handle) = INSTALLED.get() {
        return handle;
    }
    FALLBACK
        .get_or_init(|| match crate::memory::async_runtime() {
            Ok(rt) => rt,
            Err(error) => panic!("failed to build fallback async runtime: {error}"),
        })
        .handle()
}

pub fn spawn<F>(future: F) -> JoinHandle<F::Output>
where
    F: Future + Send + 'static,
    F::Output: Send + 'static,
{
    process_handle().spawn(future)
}

pub fn spawn_blocking<F, R>(func: F) -> JoinHandle<R>
where
    F: FnOnce() -> R + Send + 'static,
    R: Send + 'static,
{
    process_handle().spawn_blocking(func)
}

pub fn block_on<F: Future>(future: F) -> F::Output {
    process_handle().block_on(future)
}
