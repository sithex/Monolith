//! Which Hermes turns count as a reply (`integrations::agents::TurnWatch`): real log files in
//! a scratch Hermes home, and exact counts.
#![allow(clippy::unwrap_used)]
use monolith_core::integrations::agents::TurnWatch;
use serde_json::{json, Value};
use std::{
    fs::{self, OpenOptions},
    io::Write,
    path::PathBuf,
    time::{Duration, Instant},
};

struct Hermes(PathBuf);

impl Hermes {
    fn new(tag: &str) -> Self {
        let home = std::env::temp_dir().join(format!("hi-turns-{tag}-{}", std::process::id()));
        fs::create_dir_all(home.join("cache")).unwrap();
        Self(home)
    }

    fn with_metrics(tag: &str) -> Self {
        let hermes = Self::new(tag);
        fs::create_dir(hermes.metrics()).unwrap();
        hermes
    }

    fn metrics(&self) -> PathBuf {
        self.0.join("cache/habby-metrics")
    }

    fn write(&self, name: &str, text: &str) {
        OpenOptions::new()
            .create(true)
            .append(true)
            .open(self.metrics().join(name))
            .unwrap()
            .write_all(text.as_bytes())
            .unwrap();
    }

    fn log(&self, lines: &[Value]) {
        let text: String = lines.iter().map(|line| format!("{line}\n")).collect();
        self.write("events-7.jsonl", &text);
    }
}

impl Drop for Hermes {
    fn drop(&mut self) {
        let _clean = fs::remove_dir_all(&self.0);
    }
}

fn session(id: &str, platform: &str) -> Value {
    json!({"event": "session_start", "session_id": id, "platform": platform})
}
fn begin(id: &str) -> Value {
    json!({"event": "turn_start", "session_id": id})
}
fn end(id: &str) -> Value {
    json!({"event": "turn_end", "session_id": id, "completed": true, "interrupted": false, "failed": false})
}
fn failed(id: &str) -> Value {
    json!({"event": "turn_end", "session_id": id, "completed": false, "interrupted": false, "failed": true})
}

/// Waits for the counts, which only ever grow: one too many fails here or at the next call.
fn expect(turns: &TurnWatch, done: u64, failed: u64) {
    let counts = || (*turns.done().borrow(), *turns.failed().borrow());
    let limit = Instant::now() + Duration::from_secs(5);
    while counts() != (done, failed) && Instant::now() < limit {
        std::thread::sleep(Duration::from_millis(5));
    }
    assert_eq!(counts(), (done, failed), "(done, failed)");
}

#[test]
fn a_turn_ends_as_exactly_one_of_done_or_failed() {
    let hermes = Hermes::with_metrics("one");
    hermes.log(&[
        session("old", "tui"),
        begin("old"),
        end("old"),
        begin("old"),
    ]);
    let turns = TurnWatch::start(&hermes.0).unwrap();
    expect(&turns, 0, 0);
    // The turn that was open when the watch began still counts.
    hermes.log(&[end("old"), end("old")]);
    expect(&turns, 1, 0);
    hermes.log(&[begin("old"), failed("old"), end("old")]);
    expect(&turns, 1, 1);
    // Ended without an answer, but without an error flag either.
    let unfinished = json!({"event": "turn_end", "session_id": "old", "completed": false});
    hermes.log(&[begin("old"), unfinished]);
    expect(&turns, 1, 2);
}

#[test]
fn unattended_interrupted_and_unknown_turns_stay_silent() {
    let hermes = Hermes::with_metrics("not");
    let turns = TurnWatch::start(&hermes.0).unwrap();
    for platform in ["subagent", "cron", "oneshot", "batch", "webhook"] {
        let id = format!("{platform}-1");
        hermes.log(&[session(&id, platform), begin(&id), end(&id)]);
        hermes.log(&[begin(&id), failed(&id)]);
    }
    let interrupted = json!({
        "event": "turn_end", "session_id": "me", "completed": false, "interrupted": true
    });
    hermes.log(&[
        session("me", "cli"),
        // A child that says it runs in the terminal is still a child.
        json!({"event": "subagent_start", "session_id": "me", "child_session_id": "child"}),
        session("child", "cli"),
        begin("child"),
        end("child"),
        begin("me"),
        interrupted,
        // No platform anywhere.
        begin("stranger"),
        end("stranger"),
        // The turn that proves everything above was read.
        begin("me"),
        failed("me"),
    ]);
    expect(&turns, 0, 1);
}

#[test]
fn a_retried_error_and_a_compaction_are_part_of_their_turn() {
    let hermes = Hermes::with_metrics("retry");
    let turns = TurnWatch::start(&hermes.0).unwrap();
    hermes.log(&[
        session("a", "tui"),
        begin("a"),
        json!({"event": "api_error", "session_id": "a", "status_code": 529, "retryable": true}),
        json!({"event": "compaction_start", "session_id": "a"}),
        json!({"event": "session_continued", "session_id": "b", "continued_from": "a"}),
        end("a"),
        end("b"),
    ]);
    expect(&turns, 1, 0);
    hermes.log(&[begin("b"), failed("b")]);
    expect(&turns, 1, 1);
}

#[test]
fn a_resumed_session_takes_its_platform_from_the_snapshot() {
    let hermes = Hermes::with_metrics("resume");
    let turns = TurnWatch::start(&hermes.0).unwrap();
    let snapshot = json!({"sessions": {
        "mine": {"platform": "tui"}, "nightly": {"platform": "cron"}
    }});
    fs::write(
        hermes.metrics().join("snapshot-7.json"),
        snapshot.to_string(),
    )
    .unwrap();
    hermes.log(&[
        begin("nightly"),
        failed("nightly"),
        begin("mine"),
        end("mine"),
    ]);
    expect(&turns, 1, 0);
}

#[test]
fn a_late_folder_a_split_line_and_a_rotation_lose_nothing() {
    let hermes = Hermes::new("late");
    let turns = TurnWatch::start(&hermes.0).unwrap();
    fs::create_dir(hermes.metrics()).unwrap();
    hermes.log(&[session("a", "tui"), begin("a"), end("a")]);
    expect(&turns, 1, 0);

    let line = format!("{}\n", end("a"));
    let (head, tail) = line.split_at(20);
    hermes.log(&[begin("a")]);
    hermes.write("events-7.jsonl", head);
    std::thread::sleep(Duration::from_millis(50));
    expect(&turns, 1, 0);
    hermes.write("events-7.jsonl", tail);
    expect(&turns, 2, 0);

    hermes.log(&[begin("a"), end("a"), begin("a")]);
    let log = hermes.metrics().join("events-7.jsonl");
    fs::rename(&log, hermes.metrics().join("events-7.1.jsonl")).unwrap();
    hermes.log(&[failed("a")]);
    expect(&turns, 3, 1);
    // Another Hermes process has its own log.
    let other: String = [session("z", "cli"), begin("z"), end("z")]
        .iter()
        .map(|line| format!("{line}\n"))
        .collect();
    hermes.write("events-8.jsonl", &other);
    expect(&turns, 4, 1);
}

#[test]
fn a_home_without_a_cache_folder_is_an_error_not_a_panic() {
    let hermes = Hermes::new("none");
    assert!(TurnWatch::start(&hermes.0.join("missing")).is_err());
}
