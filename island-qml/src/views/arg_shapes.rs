#![allow(clippy::unwrap_used, clippy::expect_used)]
//! Command-argument shapes the P6 QML views send, run against the REAL shared commands (AppHost, not fixtures).
//! A shape the shared code cannot deserialize fails with "Invalid argument" / "Missing required argument";
//! any other outcome (service unavailable, unknown id, ...) means the arguments were accepted.
//! A second test scans the QML sources so a new command call cannot appear without a shape here.
use crate::core::{
    error::{ErrorCode, IslandError},
    services::ServiceConfig,
};
use crate::{commands, events::EventBus, host::AppHost};
use serde_json::{json, Value};
use std::{fs, path::PathBuf, sync::Arc};

/// (command, args) exactly as the views build them. Keep in sync with qml/views/*.qml.
fn shapes() -> Vec<(&'static str, Value)> {
    let op = |o: Value| json!({ "op": o });
    let cfg = json!({
        "intervalMs": 100, "jitterPercent": 0, "target": "mouse", "button": "left", "key": "", "kind": "single",
        "pressMs": 10, "mode": "toggle", "burstCount": 1, "clickLimit": 0, "timeLimitS": 0, "startDelayS": 0,
        "hotkey": "", "stopHotkey": ""
    });
    vec![
        // Timer
        (
            "timer_command",
            op(json!({ "type": "setCountdown", "durationMs": 300000 })),
        ),
        (
            "timer_command",
            op(json!({ "type": "start", "kind": "countdown" })),
        ),
        (
            "timer_command",
            op(json!({ "type": "pause", "kind": "stopwatch" })),
        ),
        (
            "timer_command",
            op(json!({ "type": "resume", "kind": "countdown" })),
        ),
        (
            "timer_command",
            op(json!({ "type": "cancel", "kind": "countdown" })),
        ),
        ("timer_command", op(json!({ "type": "lap" }))),
        // Scratchpad
        ("scratchpad_get", json!({})),
        (
            "scratchpad_command",
            op(json!({ "type": "create", "id": "n1" })),
        ),
        (
            "scratchpad_command",
            op(json!({ "type": "edit", "id": "n1", "body": "hello" })),
        ),
        (
            "scratchpad_command",
            op(json!({ "type": "pin", "id": "n1", "pinned": true })),
        ),
        (
            "scratchpad_command",
            op(json!({ "type": "delete", "id": "n1" })),
        ),
        // Clipboard
        ("clipboard_list", json!({ "query": null, "limit": 100 })),
        ("clipboard_list", json!({ "query": "abc", "limit": 100 })),
        ("clipboard_copy", json!({ "id": "x" })),
        // Command palette: upcoming 30 days (CalendarView sends the same query shape).
        (
            "calendar_get",
            json!({ "query": { "startS": 1775000000, "endS": 1777592000, "localOffsetS": -18000 } }),
        ),
        ("calendar_set_subscription", json!({ "url": null })),
        (
            "settings_patch",
            json!({ "patch": { "calendarSetupSkipped": true } }),
        ),
        ("clipboard_pin", json!({ "id": "x", "pinned": true })),
        ("clipboard_delete", json!({ "id": "x" })),
        ("clipboard_set_paused", json!({ "paused": true })),
        (
            "island_dispatch",
            json!({ "intent": { "type": "selectView", "view": "settings" } }),
        ),
        // Launcher
        (
            "settings_patch",
            json!({ "patch": { "lyricsEnabled": true } }),
        ),
        ("launcher_command", op(json!({ "type": "begin" }))),
        (
            "launcher_command",
            op(json!({ "type": "move", "id": "music", "to": 2 })),
        ),
        (
            "launcher_command",
            op(json!({ "type": "disable", "id": "music" })),
        ),
        (
            "launcher_command",
            op(json!({ "type": "enable", "id": "music" })),
        ),
        ("launcher_command", op(json!({ "type": "cancel" }))),
        ("launcher_command", op(json!({ "type": "commit" }))),
        // Mixer / brightness
        (
            "mixer_command",
            op(json!({ "type": "sinkVolume", "name": "s", "percent": 40 })),
        ),
        (
            "mixer_command",
            op(json!({ "type": "sinkMute", "name": "s", "muted": true })),
        ),
        (
            "mixer_command",
            op(json!({ "type": "streamVolume", "index": 3, "percent": 40 })),
        ),
        (
            "mixer_command",
            op(json!({ "type": "streamMute", "index": 3, "muted": true })),
        ),
        (
            "mixer_command",
            op(json!({ "type": "defaultSink", "name": "s" })),
        ),
        (
            "brightness_command",
            op(json!({ "type": "drag", "name": "d", "percent": 50 })),
        ),
        (
            "brightness_command",
            op(json!({ "type": "release", "name": "d" })),
        ),
        // Downloads / shelf
        ("downloads_open", json!({ "name": "a.txt", "op": "open" })),
        ("downloads_open", json!({ "name": "a.txt", "op": "reveal" })),
        ("transfer_reveal", json!({ "id": "/org/kde/job/1" })),
        (
            "shelf_command",
            op(json!({ "type": "open", "id": "file:///a" })),
        ),
        (
            "shelf_command",
            op(json!({ "type": "reveal", "id": "file:///a" })),
        ),
        (
            "shelf_command",
            op(json!({ "type": "remove", "id": "file:///a" })),
        ),
        ("shelf_command", op(json!({ "type": "clear" }))),
        ("terminal_copy", json!({ "text": "/tmp/a" })),
        // Controls
        ("toggles_command", op(json!({ "type": "dnd", "on": true }))),
        (
            "toggles_command",
            op(json!({ "type": "micMute", "muted": true })),
        ),
        ("toggles_command", op(json!({ "type": "cycleProfile" }))),
        (
            "tiles_command",
            op(json!({ "type": "keepAwake", "on": true, "durationMs": 1800000 })),
        ),
        (
            "tiles_command",
            op(json!({ "type": "keepAwake", "on": true, "durationMs": null })),
        ),
        (
            "tiles_command",
            op(json!({ "type": "keepAwake", "on": false, "durationMs": null })),
        ),
        (
            "tiles_command",
            op(json!({ "type": "output", "name": "s" })),
        ),
        ("tiles_command", op(json!({ "type": "voice", "name": "v" }))),
        // Autoclicker
        (
            "autoclicker_command",
            op(json!({ "type": "configure", "config": cfg })),
        ),
        (
            "autoclicker_command",
            op(json!({ "type": "arm", "armed": false })),
        ),
        ("autoclicker_command", op(json!({ "type": "start" }))),
        ("autoclicker_command", op(json!({ "type": "stop" }))),
        ("autoclicker_command", op(json!({ "type": "resetStats" }))),
        // Command palette
        ("palette_usage_record", json!({ "id": "open:music" })),
        // Music, notifications, approvals
        ("media_control", json!({ "cmd": { "type": "playPause" } })),
        ("media_control", json!({ "cmd": { "type": "previous" } })),
        ("media_control", json!({ "cmd": { "type": "next" } })),
        ("media_set_visible", json!({ "visible": true })),
        ("notifications_list", json!({})),
        ("notifications_dismiss", json!({ "id": "n1" })),
        ("notifications_clear", json!({})),
        (
            "approval_answer",
            json!({ "answer": { "promptId": "p", "choice": "once" } }),
        ),
        // Startup reads
        ("island_bootstrap", json!({})),
        ("settings_get", json!({})),
        ("launcher_get", json!({})),
        ("approval_get", json!({})),
        ("notification_popup", op(json!({ "type": "list" }))),
    ]
}

/// The decoder the real command uses, for the commands that need an audio server to answer.
/// `None`: run the command itself.
fn decode_audio(cmd: &str, args: &Value) -> Option<Result<(), IslandError>> {
    let audio_tile = matches!(args["op"]["type"].as_str(), Some("output") | None);
    match cmd {
        "mixer_command" => Some(commands::mixer_op(args).map(drop)),
        "tiles_command" if audio_tile => Some(commands::tiles_op(args).map(drop)),
        _ => None,
    }
}

fn malformed_audio() -> Vec<(&'static str, Value)> {
    let mut cases = Vec::new();
    for cmd in ["mixer_command", "tiles_command"] {
        cases.extend([
            (cmd, json!({})),
            (cmd, json!([])),
            (cmd, json!({ "op": null })),
            (cmd, json!({ "op": ["output"] })),
            (cmd, json!({ "op": {} })),
        ]);
    }
    cases.extend([
        ("mixer_command", json!({ "op": { "type": "nope" } })),
        (
            "mixer_command",
            json!({ "op": { "type": "sinkVolume", "name": "s" } }),
        ),
        (
            "mixer_command",
            json!({ "op": { "type": "streamVolume", "index": -1, "percent": 40 } }),
        ),
        (
            "mixer_command",
            json!({ "op": { "type": "streamMute", "index": 3, "muted": "yes" } }),
        ),
        ("tiles_command", json!({ "op": { "type": "output" } })),
        (
            "tiles_command",
            json!({ "op": { "type": "output", "name": 3 } }),
        ),
    ]);
    cases
}

fn rejects_arguments(err: &IslandError) -> bool {
    err.code == ErrorCode::Invalid
        && [
            "Invalid argument",
            "Missing required argument",
            "Command arguments",
            "Unknown command",
        ]
        .iter()
        .any(|prefix| err.message.starts_with(prefix))
}

fn scratch(tag: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("mq-{tag}-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    dir
}

#[test]
fn view_command_args_deserialize_in_the_shared_commands() {
    let dir = scratch("p6-args");
    let repo_root = dir.join("repo");
    let home = dir.join("home");
    let data_dir = dir.join("data");
    let config_dir = dir.join("config");
    let runtime_dir = dir.join("run");
    for d in [&data_dir, &config_dir, &runtime_dir, &home] {
        fs::create_dir_all(d).unwrap();
    }
    fs::create_dir_all(repo_root.join("island")).unwrap();
    let launcher = home.join(".hermes/hermes-agent/.hermes/bin/hermes");
    fs::create_dir_all(launcher.parent().unwrap()).unwrap();
    fs::write(launcher, "exec /usr/bin/python3\n").unwrap();

    let cfg = ServiceConfig {
        repo_root,
        data_dir: data_dir.clone(),
        config_dir: config_dir.clone(),
        home,
        overlay: false,
        test_instance: true,
        fixture_pty: true,
        ui: crate::core::contract::island::UiKind::Island,
        test_hooks: false,
    };
    let paths = crate::core::paths::Paths {
        data_dir: data_dir.clone(),
        config_dir,
        runtime_dir: runtime_dir.clone(),
        status: data_dir.join("status.json"),
        panel_sock: runtime_dir.join("panel.sock"),
        ingest_sock: runtime_dir.join("ingest.sock"),
        lock: runtime_dir.join("island.lock"),
    };
    let host = AppHost::start(
        paths,
        &cfg,
        None,
        EventBus::new(),
        Arc::new(|_| Ok(())),
        Arc::new(|| {}),
    )
    .unwrap();

    let mut rejected = Vec::new();
    crate::core::runtime::block_on(async {
        for (cmd, args) in shapes() {
            // Accepted audio commands wait out an audio server timeout each: decode those only.
            let result = match decode_audio(cmd, &args) {
                Some(decoded) => decoded,
                None => host.invoke_json(cmd, &args.to_string()).await.map(drop),
            };
            if let Err(err) = result {
                if rejects_arguments(&err) {
                    rejected.push(format!("{cmd} {args}: {}", err.message));
                }
            }
        }
        // The real route still reaches the same decoders: a malformed command stops there.
        for (cmd, args) in malformed_audio() {
            let direct = decode_audio(cmd, &args)
                .expect("an audio command")
                .expect_err("malformed arguments must not decode");
            assert!(rejects_arguments(&direct), "{cmd} {args}: {direct:?}");
            let invoked = host
                .invoke_json(cmd, &args.to_string())
                .await
                .expect_err("malformed arguments must be refused");
            assert_eq!(invoked.code, direct.code, "{cmd} {args}");
            assert_eq!(invoked.message, direct.message, "{cmd} {args}");
        }
    });
    host.shutdown();
    let _ = fs::remove_dir_all(&dir);
    assert!(
        rejected.is_empty(),
        "shared commands rejected the QML argument shapes:\n{}",
        rejected.join("\n")
    );
}

#[test]
fn every_command_called_from_the_views_has_a_shape() {
    let known: std::collections::BTreeSet<&str> = shapes().into_iter().map(|(c, _)| c).collect();
    let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("qml/views");
    let mut missing = Vec::new();
    for entry in fs::read_dir(dir).unwrap() {
        let path = entry.unwrap().path();
        if path.extension().and_then(|e| e.to_str()) != Some("qml") {
            continue;
        }
        let text = fs::read_to_string(&path).unwrap();
        // `.call("name"`, `applyOp("name"`, `.op("name"` : the first string literal argument.
        for marker in [".call(\"", "applyOp(\"", ".op(\"", "call(\""] {
            let mut rest = text.as_str();
            while let Some(i) = rest.find(marker) {
                let after = &rest[i + marker.len()..];
                let name: String = after.chars().take_while(|c| *c != '"').collect();
                if !known.contains(name.as_str()) {
                    missing.push(format!(
                        "{}: {name}",
                        path.file_name().unwrap().to_string_lossy()
                    ));
                }
                rest = after;
            }
        }
    }
    missing.sort();
    missing.dedup();
    assert!(
        missing.is_empty(),
        "views call commands without an argument-shape test: {missing:?}"
    );
}
