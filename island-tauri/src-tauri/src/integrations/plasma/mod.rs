//! Plasma bridge components. None starts a worker or queries the desktop on import.
pub mod anchor;
#[cfg(target_os = "linux")]
pub mod companion;
pub mod game_effects;
#[cfg(target_os = "linux")]
pub mod gamemode;
#[cfg(target_os = "linux")]
pub mod notch_live;
#[cfg(target_os = "linux")]
pub mod panel_socket;
#[cfg(target_os = "linux")]
mod qdbus;
#[cfg(all(target_os = "linux", feature = "tauri-app"))]
pub mod runtime;
#[cfg(target_os = "linux")]
pub mod status_file;
