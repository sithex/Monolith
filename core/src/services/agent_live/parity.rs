//! Synthetic replay across the same Rust shaper and Node-loaded QML model used at runtime.
#![allow(clippy::unwrap_used)]

use super::{model, select, AgentLiveService};
use crate::contract::agent_live::{AgentLiveRaw, AgentLiveRequest, AgentLiveView};
use serde_json::{json, Value};
use std::{
    io::{self, Write},
    path::Path,
    process::{Command, Stdio},
};

fn fixture(mode: &str) -> Command {
    let mut node = Command::new("node");
    node.arg(
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../island-qml/probe/p8live/agent-live-fixture.mjs"),
    )
    .arg(mode)
    .env("TZ", "UTC")
    // terminal::tests sets NODE_OPTIONS=--max-old-space-size=1 process-wide to prove the pty
    // scrubs it; a parallel test run would hand that 1 MB heap cap to this Node and crash it.
    .env_remove("NODE_OPTIONS");
    node
}

type Tick<T> = (String, String, Vec<T>);

fn replay(input_mode: &str) -> Vec<Tick<AgentLiveView>> {
    let inputs = fixture(input_mode).output().unwrap();
    assert!(
        inputs.status.success(),
        "{}",
        String::from_utf8_lossy(&inputs.stderr)
    );
    let inputs: Vec<Tick<AgentLiveRaw>> = serde_json::from_slice(&inputs.stdout).unwrap();
    let mut log = model::LogState::default();
    let mut asked = None;
    inputs
        .into_iter()
        .map(|(name, page, requests)| {
            let replies: Vec<_> = requests
                .into_iter()
                .map(|raw| {
                    log.feed_in_zone(&raw.log.lines, &jiff::tz::TimeZone::UTC);
                    let shaped = select::shape(raw, asked.as_deref(), None, &log);
                    asked.clone_from(&shaped.session_id);
                    shaped
                })
                .collect();
            (name, page, replies)
        })
        .collect()
}

fn run_replay(mode: &str) {
    let replies = replay("inputs");
    let input = if mode == "benchmark-compact" {
        let stress = replay("inputs-stress");
        json!({ "replies": replies, "stress": stress[0].2[0] })
    } else {
        serde_json::to_value(&replies).unwrap()
    };
    let mut node = fixture(mode)
        .stdin(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    let mut stdin = node.stdin.take().unwrap();
    // Write from a thread so a Node failure surfaces as its exit status and stderr, not a broken pipe.
    let writer = std::thread::spawn(move || serde_json::to_writer(&mut stdin, &input));
    let out = node.wait_with_output().unwrap();
    let written = writer.join().unwrap();
    assert!(
        out.status.success() && written.is_ok(),
        "Node {mode} failed: {:?}, stdin write {:?}\n{}",
        out.status,
        written.err(),
        String::from_utf8_lossy(&out.stderr)
    );
}

#[test]
fn compact_replies_match_every_pre_port_view() {
    run_replay("compare");
}

#[test]
#[ignore = "manual Node shaping benchmark"]
fn benchmark_compact_replies() {
    run_replay("benchmark-compact");
}

#[test]
#[ignore = "stdin/stdout adapter for the existing Node model assertions"]
fn model_probe() {
    let request: Value = serde_json::from_reader(io::stdin()).unwrap();
    let input = &request["input"];
    let reply = match request["op"].as_str().unwrap() {
        "parse" => model::probe_parse(input.as_str().unwrap()),
        "state" => model::probe_state(input.clone()),
        "snapshot" => super::normalize::snapshot(input),
        "plan" => json!(super::normalize::plan(input)),
        "entries" => select::probe_entries(input),
        "resolve" => select::probe_resolve(input),
        "shape" => json!(select::shape(
            serde_json::from_value(input.clone()).unwrap(),
            None,
            None,
            &model::LogState::default(),
        )),
        op => panic!("unknown model test operation {op}"),
    };
    let mut out = io::stdout().lock();
    writeln!(out, "AGENT_LIVE_PROBE:{reply}").unwrap();
}

#[test]
fn compact_poll_consumes_disk_cursors_once_and_preserves_rotation_order() {
    use std::{fs, io::Write};

    let home = crate::services::scratch("agent-live-view");
    let logs = home.join("logs");
    let log = logs.join("agent.log");
    let runtime = home.join("runtime");
    fs::create_dir_all(&logs).unwrap();
    fs::create_dir_all(&runtime).unwrap();
    fs::write(
        runtime.join("active_sessions.json"),
        json!({
            "entries": [{
                "session_id": "test", "surface": "tui",
                "pid": std::process::id(),
            }],
        })
        .to_string(),
    )
    .unwrap();
    let call = |n| {
        format!("2026-11-04 12:00:00,000 INFO [test] agent.conversation_loop: API call #{n}: model=m provider=p in=1 out=1 total=2 latency=1.0s\n")
    };
    let db_path = home.join("state.db");
    super::db::tests::make_db(&db_path)
        .execute("INSERT INTO sessions (id, title, started_at, api_call_count) VALUES ('test', 'Synthetic', 1, 7)", [])
        .unwrap();
    let db_contents = fs::read(&db_path).unwrap();

    fs::write(&log, call(1)).unwrap();
    let service = AgentLiveService::new(home.clone(), &home.join("not-used"));
    let poll = |cursor| {
        service.view(
            AgentLiveRequest {
                session_id: Some("test".into()),
                log_cursor: cursor,
                history: false,
                pinned: None,
            },
            Some(std::process::id()),
        )
    };
    let first = poll(None);
    assert_eq!(first.db.unwrap().live.unwrap().calls, 7.0);
    let first_cursor = first.log_cursor;
    fs::OpenOptions::new()
        .append(true)
        .open(&log)
        .unwrap()
        .write_all(call(2).as_bytes())
        .unwrap();
    let second = poll(Some(first_cursor.clone()));
    assert_eq!(
        second.log_sessions["test"]["calls"]
            .as_array()
            .unwrap()
            .len(),
        2
    );
    fs::rename(&log, logs.join("agent.log.1")).unwrap();
    fs::OpenOptions::new()
        .append(true)
        .open(logs.join("agent.log.1"))
        .unwrap()
        .write_all(call(3).as_bytes())
        .unwrap();
    fs::write(&log, call(4)).unwrap();
    let rotated = poll(Some(first_cursor));
    let calls = |r: &AgentLiveView| {
        r.log_sessions["test"]["calls"]
            .as_array()
            .unwrap()
            .iter()
            .map(|c| c["n"].as_f64().unwrap() as u32)
            .collect::<Vec<_>>()
    };
    assert_eq!(calls(&rotated), [1, 2, 3, 4]);
    fs::remove_file(&log).unwrap();
    let missing = poll(Some(rotated.log_cursor.clone()));
    assert_eq!(missing.log_cursor, rotated.log_cursor);
    assert_eq!(missing.log_error.as_deref(), Some("agent.log not found"));
    assert_eq!(calls(&missing), [1, 2, 3, 4]);
    fs::write(&log, call(5)).unwrap();
    assert_eq!(calls(&poll(None)), [5]);
    assert_eq!(fs::read(&db_path).unwrap(), db_contents);
    fs::remove_dir_all(home).unwrap();
}
