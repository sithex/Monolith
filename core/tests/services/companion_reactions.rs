//! Companion reactions end-to-end on a private, scratch-only D-Bus bus:
//! `Arrived()` coalescing / backlog / replacement suppression, `Opened()` closed→open edges, and
//! the five desktop events from their real sources, silent under Do Not Disturb.
#![cfg(target_os = "linux")]
#![allow(clippy::unwrap_used, clippy::expect_used)]

use crate::{
    private_bus::{wait_until, PrivateBus},
    transfers_service::{Recorder, Server, View, VIEW},
};
use monolith_core::{
    contract::{
        apps::{AgendaRow, CalendarChanged, CalendarSource, TimerKind, TimerOp},
        island::{IslandMode, IslandView},
        settings::Settings,
    },
    error::IslandError,
    integrations::{
        agents::TurnWatch,
        apps::TimerHubSink,
        calendar::soon::{AgendaFeed, LEAD_S},
        downloads::DownloadsService,
        jobs::TransfersService,
        notifications::{hub::Hub, linux_monitor::next, NotificationInput, NotificationSource},
        plasma::companion::{CompanionBus, OBJECT_PATH, REACTIONS_INTERFACE},
        pulse::Pulse,
        timer::TimerService,
    },
    runtime::block_on,
    services::{autostart::Autostart, settings::SettingsService},
    state::{
        actor::{self, Handle, MonotonicClock, Sink, Snapshot},
        machine::{Clock, Effect, Intent},
    },
};
use std::{
    collections::HashMap,
    fs,
    io::Write,
    num::NonZeroUsize,
    path::Path,
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc,
    },
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tokio::sync::watch;
use zbus::{MessageStream, OwnedVariant, Variant};

const T: Duration = Duration::from_secs(5);

struct NoEffects;
impl Sink for NoEffects {
    fn apply(&mut self, _: &[Effect], _: &Snapshot) -> Result<(), IslandError> {
        Ok(())
    }
}

#[test]
fn notification_arrived_coalesces_and_skips_backlog_and_replacements() {
    let bus = PrivateBus::start("companion-notify");
    let address = bus.address();
    let root = bus.root.join("hub");
    std::fs::create_dir_all(&root).unwrap();
    let settings = Arc::new(SettingsService::new(
        root.clone(),
        Autostart::with_default_launcher(root.clone(), root.join("app"), true),
    ));
    let (handle, actor_task) = block_on(async {
        actor::spawn(
            Settings::default(),
            Arc::new(MonotonicClock::default()),
            NoEffects,
        )
    });
    let hub = Hub::new(handle.clone(), settings);

    // Startup backlog: notifications already ingested before CompanionBus attaches.
    hub.insert(NotificationInput::hermes("Backlog 1")).unwrap();
    hub.insert(NotificationInput::hermes("Backlog 2")).unwrap();

    let companion = block_on(CompanionBus::start_at(&address, None)).unwrap();
    let listener = block_on(zbus::connection::Builder::address(address.as_str()).build()).unwrap();
    let mut signals = block_on(MessageStream::for_match_rule(
        "type='signal',interface='local.hermes.Monolith.Reactions',member='Arrived'",
        &listener,
        NonZeroUsize::new(32),
    ))
    .unwrap();
    companion.relay_notifications(hub.arrived());

    // Give the relay task a chance to subscribe and verify backlog does NOT emit.
    block_on(async { tokio::time::sleep(Duration::from_millis(120)).await });
    let backlog = block_on(async {
        tokio::time::timeout(Duration::from_millis(150), next(&mut signals)).await
    });
    assert!(backlog.is_err(), "startup backlog must not emit Arrived()");

    // Replacement notification (`replaces_id != 0`) must not emit.
    let mut replaced = NotificationInput::hermes("Replacement");
    replaced.source = NotificationSource::System;
    replaced.server_id = Some(99);
    replaced.replaces_id = 10;
    hub.insert(replaced).unwrap();
    let repl_sig = block_on(async {
        tokio::time::timeout(Duration::from_millis(150), next(&mut signals)).await
    });
    assert!(
        repl_sig.is_err(),
        "replaced notification must not emit Arrived()"
    );

    // Burst of 3 new notifications within < 2 s -> exactly ONE payload-free Arrived() signal.
    hub.insert(NotificationInput::hermes("New 1")).unwrap();
    hub.insert(NotificationInput::hermes("New 2")).unwrap();
    hub.insert(NotificationInput::hermes("New 3")).unwrap();

    let first = block_on(async { tokio::time::timeout(T, next(&mut signals)).await })
        .unwrap()
        .unwrap()
        .unwrap();
    assert_eq!(first.header().path().map(|p| p.as_str()), Some(OBJECT_PATH));
    assert_eq!(
        first.header().interface().map(|i| i.as_str()),
        Some(REACTIONS_INTERFACE)
    );
    assert!(
        first.body().is_empty(),
        "Arrived() signal must carry no payload"
    );

    let extra = block_on(async {
        tokio::time::timeout(Duration::from_millis(250), next(&mut signals)).await
    });
    assert!(extra.is_err(), "burst within 2 s must coalesce to 1 signal");

    // After 2 s window expires, a subsequent new notification emits once more.
    block_on(async { tokio::time::sleep(Duration::from_millis(1850)).await });
    hub.insert(NotificationInput::hermes("New after window"))
        .unwrap();
    let second = block_on(async { tokio::time::timeout(T, next(&mut signals)).await })
        .unwrap()
        .unwrap()
        .unwrap();
    assert!(second.body().is_empty());

    drop(companion);
    handle.shutdown();
    let _ = block_on(actor_task);
}

#[test]
fn closed_to_open_edge_emits_opened_exactly_once() {
    let bus = PrivateBus::start("companion-opened");
    let address = bus.address();
    let (handle, actor_task) = block_on(async {
        actor::spawn(
            Settings::default(),
            Arc::new(MonotonicClock::default()),
            NoEffects,
        )
    });

    let companion = block_on(CompanionBus::start_at(&address, None)).unwrap();
    let listener = block_on(zbus::connection::Builder::address(address.as_str()).build()).unwrap();
    let mut signals = block_on(MessageStream::for_match_rule(
        "type='signal',interface='local.hermes.Monolith.Reactions',member='Opened'",
        &listener,
        NonZeroUsize::new(32),
    ))
    .unwrap();
    companion.relay_opened(handle.watch());
    block_on(async { tokio::time::sleep(Duration::from_millis(80)).await });

    // Still -> Large emits Opened() once.
    let snap = block_on(handle.dispatch(Intent::Pin)).unwrap();
    assert_eq!(snap.state.mode, IslandMode::Large);
    let first = block_on(async { tokio::time::timeout(T, next(&mut signals)).await })
        .unwrap()
        .unwrap()
        .unwrap();
    assert!(first.body().is_empty());

    // Actions while already open (view switch) and closing must not emit Opened().
    block_on(handle.dispatch(Intent::SelectView(IslandView::Music))).unwrap();
    block_on(handle.dispatch(Intent::Collapse)).unwrap();
    let extra = block_on(async {
        tokio::time::timeout(Duration::from_millis(150), next(&mut signals)).await
    });
    assert!(
        extra.is_err(),
        "no duplicate Opened() while already open or closing"
    );

    // Re-opening from Still emits Opened() once again.
    block_on(handle.dispatch(Intent::PanelPin)).unwrap();
    let second = block_on(async { tokio::time::timeout(T, next(&mut signals)).await })
        .unwrap()
        .unwrap()
        .unwrap();
    assert!(second.body().is_empty());

    drop(companion);
    handle.shutdown();
    let _ = block_on(actor_task);
}

/// The companion on its own bus, with a listener for every reaction.
struct Stage {
    companion: CompanionBus,
    cues: MessageStream,
    actor: Handle,
    bus: PrivateBus,
}

impl Stage {
    fn new(tag: &str) -> Self {
        let bus = PrivateBus::start(tag);
        let address = bus.address();
        let (actor, _) = block_on(async {
            actor::spawn(
                Settings::default(),
                Arc::new(MonotonicClock::default()),
                NoEffects,
            )
        });
        let companion = block_on(CompanionBus::start_at(&address, None)).unwrap();
        let listener =
            block_on(zbus::connection::Builder::address(address.as_str()).build()).unwrap();
        let cues = block_on(MessageStream::for_match_rule(
            "type='signal',interface='local.hermes.Monolith.Reactions'",
            &listener,
            NonZeroUsize::new(32),
        ))
        .unwrap();
        Self {
            companion,
            cues,
            actor,
            bus,
        }
    }

    /// The next cue, which must carry nothing but its name.
    fn cue(&mut self) -> String {
        let message = block_on(async { tokio::time::timeout(T, next(&mut self.cues)).await })
            .expect("a cue")
            .unwrap()
            .unwrap();
        assert!(message.body().is_empty(), "a cue has no payload");
        message.header().member().unwrap().to_string()
    }

    fn quiet(&mut self, why: &str) {
        self.quiet_for(Duration::from_millis(400), why);
    }

    fn quiet_for(&mut self, time: Duration, why: &str) {
        let cue = block_on(async { tokio::time::timeout(time, next(&mut self.cues)).await });
        assert!(cue.is_err(), "no cue: {why}");
    }

    fn do_not_disturb(&self, on: bool) {
        block_on(self.actor.dispatch(Intent::SetDnd(on))).unwrap();
    }
}

impl Drop for Stage {
    fn drop(&mut self) {
        self.actor.shutdown();
    }
}

#[test]
fn hermes_turns_cue_one_reply_done_or_failed() {
    let mut stage = Stage::new("companion-replies");
    let home = stage.bus.root.join("hermes");
    let metrics = home.join("cache/habby-metrics");
    fs::create_dir_all(&metrics).unwrap();
    let mut log = fs::File::create(metrics.join("events-7.jsonl")).unwrap();
    let start = r#"{"event":"turn_start","session_id":"s"}"#;
    let done = r#"{"event":"turn_end","session_id":"s","completed":true}"#;
    let failed = r#"{"event":"turn_end","session_id":"s","completed":false,"failed":true}"#;
    let stopped = r#"{"event":"turn_end","session_id":"s","completed":false,"interrupted":true}"#;
    let retried = r#"{"event":"api_error","session_id":"s","retryable":true}"#;
    let mut write = |lines: &[&str]| {
        log.write_all((lines.join("\n") + "\n").as_bytes()).unwrap();
    };
    write(&[
        r#"{"event":"session_start","session_id":"s","platform":"tui"}"#,
        start,
        done,
        r#"{"event":"session_start","session_id":"job","platform":"cron"}"#,
    ]);

    let turns = TurnWatch::start(&home).unwrap();
    stage
        .companion
        .relay_replies(turns.done(), turns.failed(), stage.actor.watch());
    stage.quiet("that turn ended before the relay attached");

    write(&[start, stopped]);
    write(&[
        r#"{"event":"turn_start","session_id":"job"}"#,
        r#"{"event":"turn_end","session_id":"job","completed":true}"#,
    ]);
    stage.quiet("interrupted and scheduled turns");

    write(&[start, retried, done]);
    assert_eq!(stage.cue(), "ReplyDone");
    write(&[start, done]);
    write(&[start, failed]);
    assert_eq!(stage.cue(), "ReplyFailed");
    stage.quiet("the second quick reply joins the first");

    stage.do_not_disturb(true);
    std::thread::sleep(Duration::from_millis(2100));
    write(&[start, done, start, failed]);
    stage.quiet("Do Not Disturb");
    stage.do_not_disturb(false);
    stage.quiet("missed cues are not replayed");
    write(&[start, done]);
    assert_eq!(stage.cue(), "ReplyDone");
}

struct FakeClock(AtomicU64);
impl Clock for FakeClock {
    fn now_ms(&self) -> u64 {
        self.0.load(Ordering::SeqCst)
    }
}

#[test]
fn each_finished_countdown_and_phase_cues_timer_done_once() {
    let mut stage = Stage::new("companion-timer");
    let root = stage.bus.root.clone();
    let settings = Arc::new(SettingsService::new(
        root.clone(),
        Autostart::with_default_launcher(root.clone(), root.join("app"), true),
    ));
    let clock = Arc::new(FakeClock(AtomicU64::new(0)));
    let finished = Pulse::default();
    let timer = TimerService::start(
        clock.clone(),
        Arc::new(TimerHubSink {
            hub: Hub::new(stage.actor.clone(), settings),
            actor: stage.actor.clone(),
            finished: finished.clone(),
            alarm: None,
        }),
    )
    .unwrap();
    let ask = |op: Option<TimerOp>| block_on(timer.request(op)).unwrap();
    let start = |kind| ask(Some(TimerOp::Start { kind }));
    let pass = |ms| {
        clock.0.fetch_add(ms, Ordering::SeqCst);
        ask(None)
    };
    ask(Some(TimerOp::SetCountdown { duration_ms: 1000 }));
    start(TimerKind::Countdown);
    assert_eq!(pass(1000).countdown_status, "finished");

    stage
        .companion
        .relay_timer_done(finished.watch(), stage.actor.watch());
    pass(10);
    stage.quiet("finished before the relay attached, and the snapshot still says so");

    for round in ["first", "second"] {
        start(TimerKind::Countdown);
        assert_eq!(pass(1000).countdown_status, "finished");
        assert_eq!(stage.cue(), "TimerDone", "{round} countdown");
        pass(10);
        stage.quiet_for(Duration::from_millis(600), "a repeated snapshot");
    }

    start(TimerKind::Countdown);
    ask(Some(TimerOp::Cancel {
        kind: TimerKind::Countdown,
    }));
    pass(5000);
    stage.quiet("a cancelled countdown");

    ask(Some(TimerOp::ConfigurePomodoro {
        focus_ms: 60_000,
        short_break_ms: 60_000,
        long_break_ms: 60_000,
        rounds: 2,
        auto_start: true,
    }));
    start(TimerKind::Pomodoro);
    for phase in ["shortBreak", "focus"] {
        assert_eq!(pass(60_000).phase, phase);
        assert_eq!(stage.cue(), "TimerDone", "then {phase}");
        stage.quiet_for(Duration::from_millis(600), "one cue per phase");
    }

    stage.do_not_disturb(true);
    assert_eq!(pass(60_000).phase, "longBreak");
    stage.quiet("Do Not Disturb");
    stage.do_not_disturb(false);
    stage.quiet("missed cues are not replayed");
    timer.shutdown().unwrap();
}

/// A KDE copy into `dir` from request to end, as Dolphin or a browser reports it.
fn run_job(client: &zbus::Connection, transfers: &TransfersService, dir: &Path, code: u32) {
    let hints: HashMap<&str, OwnedVariant> = HashMap::from([(
        "destUrl",
        OwnedVariant::try_from(Variant::from(format!("file://{}/film.mkv", dir.display())))
            .unwrap(),
    )]);
    block_on(client.call_method(
        Some("org.kde.JobViewServer"),
        "/JobViewServer",
        Some("org.kde.JobViewServerV2"),
        "requestView",
        &("org.kde.dolphin", 3i32, hints),
    ))
    .unwrap();
    wait_until("job seen", T, || {
        (!transfers.current().items.is_empty()).then_some(())
    });
    block_on(client.call_method(
        Some("org.kde.JobViewServer"),
        VIEW,
        Some("org.kde.JobViewV3"),
        "terminate",
        &(code, "", HashMap::<String, OwnedVariant>::new()),
    ))
    .unwrap();
    wait_until("job over", T, || {
        transfers.current().items.is_empty().then_some(())
    });
}

#[test]
fn finished_copies_and_downloads_cue_files_done_once_per_burst() {
    let mut stage = Stage::new("companion-files");
    let address = stage.bus.address();
    let connect = || zbus::connection::Builder::address(address.as_str());
    let _server = block_on(
        connect()
            .name("org.kde.JobViewServer")
            .serve_at("/JobViewServer", Server)
            .serve_at(VIEW, View::default())
            .build(),
    )
    .unwrap();
    let client = block_on(connect().build()).unwrap();
    let dir = stage.bus.root.join("downloads");
    fs::create_dir(&dir).unwrap();
    fs::write(dir.join("old.pdf"), b"old").unwrap();
    fs::write(dir.join("stale.part"), b"half").unwrap();

    let finished = Pulse::default();
    let opener = Arc::new(Recorder::default());
    let transfers = TransfersService::start(
        Some(address.clone()),
        true,
        opener.clone(),
        finished.clone(),
    );
    wait_until("job monitor", T, || {
        (transfers.current().detail == "monitoring").then_some(())
    });
    let downloads = DownloadsService::start(Some(dir.clone()), opener, finished.clone()).unwrap();
    wait_until("download watch", T, || {
        downloads.current().unwrap().available.then_some(())
    });
    stage
        .companion
        .relay_files_done(finished.watch(), stage.actor.watch());
    stage.quiet("files that were there at startup");

    run_job(&client, &transfers, &dir, 1);
    run_job(&client, &transfers, &dir, 111);
    fs::remove_file(dir.join("stale.part")).unwrap();
    fs::write(dir.join("two.crdownload"), b"half").unwrap();
    fs::rename(dir.join("old.pdf"), dir.join("renamed.pdf")).unwrap();
    stage.quiet("cancelled, failed, deleted, unfinished and renamed by hand");

    // A download that KDE also shows as a job.
    fs::rename(dir.join("two.crdownload"), dir.join("two.pdf")).unwrap();
    run_job(&client, &transfers, &dir, 0);
    assert_eq!(stage.cue(), "FilesDone");
    stage.quiet_for(Duration::from_millis(3100), "the job is the same download");

    for name in ["a", "b", "c"] {
        let partial = dir.join(format!("{name}.part"));
        fs::write(&partial, b"x").unwrap();
        fs::rename(partial, dir.join(format!("{name}.zip"))).unwrap();
    }
    assert_eq!(stage.cue(), "FilesDone");
    stage.quiet_for(Duration::from_millis(3100), "three files at once");

    run_job(&client, &transfers, &dir, 0);
    assert_eq!(stage.cue(), "FilesDone", "a copy alone");
    std::thread::sleep(Duration::from_millis(3100));
    stage.do_not_disturb(true);
    run_job(&client, &transfers, &dir, 0);
    stage.quiet("Do Not Disturb");
    stage.do_not_disturb(false);
    stage.quiet("missed cues are not replayed");
    downloads.shutdown().unwrap();
}

/// An event `ahead_s` from now.
fn event(uid: &str, ahead_s: f64) -> AgendaRow {
    let now_s = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_secs_f64();
    AgendaRow {
        uid: uid.into(),
        summary: "Dentist".into(),
        location: None,
        start_s: now_s + ahead_s,
        end_s: now_s + ahead_s + 3600.0,
        all_day: false,
        source: CalendarSource::Local,
        read_only: false,
    }
}

fn agenda(rows: &[AgendaRow]) -> Option<CalendarChanged> {
    Some(CalendarChanged {
        rev: 1,
        available: true,
        detail: String::new(),
        configured: true,
        stale: false,
        age_ms: None,
        updated_at: None,
        agenda: rows.to_vec(),
    })
}

#[test]
fn an_event_cues_event_soon_once_five_minutes_before_it_starts() {
    let mut stage = Stage::new("companion-calendar");
    let near = event("near", 200.0);
    let mut whole_day = event("holiday", 250.0);
    whole_day.all_day = true;
    let mut rows = vec![near, whole_day, event("running", -60.0)];
    let feed = watch::channel(agenda(&rows)).0;
    let calendar = watch::channel::<Option<AgendaFeed>>(Some(feed.subscribe())).0;
    stage
        .companion
        .relay_event_soon(calendar.subscribe(), stage.actor.watch());
    assert_eq!(stage.cue(), "EventSoon", "started inside the window");
    feed.send_replace(agenda(&rows));
    stage.quiet("the same agenda again, an all-day and a running event");

    // An edit brings the deadline forward: from an hour to under a second away.
    rows.push(event("later", LEAD_S + 3600.0));
    feed.send_replace(agenda(&rows));
    rows.push(event("edited", LEAD_S + 0.8));
    let begun = std::time::Instant::now();
    feed.send_replace(agenda(&rows));
    assert_eq!(stage.cue(), "EventSoon");
    assert!(begun.elapsed() >= Duration::from_millis(700), "not early");
    stage.quiet("once per event");

    // Removed before its deadline.
    rows.push(event("cancelled", LEAD_S + 0.6));
    feed.send_replace(agenda(&rows));
    rows.pop();
    feed.send_replace(agenda(&rows));
    stage.quiet_for(Duration::from_millis(900), "a cancelled event");

    stage.do_not_disturb(true);
    rows.push(event("silent", 100.0));
    feed.send_replace(agenda(&rows));
    stage.quiet("Do Not Disturb");
    stage.do_not_disturb(false);
    feed.send_replace(agenda(&rows));
    stage.quiet("missed cues are not replayed");

    // The calendar is turned off, then on again with a new service behind it.
    calendar.send_replace(None);
    rows.push(event("while off", 100.0));
    feed.send_replace(agenda(&rows));
    stage.quiet("the calendar is off");
    let again = watch::channel(agenda(&rows)).0;
    calendar.send_replace(Some(again.subscribe()));
    assert_eq!(stage.cue(), "EventSoon");
    drop(again);
    stage.quiet("only the event it had not told yet");
}
