//! A counter that says "it happened again" and nothing else.
use tokio::sync::watch;

/// Cloned senders share one count, so several sources can feed the same listener.
#[derive(Clone, Default)]
pub struct Pulse(watch::Sender<u64>);

impl Pulse {
    pub fn fire(&self) {
        self.0.send_modify(|count| *count = count.wrapping_add(1));
    }

    pub fn watch(&self) -> watch::Receiver<u64> {
        self.0.subscribe()
    }
}
