//! Notch companion: the pointer position the notch's little face looks toward.
//!
//! Plasma widgets cannot read the global pointer on Wayland, so a tiny KWin script
//! (`companion-gaze.qml`, loaded only while the companion is on) sends it here as a
//! `Pointer(x, y)` call, throttled in KWin to 20 Hz and only while the pointer moves.
//! The island re-broadcasts it as the `Gaze(x, y)` signal, which every notch widget
//! receives with Plasma's D-Bus `SignalWatcher` and turns into eye movement itself.
//! Nothing here polls, and nothing runs while the pointer is still.
//!
//! The same object also carries file-copy progress for the closed notch
//! (`local.hermes.Monolith.Transfers`): a `CopyProgress(i)` signal in whole 10 % steps, at most
//! one per 3 s plus start and end (`jobs::core::NotchSteps`). A signal costs plasmashell no
//! config write and the island no process spawn, unlike the appearance push.
//!
//! It also tells the notch when the autoclicker is clicking
//! (`local.hermes.Monolith.Autoclicker`): `ClickingChanged(b)` on start and stop only, never
//! per click, and `Clicking() → b` for a notch that starts late.
//!
//! It also emits payload-free reaction cues (`local.hermes.Monolith.Reactions`): `Arrived()`
//! (at most once per 2 s, never carrying notification text/app names) when a new notification
//! is ingested, and `Opened()` when the island transitions closed→open. Five more say that
//! something the user waited for happened, and stay silent under Do Not Disturb: `ReplyDone()`
//! or `ReplyFailed()` when a Hermes turn ends, `TimerDone()`, `EventSoon()` five minutes before
//! a calendar event, and `FilesDone()` when a copy, move or download finished.
//!
//! The same connection also serves the drop shelf at `/Shelf`
//! (`local.hermes.Monolith.Shelf.Add(as uris) → u parked`): the notch hands dropped file
//! URIs over D-Bus so no shell command ever carries a file name. Rust validates every URI
//! (`shelf::core::parse_uri`).
use crate::{
    contract::island::{HoverCause, IslandMode, IslandState},
    integrations::calendar::soon::{AgendaFeed, Soon, WallTimer},
};
use anyhow::{Context, Result};
use std::{
    collections::BTreeMap,
    future::{pending, Future},
    path::PathBuf,
    sync::{
        atomic::{AtomicI32, Ordering},
        Arc, Mutex,
    },
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use tokio::sync::watch;
use zbus::object_server::SignalEmitter;

pub const BUS_NAME: &str = "local.hermes.Monolith";
pub const OBJECT_PATH: &str = "/Companion";
pub const INTERFACE: &str = "local.hermes.Monolith.Companion";
pub const TRANSFERS_INTERFACE: &str = "local.hermes.Monolith.Transfers";
pub const REACTIONS_INTERFACE: &str = "local.hermes.Monolith.Reactions";
pub const SHELF_PATH: &str = "/Shelf";
pub const SHELF_INTERFACE: &str = "local.hermes.Monolith.Shelf";
/// The KWin plugin name the island owns; only this name is ever unloaded.
pub const SCRIPT_NAME: &str = "monolith-companion-gaze";
const SCRIPT: &str = include_str!("companion-gaze.qml");
/// Faster calls than this are dropped (KWin sends at most one per 50 ms).
const MIN_INTERVAL: Duration = Duration::from_millis(12);
/// At most one notification-arrived reaction signal per 2 s.
const NOTIFY_COALESCE: Duration = Duration::from_secs(2);
/// Turns that end this close together give one cue.
const REPLY_BURST: Duration = Duration::from_secs(2);
/// Shorter than the shortest countdown (1 s), so timers run back to back each get a cue.
const TIMER_BURST: Duration = Duration::from_millis(500);
/// Long enough to join a download's rename and the end of its KDE job.
const FILES_BURST: Duration = Duration::from_secs(3);
/// Screen coordinates beyond this are nonsense, not a pointer.
const MAX_COORDINATE: f64 = 1_000_000.0;

/// A plausible global pointer position, rounded to whole logical pixels.
pub fn clean_point(x: f64, y: f64) -> Option<(f64, f64)> {
    (x.is_finite() && y.is_finite() && x.abs() <= MAX_COORDINATE && y.abs() <= MAX_COORDINATE)
        .then(|| (x.round(), y.round()))
}

struct Gaze {
    last: Mutex<Option<Instant>>,
}

impl Gaze {
    fn admit(&self, now: Instant) -> bool {
        let Ok(mut last) = self.last.lock() else {
            return false;
        };
        if last.is_some_and(|t| now.duration_since(t) < MIN_INTERVAL) {
            return false;
        }
        *last = Some(now);
        true
    }
}

#[zbus::interface(name = "local.hermes.Monolith.Companion")]
impl Gaze {
    /// The pointer moved to (`x`, `y`), global logical pixels. Rebroadcast as `Gaze`.
    async fn pointer(
        &self,
        #[zbus(signal_emitter)] emitter: SignalEmitter<'_>,
        x: f64,
        y: f64,
    ) -> zbus::fdo::Result<()> {
        if let Some((x, y)) = clean_point(x, y) {
            if self.admit(Instant::now()) {
                Self::gaze(&emitter, x, y)
                    .await
                    .map_err(|e| zbus::fdo::Error::Failed(e.to_string()))?;
            }
        }
        Ok(())
    }

    #[zbus(signal)]
    async fn gaze(emitter: &SignalEmitter<'_>, x: f64, y: f64) -> zbus::Result<()>;
}

/// Copy progress for the notch, on the same `/Companion` object.
struct Transfers {
    current: Arc<AtomicI32>,
}

#[zbus::interface(name = "local.hermes.Monolith.Transfers")]
impl Transfers {
    /// The value last sent with `CopyProgress` (-1 = no copy), for a notch that starts late.
    fn progress(&self) -> i32 {
        self.current.load(Ordering::Acquire)
    }

    /// -1 = no copy running, else 0..=100 in steps of 10.
    #[zbus(signal)]
    async fn copy_progress(emitter: &SignalEmitter<'_>, percent: i32) -> zbus::Result<()>;
}

/// Whether the autoclicker is clicking, on the same `/Companion` object.
struct ClickerBus {
    current: Arc<std::sync::atomic::AtomicBool>,
}

#[zbus::interface(name = "local.hermes.Monolith.Autoclicker")]
impl ClickerBus {
    fn clicking(&self) -> bool {
        self.current.load(Ordering::Acquire)
    }

    #[zbus(signal)]
    async fn clicking_changed(emitter: &SignalEmitter<'_>, clicking: bool) -> zbus::Result<()>;
}

/// Coalesces notification arrivals to at most one signal per 2 s.
#[derive(Default)]
pub struct NotifyCoalescer {
    last: Option<Instant>,
}

impl NotifyCoalescer {
    pub fn admit(&mut self, now: Instant) -> bool {
        if self
            .last
            .is_some_and(|t| now.saturating_duration_since(t) < NOTIFY_COALESCE)
        {
            return false;
        }
        self.last = Some(now);
        true
    }
}

/// True only on a closed (`Still`) → open (`Hover` / `Large`) edge not caused by a notification toast.
pub fn is_closed_to_open(prev: &IslandState, next: &IslandState) -> bool {
    prev.mode == IslandMode::Still
        && next.mode != IslandMode::Still
        && !matches!(next.hover_cause, Some(HoverCause::Notification { .. }))
}

/// Payload-free companion reaction cues on `/Companion`.
struct ReactionsBus;

#[zbus::interface(name = "local.hermes.Monolith.Reactions")]
impl ReactionsBus {
    #[zbus(signal)]
    async fn arrived(emitter: &SignalEmitter<'_>) -> zbus::Result<()>;

    #[zbus(signal)]
    async fn opened(emitter: &SignalEmitter<'_>) -> zbus::Result<()>;

    #[zbus(signal)]
    async fn reply_done(emitter: &SignalEmitter<'_>) -> zbus::Result<()>;

    #[zbus(signal)]
    async fn reply_failed(emitter: &SignalEmitter<'_>) -> zbus::Result<()>;

    #[zbus(signal)]
    async fn timer_done(emitter: &SignalEmitter<'_>) -> zbus::Result<()>;

    #[zbus(signal)]
    async fn event_soon(emitter: &SignalEmitter<'_>) -> zbus::Result<()>;

    #[zbus(signal)]
    async fn files_done(emitter: &SignalEmitter<'_>) -> zbus::Result<()>;
}

/// The cues of [`ReactionsBus`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Reaction {
    Arrived,
    Opened,
    ReplyDone,
    ReplyFailed,
    TimerDone,
    EventSoon,
    FilesDone,
}

impl Reaction {
    /// Sends the cue. A failure is only logged: a missed animation concerns nobody else.
    async fn emit(self, connection: &zbus::Connection) {
        let sent = async {
            let iface = connection
                .object_server()
                .interface::<_, ReactionsBus>(OBJECT_PATH)
                .await?;
            let emitter = iface.signal_emitter();
            match self {
                Self::Arrived => ReactionsBus::arrived(emitter).await,
                Self::Opened => ReactionsBus::opened(emitter).await,
                Self::ReplyDone => ReactionsBus::reply_done(emitter).await,
                Self::ReplyFailed => ReactionsBus::reply_failed(emitter).await,
                Self::TimerDone => ReactionsBus::timer_done(emitter).await,
                Self::EventSoon => ReactionsBus::event_soon(emitter).await,
                Self::FilesDone => ReactionsBus::files_done(emitter).await,
            }
        };
        if let Err(error) = sent.await {
            tracing::debug!(%error, reaction = ?self, "Reaction signal not sent");
        }
    }
}

/// Admits the first of a run of events; the run ends after `window` without one.
struct Burst {
    window: Duration,
    last: Option<Instant>,
}

impl Burst {
    fn new(window: Duration) -> Self {
        Self { window, last: None }
    }

    fn admit(&mut self, now: Instant) -> bool {
        let last = self.last.replace(now);
        last.is_none_or(|t| now.saturating_duration_since(t) >= self.window)
    }
}

/// Sends `reaction` for each new count that `admit` lets through.
async fn relay_count(
    connection: zbus::Connection,
    reaction: Reaction,
    mut count: watch::Receiver<u64>,
    mut admit: impl FnMut(Instant) -> bool,
) {
    while count.changed().await.is_ok() {
        if admit(Instant::now()) {
            reaction.emit(&connection).await;
        }
    }
}

async fn relay_opened(connection: zbus::Connection, mut state: watch::Receiver<IslandState>) {
    let mut prev = state.borrow_and_update().clone();
    while state.changed().await.is_ok() {
        let next = state.borrow_and_update().clone();
        let opened = is_closed_to_open(&prev, &next);
        prev = next;
        if opened {
            Reaction::Opened.emit(&connection).await;
        }
    }
}

/// Sleeps until the next event is five minutes away, and looks again when the agenda or the
/// clock changes. `calendar` holds the running calendar's agenda, or `None` while it is off.
async fn relay_event_soon(
    connection: zbus::Connection,
    mut calendar: watch::Receiver<Option<AgendaFeed>>,
    state: watch::Receiver<IslandState>,
) {
    let timer = match WallTimer::new() {
        Ok(timer) => timer,
        Err(error) => {
            tracing::warn!(%error, "Calendar cues unavailable");
            return;
        }
    };
    let mut soon = Soon::default();
    let mut agenda = calendar.borrow_and_update().clone();
    loop {
        let now_s = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs_f64();
        let current = agenda
            .as_mut()
            .and_then(|feed| feed.borrow_and_update().clone());
        // Checked after reading the agenda: `select!` may report an edit made after the calendar
        // was turned off before it reports the turning off.
        if calendar.has_changed().unwrap_or(false) {
            agenda = calendar.borrow_and_update().clone();
            continue;
        }
        let plan = current.map(|c| soon.plan(&c.agenda, now_s));
        if plan.is_some_and(|p| p.due) && !state.borrow().dnd {
            Reaction::EventSoon.emit(&connection).await;
        }
        let deadline = async {
            match plan.and_then(|p| p.next) {
                Some(at) => timer.until(at).await,
                None => pending().await,
            }
        };
        let edited = async {
            match &mut agenda {
                Some(feed) => feed.changed().await.is_ok(),
                None => pending().await,
            }
        };
        tokio::select! {
            changed = calendar.changed() => {
                if changed.is_err() {
                    return;
                }
                agenda = calendar.borrow_and_update().clone();
            }
            open = edited => {
                if !open {
                    agenda = None;
                }
            }
            reached = deadline => {
                if let Err(error) = reached {
                    tracing::warn!(%error, "Calendar cues stopped");
                    return;
                }
            }
        }
    }
}

async fn relay_clicking(
    connection: zbus::Connection,
    current: Arc<std::sync::atomic::AtomicBool>,
    mut running: watch::Receiver<bool>,
) {
    loop {
        let value = *running.borrow_and_update();
        if current.swap(value, Ordering::AcqRel) != value {
            let sent = async {
                let iface = connection
                    .object_server()
                    .interface::<_, ClickerBus>(OBJECT_PATH)
                    .await?;
                ClickerBus::clicking_changed(iface.signal_emitter(), value).await
            };
            if let Err(error) = sent.await {
                tracing::debug!(%error, "Autoclicker signal not sent");
            }
        }
        if running.changed().await.is_err() {
            break;
        }
    }
}

/// The drop shelf's entry point for the notch.
struct ShelfBus {
    store: Arc<crate::integrations::shelf::ShelfStore>,
}

#[zbus::interface(name = "local.hermes.Monolith.Shelf")]
impl ShelfBus {
    /// Parks the dropped `file://` URIs (validated; invalid ones are skipped). Returns how
    /// many were parked: 0 when none were valid or the shelf is off (`shelfEnabled`).
    async fn add(&self, uris: Vec<String>) -> u32 {
        let store = self.store.clone();
        tokio::task::spawn_blocking(move || store.add_uris(&uris))
            .await
            .unwrap_or(0)
    }
}

/// Relays the copy aggregate to the notch with the stepped cadence (event-driven: it wakes
/// for a new aggregate or for the end of a 3 s gap, never on a timer of its own).
async fn relay_progress(
    connection: zbus::Connection,
    current: Arc<AtomicI32>,
    mut aggregate: watch::Receiver<Option<u8>>,
) {
    use crate::integrations::jobs::core::{NotchSteps, Step};
    let mut steps = NotchSteps::default();
    loop {
        let now = Instant::now();
        let desired = *aggregate.borrow_and_update();
        let later = match steps.decide(desired, now) {
            Step::Send(value) => {
                current.store(value, Ordering::Release);
                let sent = async {
                    let iface = connection
                        .object_server()
                        .interface::<_, Transfers>(OBJECT_PATH)
                        .await?;
                    Transfers::copy_progress(iface.signal_emitter(), value).await
                };
                if let Err(error) = sent.await {
                    tracing::debug!(%error, "Copy progress signal not sent");
                }
                steps.sent(value, now);
                continue;
            }
            Step::Later(at) => Some(at),
            Step::Hold => None,
        };
        tokio::select! {
            changed = aggregate.changed() => if changed.is_err() { break },
            () = async {
                match later {
                    Some(at) => tokio::time::sleep_until(at.into()).await,
                    None => std::future::pending().await,
                }
            } => {},
        }
    }
}

/// The session-bus endpoint; dropping it releases the name.
pub struct CompanionBus {
    connection: zbus::Connection,
    copy_current: Arc<AtomicI32>,
    clicking: Arc<std::sync::atomic::AtomicBool>,
    relay: Mutex<Option<crate::runtime::JoinHandle<()>>>,
    clicker_relay: Mutex<Option<crate::runtime::JoinHandle<()>>>,
    reactions: Mutex<BTreeMap<Reaction, crate::runtime::JoinHandle<()>>>,
}

impl CompanionBus {
    /// `shelf`: serve `/Shelf` too (the drop shelf); `None` leaves it out.
    pub async fn start(shelf: Option<Arc<crate::integrations::shelf::ShelfStore>>) -> Result<Self> {
        Self::start_with(zbus::connection::Builder::session(), shelf).await
    }

    /// The same endpoint on an explicit bus (private-bus tests).
    pub async fn start_at(
        address: &str,
        shelf: Option<Arc<crate::integrations::shelf::ShelfStore>>,
    ) -> Result<Self> {
        Self::start_with(zbus::connection::Builder::address(address), shelf).await
    }

    async fn start_with(
        builder: zbus::connection::Builder<'_>,
        shelf: Option<Arc<crate::integrations::shelf::ShelfStore>>,
    ) -> Result<Self> {
        let copy_current = Arc::new(AtomicI32::new(-1));
        let clicking = Arc::new(std::sync::atomic::AtomicBool::new(false));
        let mut builder = builder
            .name(BUS_NAME)
            .serve_at(
                OBJECT_PATH,
                Gaze {
                    last: Mutex::new(None),
                },
            )
            .serve_at(
                OBJECT_PATH,
                Transfers {
                    current: copy_current.clone(),
                },
            )
            .serve_at(
                OBJECT_PATH,
                ClickerBus {
                    current: clicking.clone(),
                },
            )
            .serve_at(OBJECT_PATH, ReactionsBus)
            .serve_at(
                super::panel_socket::anchor_bus::OBJECT_PATH,
                super::panel_socket::anchor_bus::AnchorBus,
            );
        if let Some(store) = shelf {
            builder = builder.serve_at(SHELF_PATH, ShelfBus { store });
        }
        let build = builder.build();
        let connection = tokio::time::timeout(Duration::from_secs(3), build)
            .await
            .context("Companion D-Bus start timed out")??;
        Ok(Self {
            connection,
            copy_current,
            clicking,
            relay: Mutex::new(None),
            clicker_relay: Mutex::new(None),
            reactions: Mutex::default(),
        })
    }

    /// Starts relaying the copy aggregate as `CopyProgress` signals (once).
    pub fn relay_copy_progress(&self, aggregate: watch::Receiver<Option<u8>>) {
        let task = crate::runtime::spawn(relay_progress(
            self.connection.clone(),
            self.copy_current.clone(),
            aggregate,
        ));
        if let Ok(mut slot) = self.relay.lock() {
            if let Some(old) = slot.replace(task) {
                old.abort();
            }
        }
    }
}

impl CompanionBus {
    /// Starts relaying the autoclicker's running state as `ClickingChanged` (once).
    pub fn relay_clicking(&self, running: watch::Receiver<bool>) {
        let task = crate::runtime::spawn(relay_clicking(
            self.connection.clone(),
            self.clicking.clone(),
            running,
        ));
        if let Ok(mut slot) = self.clicker_relay.lock() {
            if let Some(old) = slot.replace(task) {
                old.abort();
            }
        }
    }

    /// Starts relaying new notification arrivals as payload-free `Arrived` signals (≤1 per 2 s).
    pub fn relay_notifications(&self, arrived: watch::Receiver<u64>) {
        let mut coalescer = NotifyCoalescer::default();
        self.relay_new(Reaction::Arrived, arrived, move |now| coalescer.admit(now));
    }

    /// Starts relaying closed→open state transitions as `Opened` signals.
    pub fn relay_opened(&self, state: watch::Receiver<IslandState>) {
        self.keep(
            Reaction::Opened,
            relay_opened(self.connection.clone(), state),
        );
    }

    /// Starts relaying ended Hermes turns as `ReplyDone` and `ReplyFailed`.
    pub fn relay_replies(
        &self,
        done: watch::Receiver<u64>,
        failed: watch::Receiver<u64>,
        state: watch::Receiver<IslandState>,
    ) {
        self.relay_burst(Reaction::ReplyDone, REPLY_BURST, done, state.clone());
        self.relay_burst(Reaction::ReplyFailed, REPLY_BURST, failed, state);
    }

    /// Starts relaying finished countdowns and Pomodoro phases as `TimerDone`.
    pub fn relay_timer_done(
        &self,
        done: watch::Receiver<u64>,
        state: watch::Receiver<IslandState>,
    ) {
        self.relay_burst(Reaction::TimerDone, TIMER_BURST, done, state);
    }

    /// Starts relaying finished copies, moves and downloads as `FilesDone`, one per burst.
    pub fn relay_files_done(
        &self,
        done: watch::Receiver<u64>,
        state: watch::Receiver<IslandState>,
    ) {
        self.relay_burst(Reaction::FilesDone, FILES_BURST, done, state);
    }

    /// Starts sending `EventSoon` five minutes before each timed event of the running calendar.
    pub fn relay_event_soon(
        &self,
        calendar: watch::Receiver<Option<AgendaFeed>>,
        state: watch::Receiver<IslandState>,
    ) {
        self.keep(
            Reaction::EventSoon,
            relay_event_soon(self.connection.clone(), calendar, state),
        );
    }

    /// One cue per burst, none under Do Not Disturb.
    fn relay_burst(
        &self,
        reaction: Reaction,
        window: Duration,
        count: watch::Receiver<u64>,
        state: watch::Receiver<IslandState>,
    ) {
        let mut burst = Burst::new(window);
        self.relay_new(reaction, count, move |now| {
            !state.borrow().dnd && burst.admit(now)
        });
    }

    /// Relays only what is counted from now on.
    fn relay_new(
        &self,
        reaction: Reaction,
        mut count: watch::Receiver<u64>,
        admit: impl FnMut(Instant) -> bool + Send + 'static,
    ) {
        count.mark_unchanged();
        self.keep(
            reaction,
            relay_count(self.connection.clone(), reaction, count, admit),
        );
    }

    /// Runs `relay` in place of an earlier one for the same cue.
    fn keep(&self, reaction: Reaction, relay: impl Future<Output = ()> + Send + 'static) {
        let task = crate::runtime::spawn(relay);
        if let Ok(mut tasks) = self.reactions.lock() {
            if let Some(old) = tasks.insert(reaction, task) {
                old.abort();
            }
        }
    }

    /// (Re)loads and starts the pointer script over this endpoint's bus connection.
    pub async fn load_script(&self) -> Result<()> {
        self.load_script_in(script_dir()?).await
    }

    /// [`load_script`](Self::load_script) with an explicit script directory (private-bus tests).
    pub async fn load_script_in(&self, dir: PathBuf) -> Result<()> {
        super::kwin_script::load_script(
            &self.connection,
            &dir,
            "companion-gaze.qml",
            SCRIPT_NAME,
            SCRIPT,
        )
        .await
    }

    /// Unloads only the island's own KWin script (`SCRIPT_NAME`); harmless when absent.
    pub async fn unload_script(&self) -> Result<()> {
        super::kwin_script::unload_script(&self.connection, SCRIPT_NAME).await
    }
}

impl Drop for CompanionBus {
    fn drop(&mut self) {
        for slot in [&self.relay, &self.clicker_relay] {
            if let Some(task) = slot.lock().ok().and_then(|mut t| t.take()) {
                task.abort();
            }
        }
        if let Ok(tasks) = self.reactions.lock() {
            tasks.values().for_each(|task| task.abort());
        }
    }
}

/// `$XDG_RUNTIME_DIR/monolith`, the private directory KWin reads the companion script from.
fn script_dir() -> Result<PathBuf> {
    let base = std::env::var_os("XDG_RUNTIME_DIR").context("XDG_RUNTIME_DIR is not set")?;
    Ok(PathBuf::from(base).join("monolith"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_plausible_points_are_rebroadcast() {
        assert_eq!(clean_point(3200.4, 11.6), Some((3200.0, 12.0)));
        assert_eq!(clean_point(-1920.0, 0.0), Some((-1920.0, 0.0)));
        assert_eq!(clean_point(f64::NAN, 1.0), None);
        assert_eq!(clean_point(1.0, f64::INFINITY), None);
        assert_eq!(clean_point(2e6, 1.0), None);
    }

    #[test]
    fn bursts_faster_than_kwin_sends_are_dropped() {
        let gaze = Gaze {
            last: Mutex::new(None),
        };
        let t = Instant::now();
        assert!(gaze.admit(t));
        assert!(!gaze.admit(t + Duration::from_millis(5)));
        assert!(gaze.admit(t + Duration::from_millis(33)));
    }

    #[test]
    fn script_is_throttled_event_driven_and_names_this_service() {
        assert!(SCRIPT.contains("onCursorPosChanged"));
        assert!(SCRIPT.contains("interval: 50"));
        assert!(
            !SCRIPT.contains("repeat: true"),
            "never a free-running poll"
        );
        assert!(
            SCRIPT.contains("fullScreen"),
            "silent while a fullscreen window has focus"
        );
        assert!(
            SCRIPT.contains("onFailed"),
            "backs off while the island is gone"
        );
        for name in [BUS_NAME, OBJECT_PATH, INTERFACE, "\"Pointer\""] {
            assert!(SCRIPT.contains(name), "script must call {name}");
        }
    }

    #[test]
    fn notification_coalescer_admits_at_most_once_per_two_seconds() {
        let mut coalescer = NotifyCoalescer::default();
        let t0 = Instant::now();
        assert!(coalescer.admit(t0));
        assert!(!coalescer.admit(t0 + Duration::from_millis(500)));
        assert!(!coalescer.admit(t0 + Duration::from_millis(1999)));
        assert!(coalescer.admit(t0 + Duration::from_secs(2)));
        assert!(!coalescer.admit(t0 + Duration::from_millis(2100)));
    }

    #[test]
    fn closed_to_open_edge_fires_only_on_transition_out_of_still() {
        use crate::contract::island::{IslandMode, IslandState, IslandView};
        let base = IslandState {
            rev: 1,
            mode: IslandMode::Still,
            view: IslandView::Terminal,
            hover_cause: None,
            dnd: false,
            unread: 0,
            terminal_started: false,
            game_mode: false,
            fullscreen: false,
        };
        let large = IslandState {
            mode: IslandMode::Large,
            ..base.clone()
        };
        let hover_pointer = IslandState {
            mode: IslandMode::Hover,
            hover_cause: Some(HoverCause::Pointer),
            ..base.clone()
        };
        let hover_notify = IslandState {
            mode: IslandMode::Hover,
            hover_cause: Some(HoverCause::Notification { id: "n1".into() }),
            ..base.clone()
        };
        assert!(is_closed_to_open(&base, &large));
        assert!(is_closed_to_open(&base, &hover_pointer));
        assert!(!is_closed_to_open(&base, &hover_notify));
        assert!(!is_closed_to_open(&hover_pointer, &large));
        assert!(!is_closed_to_open(&large, &large));
        assert!(!is_closed_to_open(&large, &base));
    }
}
