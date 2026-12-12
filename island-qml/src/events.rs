use crate::core::error::IslandError;
use crate::core::state::machine::SidePageTrigger;
use std::sync::{Arc, Mutex};

include!(concat!(env!("OUT_DIR"), "/contract_generated.rs"));

pub const TERMINAL_EVENT_NAME: &str = "terminal-event";

pub type EventSink = Arc<dyn Fn(&'static str, String, Option<SidePageTrigger>) + Send + Sync>;

#[derive(Default)]
struct Inner {
    sink: Option<EventSink>,
    buffered: Vec<(&'static str, String, Option<SidePageTrigger>)>,
}

/// Routes backend events either to an installed sink (the Qt GUI thread in production,
/// or a test recorder) or buffers early startup events until the QML `Backend` attaches.
#[derive(Default)]
pub struct EventBus {
    inner: Mutex<Inner>,
}

impl EventBus {
    pub fn new() -> Arc<Self> {
        Arc::new(Self::default())
    }

    pub fn install_sink(&self, sink: EventSink) {
        // Keep buffering until the backlog is empty. A producer (even the sink
        // itself) may emit while we deliver a batch outside the lock.
        loop {
            let queued = {
                let mut inner = self.inner.lock().unwrap_or_else(|e| e.into_inner());
                if inner.buffered.is_empty() {
                    inner.sink = Some(sink);
                    return;
                }
                std::mem::take(&mut inner.buffered)
            };
            for (name, payload, side_page) in queued {
                sink(name, payload, side_page);
            }
        }
    }

    pub fn emit<E: ContractEvent>(&self, event: &E) -> Result<(), IslandError> {
        self.emit_with_side_page(event, None)
    }

    pub fn emit_with_side_page<E: ContractEvent>(
        &self,
        event: &E,
        side_page: Option<SidePageTrigger>,
    ) -> Result<(), IslandError> {
        let payload = serde_json::to_string(event)
            .map_err(|e| IslandError::internal(format!("Cannot encode {}: {e}", E::WIRE_NAME)))?;
        self.deliver(E::WIRE_NAME, payload, side_page);
        Ok(())
    }

    pub fn emit_raw(&self, name: &'static str, payload_json: String) {
        self.deliver(name, payload_json, None);
    }

    fn deliver(
        &self,
        name: &'static str,
        payload_json: String,
        side_page: Option<SidePageTrigger>,
    ) {
        let sink = {
            let mut inner = self.inner.lock().unwrap_or_else(|e| e.into_inner());
            if let Some(sink) = &inner.sink {
                Some(Arc::clone(sink))
            } else {
                if inner.buffered.len() >= 256 {
                    inner.buffered.remove(0);
                }
                inner.buffered.push((name, payload_json, side_page));
                return;
            }
        };
        if let Some(sink) = sink {
            sink(name, payload_json, side_page);
        }
    }
}
