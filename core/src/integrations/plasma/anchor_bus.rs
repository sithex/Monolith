//! D-Bus transport for the native host's panel callback.
use super::{panel_reply, parse_pin_id, PanelCommand};
use anyhow::{anyhow, ensure, Result};
use serde_json::Value;
use std::sync::{Arc, Mutex};

pub const OBJECT_PATH: &str = "/Anchor";
pub const INTERFACE: &str = "local.hermes.Monolith.Anchor";
pub type AnchorDispatch = dyn Fn(PanelCommand) -> Result<Value> + Send + Sync;

// The native host and the companion connection have separate lifetimes. The
// single native host attaches its callback before the companion claims the name.
static DISPATCH: Mutex<Option<Arc<AnchorDispatch>>> = Mutex::new(None);

pub struct AnchorRegistration {
    _private: (),
}

impl AnchorRegistration {
    pub fn attach(dispatch: Arc<AnchorDispatch>) -> Result<Self> {
        let mut slot = DISPATCH
            .lock()
            .map_err(|_| anyhow!("Anchor dispatch lock poisoned"))?;
        ensure!(slot.is_none(), "Anchor dispatch is already registered");
        *slot = Some(dispatch);
        Ok(Self { _private: () })
    }
}

impl Drop for AnchorRegistration {
    fn drop(&mut self) {
        if let Ok(mut slot) = DISPATCH.lock() {
            slot.take();
        }
    }
}

pub(crate) struct AnchorBus;

#[zbus::interface(name = "local.hermes.Monolith.Anchor", spawn = false)]
impl AnchorBus {
    fn pin(&self, widget_id: &str) -> String {
        reply(parse_pin_id(widget_id))
    }

    fn moved(&self) -> String {
        reply(Some(PanelCommand::Moved))
    }

    fn status(&self) -> String {
        reply(Some(PanelCommand::Status))
    }
}

fn reply(command: Option<PanelCommand>) -> String {
    panel_reply(command, |command| {
        let dispatch = DISPATCH
            .lock()
            .ok()
            .and_then(|slot| slot.clone())
            .ok_or_else(|| anyhow!("Native anchor is unavailable"))?;
        dispatch(command)
    })
}
