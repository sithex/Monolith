use crate::core::{
    cli::TEST_ENV,
    contract::{
        ai::{AiProvider, VoiceOp},
        approvals::ApprovalChanged,
        apps::{
            AutoclickerChanged, AutoclickerConfig, CalendarChanged, ClickButton, ClickKind,
            ClickTarget, DownloadsChanged, ScratchpadChanged, ShelfChanged, TimerChanged,
            TransfersChanged, TriggerMode,
        },
        clipboard::{
            ClipKind, ClipSummary, ClipboardAdded, ClipboardStatus, ClipboardStatusChanged,
        },
        controls::{
            AgentsChanged, BrightnessChanged, MixerChanged, TogglesChanged, UpdateManager,
            UpdatesBackend, UpdatesChanged,
        },
        events::{
            AnchorKind, AnchorSignal, CueKind, IslandCue, IslandStateChanged, PaletteChanged,
            PowerChanged, SettingsChanged, WeatherChanged,
        },
        frontend::{Appearance, VisualChanged},
        island::{IslandMode, IslandState, IslandView, UiKind},
        modules::Registry,
        notify::{
            CloseReason, IslandNotification, NotificationClosed, NotificationReceived,
            NotificationSnapshot, NotificationSource, Urgency,
        },
        palette::{EffectiveNotchColors, Palette},
        settings::{Settings, SettingsPatch, TempUnit, SETTINGS_KEYS},
        system::{
            BluetoothChanged, EqualizerChanged, LyricsChanged, LyricsStatus, MediaChanged,
            PowerState, ServiceStatus, WeatherState,
        },
        tiles::{KeepAwakeTile, NetworkTile, OutputTile, TailscaleTile, TilesChanged, VoiceTile},
        workspace::{LauncherChanged, LayoutChanged, LayoutModel, LayoutPreset},
    },
    error::ErrorCode,
    integrations::{
        clipboard::{ClipOutlet, Clipboard},
        notifications::{
            hub::{HubOutlet, Notifications, Outbound},
            popups::NotificationPopups,
            NotificationInput,
        },
        pump::RestartPolicy,
    },
    services::{
        approvals::ApprovalService,
        desktop_apps,
        frontend::VisualService,
        terminal::{Terminal, TerminalConfig},
        workspace::WorkspaceService,
        ServiceConfig, Services,
    },
    singleton::InstanceGuard,
    state::{
        actor::{self, MonotonicClock, Sink, Snapshot},
        machine::{Effect, Intent},
    },
};
use crate::{
    events::{EventBus, CONTRACT_COMMANDS, CONTRACT_EVENTS},
    host::AppHost,
    paths::LaunchOptions,
};
use serde_json::{json, Value};
use std::{
    collections::BTreeSet,
    fs,
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
};

#[path = "../../core/tests/helpers/isolated_env.rs"]
mod isolated_env;

fn scratch_dir(tag: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!(
        "mq-{tag}-{}-{}",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0)
    ));
    fs::create_dir_all(&dir).unwrap();
    dir
}

struct ScratchCleanup(PathBuf);
impl Drop for ScratchCleanup {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn setup_palette_fixture(repo_root: &Path, home: &Path) {
    fs::create_dir_all(repo_root.join("island")).unwrap();
    let launcher = home.join(".hermes/hermes-agent/.hermes/bin/hermes");
    fs::create_dir_all(launcher.parent().unwrap()).unwrap();
    fs::write(launcher, "exec /usr/bin/python3\n").unwrap();
    fs::write(
        repo_root.join("island/palette.py"),
        "print('{\"name\":\"fixture\",\"background\":\"#111111\",\"accent\":\"#91c99b\",\"text\":\"#dddddd\",\"primary\":\"#eeeeee\",\"dim\":\"#999999\",\"border\":\"#444444\",\"surface\":\"#222222\",\"error\":\"#ff8888\"}')",
    )
    .unwrap();
}

struct NoopSink;
impl Sink for NoopSink {
    fn apply(&mut self, _: &[Effect], _: &Snapshot) -> Result<(), crate::core::error::IslandError> {
        Ok(())
    }
}

#[test]
fn core_services_settings_and_actor_work_without_tauri() {
    let dir = scratch_dir("services");
    let _cleanup = ScratchCleanup(dir.clone());
    let cfg = ServiceConfig {
        repo_root: dir.join("repo"),
        data_dir: dir.join("data"),
        config_dir: dir.join("config"),
        home: dir.join("home"),
        overlay: true,
        test_instance: true,
        fixture_pty: false,
        ui: UiKind::Island,
        test_hooks: false,
    };
    fs::create_dir_all(&cfg.config_dir).unwrap();
    fs::create_dir_all(&cfg.data_dir).unwrap();

    let services = Services::new(&cfg);
    let initial = services.settings.get().unwrap();
    assert_eq!(initial.hover_delay, Settings::default().hover_delay);

    let patched = services
        .settings
        .patch(&SettingsPatch {
            hover_delay: Some(320.0),
            ..Default::default()
        })
        .unwrap();
    assert_eq!(patched.hover_delay, 320.0);
    assert_eq!(services.settings.get().unwrap().hover_delay, 320.0);

    let bad_autostart = services
        .settings
        .patch(&SettingsPatch {
            autostart: Some(true),
            ..Default::default()
        })
        .unwrap_err();
    assert_eq!(bad_autostart.code, ErrorCode::Unsupported);

    let visual = VisualService::new(cfg.config_dir.clone()).unwrap();
    assert!(visual.appearance().is_some());
    let workspace = WorkspaceService::new(cfg.config_dir.clone(), Registry::defaults()).unwrap();
    assert!(!workspace.layout_get().unwrap().layout.buttons.is_empty());

    assert!(desktop_apps::valid_desktop_id("org.kde.konsole"));
    assert!(!desktop_apps::valid_desktop_id("../escape"));
    let _ = desktop_apps::list();

    let (handle, task) = crate::core::runtime::block_on(async {
        let (handle, task) = actor::spawn(
            patched.clone(),
            Arc::new(MonotonicClock::default()),
            NoopSink,
        );
        let snap = handle.dispatch(Intent::Pin).await.unwrap();
        assert_eq!(snap.state.mode, IslandMode::Large);
        (handle, task)
    });

    struct TestHubOutlet(Arc<Mutex<Vec<String>>>);
    impl HubOutlet for TestHubOutlet {
        fn send(&self, event: Outbound) -> Result<(), crate::core::error::IslandError> {
            self.0.lock().unwrap().push(format!("{event:?}"));
            Ok(())
        }
    }
    let hub_events = Arc::new(Mutex::new(Vec::new()));
    let notifications = Notifications::start_with(
        Arc::new(TestHubOutlet(hub_events)),
        handle.clone(),
        services.settings.clone(),
        &cfg.data_dir,
        String::new(),
        RestartPolicy::standard(),
    )
    .unwrap();
    notifications
        .hub
        .insert(NotificationInput::hermes("P2 core test"))
        .unwrap();
    assert_eq!(notifications.hub.list().unwrap().len(), 1);
    notifications.shutdown().unwrap();

    struct TestClipOutlet;
    impl ClipOutlet for TestClipOutlet {
        fn added(&self, _: &ClipSummary) -> Result<(), crate::core::error::IslandError> {
            Ok(())
        }
        fn status(
            &self,
            _: &ClipboardStatusChanged,
        ) -> Result<(), crate::core::error::IslandError> {
            Ok(())
        }
    }
    let mut clip_settings = patched;
    clip_settings.clipboard_history = false;
    let clipboard = Clipboard::new(cfg.data_dir.clone(), clip_settings).unwrap();
    clipboard
        .start_events_with(Arc::new(TestClipOutlet), RestartPolicy::standard())
        .unwrap();
    clipboard.shutdown().unwrap();

    let approvals = ApprovalService::new(Arc::new(|| false));
    assert!(approvals.snapshot().prompt.is_none());
    let terminal = Terminal::new(TerminalConfig::new(
        cfg.repo_root.clone(),
        cfg.home.clone(),
        true,
    ));
    assert!(terminal.pid().is_none());
    terminal.shutdown();

    handle.shutdown();
    crate::core::runtime::block_on(task).unwrap().unwrap();
    services.shutdown();
}

#[test]
fn contract_json_matches_core_types() {
    let committed = include_str!("../assets/contract.json");
    let live = crate::core::contract::registry::export_contract_json();
    assert_eq!(
        committed, live,
        "island-qml/assets/contract.json is stale relative to core::contract::registry"
    );
    crate::core::contract::registry::check_contract_types_clean().unwrap();

    let reg_cmds: Vec<&str> = crate::core::contract::registry::COMMANDS
        .iter()
        .map(|c| c.name)
        .collect();
    let gen_cmds: Vec<&str> = CONTRACT_COMMANDS.iter().map(|c| c.name).collect();
    assert_eq!(gen_cmds, reg_cmds);
    assert_eq!(CONTRACT_COMMANDS.len(), 88);

    let reg_events: BTreeSet<(&str, &str)> = crate::core::contract::registry::EVENTS
        .iter()
        .map(|e| (e.type_name, e.wire_name))
        .collect();
    let gen_events: BTreeSet<(&str, &str)> = CONTRACT_EVENTS
        .iter()
        .map(|e| (e.type_name, e.wire_name))
        .collect();
    assert_eq!(gen_events, reg_events);
    assert_eq!(CONTRACT_EVENTS.len(), 35);

    // Every generated command must have a matching adapter in commands.rs (and vice versa).
    let commands_rs = include_str!("commands.rs");
    let adapters: BTreeSet<&str> = commands_rs
        .lines()
        .filter_map(|line| {
            let rest = line.trim().strip_prefix("adapter!(")?;
            Some(rest.split('(').next()?.trim())
        })
        .collect();
    let gen_cmd_set: BTreeSet<&str> = CONTRACT_COMMANDS.iter().map(|c| c.name).collect();
    assert_eq!(
        adapters, gen_cmd_set,
        "commands.rs adapter set drifted from CONTRACT_COMMANDS"
    );
}

#[test]
fn every_contract_command_is_routed_through_app_host() {
    let inherited = std::env::var_os(TEST_ENV);
    if !isolated_env::ran_in_child(&[(TEST_ENV, "1")]) {
        check_command_routes();
    }
    assert!(
        std::env::var_os(TEST_ENV) == inherited,
        "fixture changed parent environment"
    );
}

fn check_command_routes() {
    let dir = scratch_dir("all-cmds");
    let _cleanup = ScratchCleanup(dir.clone());
    let repo_root = dir.join("repo");
    let home = dir.join("home");
    let data_dir = dir.join("data");
    let config_dir = dir.join("config");
    let runtime_dir = dir.join("run");
    for d in [&data_dir, &config_dir, &runtime_dir] {
        fs::create_dir_all(d).unwrap();
    }
    setup_palette_fixture(&repo_root, &home);

    let cfg = ServiceConfig {
        repo_root: repo_root.clone(),
        data_dir: data_dir.clone(),
        config_dir: config_dir.clone(),
        home: home.clone(),
        overlay: false,
        test_instance: true,
        fixture_pty: true,
        ui: UiKind::Island,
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
    let events = EventBus::new();
    let seen = Arc::new(Mutex::new(Vec::<(String, String)>::new()));
    {
        let sink = Arc::clone(&seen);
        events.install_sink(Arc::new(move |name, payload, _| {
            sink.lock().unwrap().push((name.to_owned(), payload));
        }));
    }
    let host = AppHost::start(
        paths,
        &cfg,
        None,
        events,
        Arc::new(|_| Ok(())),
        Arc::new(|| {}),
    )
    .unwrap();

    // Provide sample arguments for every command that expects arguments so every single one of
    // the 88 contract commands enters its actual handler (never failing on missing route).
    let sample_args = |cmd: &str| -> Value {
        match cmd {
            "launcher_command" => json!({ "op": { "type": "cancel" } }),
            "layout_command" => json!({ "op": { "type": "gap", "gap": 8.0 } }),
            "layout_geometry" => json!({
                "query": {
                    "island": { "x": 0.0, "y": 0.0, "width": 120.0, "height": 40.0 },
                    "viewportWidth": 800.0,
                    "viewportHeight": 600.0,
                    "includeEmpty": false
                }
            }),
            "appearance_set" => json!({ "appearance": Appearance::Ocean }),
            "island_dispatch" => json!({ "intent": { "type": "collapse" } }),
            "island_report_geometry" => json!({
                "report": { "stateRev": 0, "mode": "still", "rects": [], "scale": 1.0, "settled": true }
            }),
            "settings_patch" => json!({ "patch": { "hoverDelay": 260 } }),
            "hermes_theme_sync" => json!({ "palette": null }),
            "notch_scheme_set" => json!({ "palette": null }),
            "desktop_app_launch" => json!({ "desktopId": "../invalid" }),
            "terminal_input" => json!({ "data": "" }),
            "terminal_copy" => json!({ "text": "" }),
            "terminal_resize" => json!({ "cols": 80, "rows": 24 }),
            "terminal_ack" => json!({ "seq": 0 }),
            "terminal_open_link" => json!({ "uri": "file:///forbidden" }),
            "process_kill" => json!({ "pid": 999_999_999u32, "startTicks": 1.0, "signal": "term" }),
            "ai_connect" => json!({ "provider": AiProvider::Anthropic }),
            "agent_live_raw" => {
                json!({ "req": { "sessionId": null, "logCursor": null, "history": false } })
            }
            "agent_live_blocks" => json!({ "op": { "type": "get" } }),
            "claude_code_raw" => json!({ "req": { "cursors": [], "budgetBytes": null } }),
            "voice_command" => json!({ "op": VoiceOp::Status }),
            "voice_panel" => json!({ "op": { "type": "refresh" } }),
            "approval_answer" => json!({ "answer": { "promptId": "missing", "choice": "once" } }),
            "notifications_dismiss" => json!({ "id": "missing" }),
            "notification_popup" => json!({ "op": { "type": "list" } }),
            "notification_sound_preview" => json!({ "id": "../bad" }),
            "clipboard_list" => json!({ "query": null, "limit": 10 }),
            "clipboard_get" => json!({ "id": "missing" }),
            "clipboard_copy" => json!({ "id": "missing" }),
            "clipboard_pin" => json!({ "id": "missing", "pinned": true }),
            "clipboard_delete" => json!({ "id": "missing" }),
            "clipboard_set_paused" => json!({ "paused": false }),
            "weather_geocode" => json!({ "query": "" }),
            "media_control" => json!({ "cmd": { "type": "playPause" } }),
            "media_set_visible" => json!({ "visible": false }),
            "timer_command" => json!({ "op": { "type": "skip" } }),
            "scratchpad_command" => json!({ "op": { "type": "delete", "id": "missing" } }),
            "downloads_open" => json!({ "name": "missing", "op": "open" }),
            "transfer_reveal" => json!({ "id": "missing" }),
            "shelf_command" => json!({ "op": { "type": "clear" } }),
            "autoclicker_command" => json!({ "op": { "type": "stop" } }),
            "palette_usage_record" => json!({ "id": "open:music" }),
            "calendar_get" => {
                json!({ "query": { "startS": 0.0, "endS": 86400.0, "localOffsetS": 0 } })
            }
            "calendar_command" => {
                json!({ "op": { "type": "delete", "source": "local", "uid": "missing" } })
            }
            "calendar_set_subscription" => json!({ "url": null }),
            "brightness_command" => json!({ "op": { "type": "release", "name": "missing" } }),
            "mixer_command" => {
                json!({ "op": { "type": "sinkMute", "name": "missing", "muted": false } })
            }
            "toggles_command" => json!({ "op": { "type": "micMute", "muted": false } }),
            "updates_install" => json!({ "manager": UpdateManager::Pacman }),
            "tiles_command" => json!({ "op": { "type": "refresh" } }),
            "ai_usage" => json!({ "force": false }),
            "test_probe_reply" => json!({ "id": 1, "ok": true, "valueJson": "null" }),
            _ => json!({}),
        }
    };

    crate::core::runtime::block_on(async {
        for spec in CONTRACT_COMMANDS {
            let sample = sample_args(spec.name);
            let obj = sample.as_object().unwrap();
            if spec.name == "terminal_attach" {
                assert_eq!(spec.args, &["onEvent"]);
            } else {
                let expected_keys: BTreeSet<&str> = spec.args.iter().copied().collect();
                let actual_keys: BTreeSet<&str> = obj.keys().map(String::as_str).collect();
                assert_eq!(
                    actual_keys, expected_keys,
                    "sample arg shape mismatch for `{}`",
                    spec.name
                );
            }
            if matches!(spec.name, "terminal_attach" | "terminal_restart") {
                continue;
            }
            let arg_str = sample.to_string();
            let res = host.invoke_json(spec.name, &arg_str).await;
            if spec.name == "ai_connect" {
                let out = res.as_ref().expect("ai_connect answers");
                assert!(
                    out.contains("\"launched\":false"),
                    "a test instance must never launch the real sign-in terminal: {out}"
                );
            }
            if let Err(err) = res {
                assert!(
                    !err.message.starts_with("Unknown command:"),
                    "command {} was not routed: {}",
                    spec.name,
                    err.message
                );
            }
        }
        let attach = host.invoke_json("terminal_attach", "{}").await.unwrap();
        assert!(attach.contains("\"running\""));
        let restart = host.invoke_json("terminal_restart", "{}").await.unwrap();
        assert!(restart.contains("\"running\""));

        let unknown = host
            .invoke_json("totally_unknown_cmd", "{}")
            .await
            .unwrap_err();
        assert_eq!(unknown.code, ErrorCode::Invalid);
    });

    host.shutdown();
}

#[test]
fn events_during_sink_installation_follow_the_startup_backlog() {
    let bus = EventBus::new();
    bus.emit_raw("first", String::new());
    bus.emit_raw("second", String::new());
    let seen = Arc::new(Mutex::new(Vec::new()));
    let recorded = seen.clone();
    let weak = Arc::downgrade(&bus);
    bus.install_sink(Arc::new(move |name, _, _| {
        recorded.lock().unwrap().push(name);
        if name == "first" {
            // Deterministically interleave a new event with startup delivery.
            weak.upgrade().unwrap().emit_raw("third", String::new());
        }
    }));
    bus.emit_raw("fourth", String::new());
    assert_eq!(
        *seen.lock().unwrap(),
        ["first", "second", "third", "fourth"]
    );
}

#[test]
fn every_contract_event_serializes_with_exact_wire_name() {
    let bus = EventBus::new();
    let seen = Arc::new(Mutex::new(Vec::<(String, Value)>::new()));
    {
        let sink = Arc::clone(&seen);
        bus.install_sink(Arc::new(move |name, payload, _| {
            let parsed: Value = serde_json::from_str(&payload).unwrap();
            sink.lock().unwrap().push((name.to_owned(), parsed));
        }));
    }

    let palette = Palette {
        name: "test".into(),
        background: "#111111".into(),
        accent: "#91c99b".into(),
        text: "#dddddd".into(),
        primary: "#eeeeee".into(),
        dim: "#999999".into(),
        border: "#444444".into(),
        surface: "#222222".into(),
        error: "#ff8888".into(),
    };
    let settings = Settings::default();
    let state = IslandState {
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

    bus.emit(&AgentsChanged {
        rev: 1,
        available: false,
        detail: "ok".into(),
        chips: vec![],
        overflow: 0,
    })
    .unwrap();
    bus.emit(&AnchorSignal(AnchorKind::Pin)).unwrap();
    bus.emit(&ApprovalChanged {
        rev: 1,
        prompt: None,
        waiting_unknown: false,
    })
    .unwrap();
    bus.emit(&AutoclickerChanged {
        rev: 1,
        available: false,
        detail: "ok".into(),
        config: AutoclickerConfig {
            interval_ms: 100,
            jitter_percent: 0,
            target: ClickTarget::Mouse,
            button: ClickButton::Left,
            key: String::new(),
            kind: ClickKind::Single,
            press_ms: 10,
            mode: TriggerMode::Toggle,
            burst_count: 1,
            click_limit: 0,
            time_limit_s: 0,
            start_delay_s: 0,
            hotkey: String::new(),
            stop_hotkey: String::new(),
        },
        armed: false,
        running: false,
        starting: false,
        clicks: 0.0,
        session_ms: 0.0,
        lifetime_clicks: 0.0,
        lifetime_ms: 0.0,
        hotkey_state: "off".into(),
        hotkey_detail: String::new(),
        stop_hotkey_state: "off".into(),
        stop_hotkey_detail: String::new(),
    })
    .unwrap();
    bus.emit(&BluetoothChanged {
        rev: 1,
        devices: vec![],
    })
    .unwrap();
    bus.emit(&BrightnessChanged {
        rev: 1,
        available: false,
        detail: "ok".into(),
        displays: vec![],
    })
    .unwrap();
    bus.emit(&CalendarChanged {
        rev: 1,
        available: false,
        detail: "ok".into(),
        configured: false,
        stale: false,
        age_ms: None,
        updated_at: None,
        agenda: vec![],
    })
    .unwrap();
    bus.emit(&ClipboardAdded(ClipSummary {
        rev: 1,
        id: "c1".into(),
        kind: ClipKind::Text,
        preview: "hi".into(),
        bytes: 2,
        pinned: false,
        copied_at: 1.0,
        source_app: None,
    }))
    .unwrap();
    bus.emit(&ClipboardStatusChanged {
        rev: 1,
        status: ClipboardStatus::default(),
    })
    .unwrap();
    bus.emit(&DownloadsChanged {
        rev: 1,
        available: false,
        detail: "ok".into(),
        items: vec![],
    })
    .unwrap();
    bus.emit(&EqualizerChanged {
        rev: 1,
        active: false,
        bands: vec![],
    })
    .unwrap();
    bus.emit(&IslandCue {
        kind: CueKind::Click,
    })
    .unwrap();
    bus.emit(&IslandStateChanged(state)).unwrap();
    bus.emit(&LauncherChanged {
        rev: 1,
        items: vec![],
        editing: false,
    })
    .unwrap();
    bus.emit(&LayoutChanged {
        rev: 1,
        layout: LayoutModel {
            version: 1,
            preset: LayoutPreset::Compact {},
            button_diameter: 36.0,
            gap: 8.0,
            buttons: vec![],
        },
        unchanged_sizing: true,
    })
    .unwrap();
    bus.emit(&LyricsChanged {
        rev: 1,
        status: LyricsStatus::Idle,
        track_key: None,
        lines: vec![],
        plain: None,
        active_index: None,
    })
    .unwrap();
    bus.emit(&MediaChanged {
        rev: 1,
        now_playing: None,
    })
    .unwrap();
    bus.emit(&MixerChanged {
        rev: 1,
        available: false,
        detail: "ok".into(),
        sinks: vec![],
        streams: vec![],
        apps: vec![],
        default_sink: None,
    })
    .unwrap();
    bus.emit(&NotificationClosed {
        rev: 1,
        id: "n1".into(),
        reason: CloseReason::Dismissed,
    })
    .unwrap();
    bus.emit(&NotificationPopups {
        rev: 1,
        items: vec![],
    })
    .unwrap();
    bus.emit(&NotificationReceived(IslandNotification {
        rev: 1,
        id: "n1".into(),
        source: NotificationSource::Hermes,
        app_name: "Test".into(),
        title: "Hello".into(),
        body: None,
        icon_png: None,
        urgency: Urgency::Normal,
        received_at: 1.0,
        actions: vec![],
        can_invoke_actions: false,
        progress: None,
    }))
    .unwrap();
    bus.emit(&NotificationSnapshot {
        rev: 1,
        items: vec![],
    })
    .unwrap();
    bus.emit(&PaletteChanged(palette.clone())).unwrap();
    bus.emit(&PowerChanged(PowerState {
        rev: 1,
        available: false,
        present: false,
        percent: None,
        state: "unknown".into(),
        charging: false,
        on_battery: None,
        time_to_empty: None,
        time_to_full: None,
    }))
    .unwrap();
    bus.emit(&ScratchpadChanged {
        rev: 1,
        available: false,
        detail: "ok".into(),
        dirty: false,
        notes: vec![],
    })
    .unwrap();
    bus.emit(&ServiceStatus {
        rev: 1,
        service: "test".into(),
        available: true,
        detail: "ok".into(),
        connects: 1,
    })
    .unwrap();
    bus.emit(&SettingsChanged(settings.clone())).unwrap();
    bus.emit(&ShelfChanged {
        rev: 1,
        enabled: false,
        max_items: 20,
        items: vec![],
    })
    .unwrap();
    bus.emit(&TilesChanged {
        rev: 1,
        available: false,
        detail: "ok".into(),
        keep_awake: KeepAwakeTile {
            available: false,
            detail: "ok".into(),
            on: None,
            remaining_ms: None,
        },
        output: OutputTile {
            available: false,
            detail: "ok".into(),
            current: None,
            choices: vec![],
        },
        network: NetworkTile {
            available: false,
            detail: "ok".into(),
            state: None,
            connectivity: None,
            kind: None,
            show_wifi: false,
            wifi_enabled: None,
        },
        tailscale: TailscaleTile {
            available: false,
            detail: "ok".into(),
            backend: None,
            self_name: None,
            peers: vec![],
            online_count: None,
        },
        voice: VoiceTile {
            available: false,
            detail: "ok".into(),
            active: None,
            choices: vec![],
        },
        picker_available: false,
        picker_busy: false,
        screenshot_busy: false,
        last_colour: None,
        action_error: None,
    })
    .unwrap();
    bus.emit(&TimerChanged {
        rev: 1,
        completed_kind: None,
        available: false,
        detail: "ok".into(),
        sampled_at_ms: 0.0,
        countdown_status: "idle".into(),
        remaining_ms: 0.0,
        pomodoro_status: "idle".into(),
        phase: "focus".into(),
        phase_remaining_ms: 0.0,
        round: 0,
        stopwatch_status: "idle".into(),
        elapsed_ms: 0.0,
        laps: vec![],
    })
    .unwrap();
    bus.emit(&TogglesChanged {
        rev: 1,
        available: false,
        detail: "ok".into(),
        power_available: false,
        power_detail: "ok".into(),
        power_profile: None,
        power_choices: vec![],
        degraded: None,
        held_by: vec![],
        mic_available: false,
        mic_detail: "ok".into(),
        mic_muted: None,
        dnd: false,
        power_request: None,
        mic_request: None,
    })
    .unwrap();
    bus.emit(&TransfersChanged {
        rev: 1,
        available: false,
        detail: "ok".into(),
        items: vec![],
    })
    .unwrap();
    bus.emit(&UpdatesChanged {
        rev: 1,
        backend: UpdatesBackend::Pacman,
        available: false,
        detail: "ok".into(),
        count: None,
        repo_count: None,
        aur_count: None,
        needs_reboot: false,
        stale: false,
        error: None,
        items: vec![],
        age_secs: None,
        next_check_in_secs: 60.0,
    })
    .unwrap();
    bus.emit(&VisualChanged {
        rev: 1,
        settings,
        palette: palette.clone(),
        appearance: Appearance::Skin,
        notch: EffectiveNotchColors::compute(
            &Settings::default(),
            &Default::default(),
            None,
            Some(&palette),
        ),
    })
    .unwrap();
    bus.emit(&WeatherChanged(WeatherState {
        rev: 1,
        available: false,
        stale: false,
        temp_c: None,
        temp: None,
        unit: TempUnit::Fahrenheit,
        code: None,
        icon: None,
        is_day: None,
        place: None,
        updated_at: None,
    }))
    .unwrap();

    let recorded: BTreeSet<String> = seen
        .lock()
        .unwrap()
        .iter()
        .map(|(n, _)| n.clone())
        .collect();
    let expected: BTreeSet<String> = CONTRACT_EVENTS
        .iter()
        .map(|e| e.wire_name.to_owned())
        .collect();
    assert_eq!(recorded, expected);
    assert_eq!(recorded.len(), 35);
}

#[test]
fn settings_load_save_schema_validation_and_events_match_tauri() {
    let dir = scratch_dir("settings-p3");
    let _cleanup = ScratchCleanup(dir.clone());
    let repo_root = dir.join("repo");
    let home = dir.join("home");
    let data_dir = dir.join("data");
    let config_dir = dir.join("config");
    let runtime_dir = dir.join("run");
    for d in [&data_dir, &config_dir, &runtime_dir] {
        fs::create_dir_all(d).unwrap();
    }
    setup_palette_fixture(&repo_root, &home);

    fs::write(
        config_dir.join("settings.json"),
        r#"{"hoverDelay":210,"futureSetting":{"keep":true}}"#,
    )
    .unwrap();

    let cfg = ServiceConfig {
        repo_root,
        data_dir: data_dir.clone(),
        config_dir: config_dir.clone(),
        home,
        overlay: false,
        test_instance: true,
        fixture_pty: true,
        ui: UiKind::Island,
        test_hooks: false,
    };
    let paths = crate::core::paths::Paths {
        data_dir: data_dir.clone(),
        config_dir: config_dir.clone(),
        runtime_dir: runtime_dir.clone(),
        status: data_dir.join("status.json"),
        panel_sock: runtime_dir.join("panel.sock"),
        ingest_sock: runtime_dir.join("ingest.sock"),
        lock: runtime_dir.join("island.lock"),
    };
    let events = EventBus::new();
    let seen = Arc::new(Mutex::new(Vec::<(String, Value)>::new()));
    {
        let sink = Arc::clone(&seen);
        events.install_sink(Arc::new(move |name, payload, _| {
            sink.lock()
                .unwrap()
                .push((name.to_owned(), serde_json::from_str(&payload).unwrap()));
        }));
    }
    let host = AppHost::start(
        paths,
        &cfg,
        None,
        events,
        Arc::new(|_| Ok(())),
        Arc::new(|| {}),
    )
    .unwrap();

    crate::core::runtime::block_on(async {
        let defaults: Settings =
            serde_json::from_str(&host.invoke_json("settings_defaults", "{}").await.unwrap())
                .unwrap();
        assert_eq!(defaults.to_file_map().len(), SETTINGS_KEYS.len());
        assert_eq!(
            serde_json::to_value(&defaults).unwrap(),
            serde_json::to_value(Settings::default()).unwrap()
        );

        let loaded: Value =
            serde_json::from_str(&host.invoke_json("settings_get", "{}").await.unwrap()).unwrap();
        assert_eq!(loaded["hoverDelay"].as_f64(), Some(210.0));

        let bad = host
            .invoke_json(
                "settings_patch",
                r#"{"patch":{"hoverDelay":333,"customAccent":"not-hex"}}"#,
            )
            .await
            .unwrap_err();
        assert_eq!(bad.code, ErrorCode::Invalid);

        let unknown_key = host
            .invoke_json("settings_patch", r#"{"patch":{"unknownKey":1}}"#)
            .await
            .unwrap_err();
        assert_eq!(unknown_key.code, ErrorCode::Invalid);

        let array_patch = host
            .invoke_json("settings_patch", r#"{"patch":[]}"#)
            .await
            .unwrap_err();
        assert_eq!(array_patch.code, ErrorCode::Invalid);

        let still_210: Value =
            serde_json::from_str(&host.invoke_json("settings_get", "{}").await.unwrap()).unwrap();
        assert_eq!(still_210["hoverDelay"].as_f64(), Some(210.0));

        let patched: Value = serde_json::from_str(
            &host
                .invoke_json("settings_patch", r#"{"patch":{"hoverDelay":9999.4}}"#)
                .await
                .unwrap(),
        )
        .unwrap();
        assert_eq!(patched["hoverDelay"].as_f64(), Some(1200.0));

        let disk: Value =
            serde_json::from_str(&fs::read_to_string(config_dir.join("settings.json")).unwrap())
                .unwrap();
        assert_eq!(disk["hoverDelay"], 1200);
        assert_eq!(disk["futureSetting"]["keep"], true);

        tokio::time::sleep(std::time::Duration::from_millis(150)).await;
        let evs = seen.lock().unwrap();
        assert!(evs.iter().any(|(n, _)| n == "settings-changed"));
        assert!(evs.iter().any(|(n, _)| n == "visual-changed"));
        assert!(evs.iter().any(|(n, _)| n == "launcher-changed"));
    });

    host.shutdown();
}

#[test]
fn path_overrides_refuse_live_dirs_and_singleton_blocks_second_instance() {
    let dir = scratch_dir("paths-lock");
    let _cleanup = ScratchCleanup(dir.clone());
    let data = dir.join("data");
    let config = dir.join("config");
    let runtime = dir.join("run");
    let repo = dir.join("repo");
    fs::create_dir_all(&repo).unwrap();

    let opts = LaunchOptions {
        cli: crate::core::cli::Cli::parse_with_env(
            ["--test-instance", "--data-dir", data.to_str().unwrap()],
            Some("1"),
        )
        .unwrap(),
        test_mode: None,
        data_dir_override: Some(data.clone()),
        config_dir_override: Some(config.clone()),
        runtime_dir_override: Some(runtime.clone()),
        repo_root_override: Some(repo.clone()),
        home: dir.join("home"),
        test_env: Some("1".into()),
    };
    let (paths, cfg) = opts.resolve().unwrap();
    assert_eq!(paths.data_dir, fs::canonicalize(&data).unwrap());
    assert_eq!(paths.config_dir, fs::canonicalize(&config).unwrap());
    assert_eq!(paths.runtime_dir, fs::canonicalize(&runtime).unwrap());
    assert_eq!(cfg.repo_root, repo);

    let guard = InstanceGuard::acquire_with_status(&paths.runtime_dir, &paths.data_dir).unwrap();
    assert!(InstanceGuard::acquire_with_status(&paths.runtime_dir, &paths.data_dir).is_err());
    drop(guard);

    let live_like = dir.join(".island-data-overlay");
    let bad_opts = LaunchOptions {
        data_dir_override: Some(live_like),
        ..opts
    };
    assert!(bad_opts.resolve().is_err());
}

#[test]
fn geometry_reports_are_checked_applied_and_announced_once() {
    if isolated_env::ran_in_child(&[(TEST_ENV, "1")]) {
        return;
    }
    let dir = scratch_dir("geometry");
    let _cleanup = ScratchCleanup(dir.clone());
    let paths = crate::core::paths::Paths {
        data_dir: dir.join("data"),
        config_dir: dir.join("config"),
        runtime_dir: dir.join("run"),
        status: dir.join("data/status.json"),
        panel_sock: dir.join("run/panel.sock"),
        ingest_sock: dir.join("run/ingest.sock"),
        lock: dir.join("run/island.lock"),
    };
    for d in [&paths.data_dir, &paths.config_dir, &paths.runtime_dir] {
        fs::create_dir_all(d).unwrap();
    }
    let cfg = ServiceConfig {
        repo_root: dir.join("repo"),
        data_dir: paths.data_dir.clone(),
        config_dir: paths.config_dir.clone(),
        home: dir.join("home"),
        overlay: false,
        test_instance: true,
        fixture_pty: true,
        ui: UiKind::Island,
        test_hooks: false,
    };
    setup_palette_fixture(&cfg.repo_root, &cfg.home);
    let copied = Arc::new(Mutex::new(Vec::<String>::new()));
    let clipboard = Arc::clone(&copied);
    let host = AppHost::start(
        paths,
        &cfg,
        None,
        EventBus::new(),
        Arc::new(move |text| {
            clipboard.lock().unwrap().push(text.to_owned());
            Ok(())
        }),
        Arc::new(|| {}),
    )
    .unwrap();
    let (nudge, nudged) = std::sync::mpsc::sync_channel(8);

    crate::core::runtime::block_on(async {
        host.actor
            .handle
            .dispatch(crate::core::state::machine::Intent::Pin)
            .await
            .unwrap();
        let state = host.actor.handle.state();
        assert_eq!(state.mode, IslandMode::Large);
        host.set_native_nudge(nudge);
        let report = |rev: u32, mode: IslandMode, width: f64| {
            json!({ "report": {
                "stateRev": rev,
                "mode": mode,
                "rects": [{ "x": 10.0, "y": 8.0, "width": width, "height": 40.0, "radius": 0.0 }],
                "scale": 1.0,
                "settled": true
            } })
            .to_string()
        };
        let send = |args: String| {
            let host = Arc::clone(&host);
            async move {
                let reply = host
                    .invoke_json("island_report_geometry", &args)
                    .await
                    .unwrap();
                let ack: Value = serde_json::from_str(&reply).unwrap();
                (
                    ack["applied"].as_bool().unwrap(),
                    ack["rows"].as_u64().unwrap(),
                )
            }
        };

        // Wrong revision or mode: refused, and the answer carries the rows in force (none yet).
        let stale = [
            (state.rev.wrapping_sub(1), IslandMode::Large),
            (state.rev.wrapping_add(1), IslandMode::Large),
            (state.rev, IslandMode::Hover),
        ];
        for (rev, mode) in stale {
            assert_eq!(send(report(rev, mode, 100.0)).await, (false, 0));
        }
        assert!(nudged.try_recv().is_err(), "a refused report is not news");

        // The current one is applied and announced once; repeating it changes nothing.
        assert_eq!(
            send(report(state.rev, IslandMode::Large, 100.0)).await,
            (true, 40)
        );
        assert!(nudged.try_recv().is_ok());
        assert_eq!(
            send(report(state.rev, IslandMode::Large, 100.0)).await,
            (false, 40)
        );
        for (rev, mode) in stale {
            assert_eq!(send(report(rev, mode, 300.0)).await, (false, 40));
        }
        assert!(nudged.try_recv().is_err(), "nothing changed");

        // An empty copy never reaches the clipboard.
        for text in ["", "hello"] {
            host.invoke_json("terminal_copy", &json!({ "text": text }).to_string())
                .await
                .unwrap();
        }
        assert_eq!(*copied.lock().unwrap(), ["hello"]);
    });
    host.shutdown();
}

#[test]
fn commands_rs_is_adapters_only() {
    // commands.rs must stay a thin QML adapter layer: service logic, actor access and
    // blocking offload belong in the shared core. Whitespace is stripped so multiline
    // method chains (`host\n    .services\n    .settings`) cannot bypass the check.
    let src = include_str!("commands.rs");
    let compact: String = src.chars().filter(|c| !c.is_whitespace()).collect();
    for needle in [".services.", ".actor.", "blocking("] {
        assert!(
            !compact.contains(needle),
            "commands.rs must not contain `{needle}` (whitespace-normalized); move service logic into the shared core"
        );
    }
}

#[test]
fn p4_icon_glyphs_and_schemes_catalog_are_valid_json() {
    let glyphs: Value = serde_json::from_str(crate::schemes::ICON_GLYPHS_JSON).unwrap();
    let active: Value = serde_json::from_str(crate::schemes::ACTIVE_ICON_GLYPHS_JSON).unwrap();
    assert!(glyphs.get("terminal").is_some());
    assert!(glyphs.get("settings").is_some());
    assert!(glyphs.get("coffee").is_some());
    assert!(active.as_object().is_some_and(|o| !o.is_empty()));

    let schemes: Value = serde_json::from_str(&crate::schemes::schemes_catalog_json()).unwrap();
    assert_eq!(schemes.as_array().unwrap().len(), 29);
    // P12-T: official ANSI 16 reach the terminal (Island.tsx:197 passes schemeById(appearance).ansi16).
    let with_ansi = schemes
        .as_array()
        .unwrap()
        .iter()
        .filter(|s| s["ansi16"].as_array().is_some_and(|a| a.len() == 16))
        .count();
    assert_eq!(with_ansi, 16);
}

#[test]
fn p4_focus_plan_explicit_vs_hover_vs_collapse() {
    use crate::window_region::FocusPlan;
    assert_eq!(
        FocusPlan::plan(IslandMode::Large, true),
        FocusPlan::Activate
    );
    assert_eq!(FocusPlan::plan(IslandMode::Large, false), FocusPlan::Keep);
    assert_eq!(FocusPlan::plan(IslandMode::Hover, true), FocusPlan::Release);
    assert_eq!(
        FocusPlan::plan(IslandMode::Still, false),
        FocusPlan::Release
    );
}

#[test]
fn p4_native_host_writes_status_and_handles_panel_socket() {
    let inherited = std::env::var_os("MONOLITH_TEST_ANCHOR_JSON");
    let fixture = (
        "MONOLITH_TEST_ANCHOR_JSON",
        r#"{"output":"WL-1","panel":1,"widget":2,"native":true,"center":640,"top":0,"panelHeight":44,"left":0,"screenWidth":1280,"screenHeight":800,"screen":{"x":0,"y":0,"width":1280,"height":800},"pill":{"x":565,"y":4,"width":150,"height":36},"pillRadius":18}"#,
    );
    if !isolated_env::ran_in_child(&[fixture]) {
        check_native_host();
    }
    assert!(
        std::env::var_os("MONOLITH_TEST_ANCHOR_JSON") == inherited,
        "fixture changed parent environment"
    );
}

fn check_native_host() {
    use crate::native_host::{discover_initial_anchor, NativeHost};
    use std::io::{BufRead, BufReader, Write};
    use std::os::unix::net::UnixStream;

    let dir = scratch_dir("p4-native");
    let _cleanup = ScratchCleanup(dir.clone());
    let data = dir.join("data");
    let config = dir.join("config");
    let runtime = dir.join("run");
    let repo = dir.join("repo");
    fs::create_dir_all(&repo).unwrap();

    let opts = LaunchOptions {
        cli: crate::core::cli::Cli::parse_with_env(
            ["--test-instance", "--data-dir", data.to_str().unwrap()],
            Some("1"),
        )
        .unwrap(),
        test_mode: None,
        data_dir_override: Some(data.clone()),
        config_dir_override: Some(config.clone()),
        runtime_dir_override: Some(runtime.clone()),
        repo_root_override: Some(repo.clone()),
        home: dir.join("home"),
        test_env: Some("1".into()),
    };
    let (paths, mut cfg) = opts.resolve().unwrap();
    cfg.test_instance = true;

    let anchor = discover_initial_anchor(true);
    assert_eq!(anchor.as_ref().map(|a| a.output.as_str()), Some("WL-1"));

    let guard = InstanceGuard::acquire_with_status(&paths.runtime_dir, &paths.data_dir).unwrap();
    let host = AppHost::start(
        paths.clone(),
        &cfg,
        Some(guard),
        EventBus::new(),
        Arc::new(|_| Ok(())),
        Arc::new(|| {}),
    )
    .unwrap();
    let guard_taken = host.take_instance_guard().unwrap();
    let nh = NativeHost::start(Arc::clone(&host), guard_taken, anchor).unwrap();
    host.set_native_host(nh);

    let status_raw = fs::read_to_string(&paths.status).unwrap();
    let status: Value = serde_json::from_str(&status_raw).unwrap();
    assert_eq!(status["online"], true);
    assert_eq!(status["mode"], "idle");
    assert_eq!(status["anchor"]["output"], "WL-1");
    assert!(status["rectangles"].is_array());
    assert!(status["notchBorder"].is_object());

    // Singleton guard still blocks second instance while NativeHost holds lock
    assert!(InstanceGuard::acquire_with_status(&paths.runtime_dir, &paths.data_dir).is_err());

    // Query and pin through panel.sock
    let mut sock = UnixStream::connect(&paths.panel_sock).unwrap();
    sock.write_all(b"pin\n").unwrap();
    sock.flush().unwrap();
    let mut line = String::new();
    BufReader::new(sock).read_line(&mut line).unwrap();
    let reply: Value = serde_json::from_str(&line).unwrap();
    assert_eq!(reply["ok"], true);

    std::thread::sleep(std::time::Duration::from_millis(80));
    assert_eq!(host.actor.handle.state().mode, IslandMode::Large);

    host.shutdown();
}
