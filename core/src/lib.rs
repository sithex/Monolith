//! Monolith Island core library — services, settings, contracts, and system integrations.

pub mod bus;
pub mod cli;
pub mod cli_notify;
pub mod commands;
pub mod contract;
pub mod data_dirs;
pub mod error;
pub mod identity;
pub mod integrations;
pub mod keyseq;
pub mod memory;
pub mod paths;
pub mod platform;
pub mod runtime;
pub mod services;
pub mod singleton;
pub mod state;
#[cfg(target_os = "linux")]
mod status_temps;
#[cfg(any(test, feature = "test-probes"))]
pub mod testhooks;
pub mod window;
