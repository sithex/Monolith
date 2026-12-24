#![allow(clippy::unwrap_used)]
use crate::calendar_fixture;
use calendar_fixture::{CalendarFixture, Reply};
use monolith_core::{
    contract::apps::*,
    error::IslandError,
    integrations::{
        calendar::{CalendarConfig, CalendarService, TzConfig},
        downloads::{DownloadsService, Opener},
        private_file,
        pulse::Pulse,
        scratchpad::{core::MAX_BODY_BYTES, ScratchpadService},
    },
};
use std::{
    ffi::OsString,
    fs,
    path::PathBuf,
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc, Mutex,
    },
    time::{Duration, Instant},
};
static SERIAL: AtomicU64 = AtomicU64::new(0);
const BODY_CAP: usize = 1_048_576; // Independent acceptance boundary, not imported production policy.

#[test]
fn scratchpad_saved_file_is_private_even_when_replacing_a_wide_target() {
    use std::os::unix::fs::{MetadataExt, PermissionsExt};
    let dir = Scratch::new();
    let s = ScratchpadService::new(dir.0.clone());
    s.apply(
        0,
        ScratchpadOp::Create {
            id: "private".into(),
        },
    )
    .unwrap();
    s.save_due(750, false).unwrap();
    let path = dir.0.join("scratchpad.json");
    fs::set_permissions(&path, fs::Permissions::from_mode(0o644)).unwrap();
    s.apply(
        800,
        ScratchpadOp::Edit {
            id: "private".into(),
            body: "private".into(),
        },
    )
    .unwrap();
    s.save_due(1550, false).unwrap();
    assert_eq!(fs::metadata(path).unwrap().mode() & 0o777, 0o600);
}

#[test]
fn calendar_port_rejects_utf8_in_fixed_width_dates_without_panicking() {
    use monolith_core::integrations::calendar::core::parse_calendar;
    let all_day = "BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:x\nDTSTART;VALUE=DATE:000é000\nEND:VEVENT\nEND:VCALENDAR\n";
    assert!(parse_calendar(all_day).unwrap().0.is_empty());
    for date in ["000é000", "000é000T000000", "000é000T000000Z"] {
        let text = format!(
            "BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:x\nDTSTART:{date}\nEND:VEVENT\nEND:VCALENDAR\n"
        );
        assert!(parse_calendar(&text).unwrap().0.is_empty());
    }
}

#[test]
fn module_registry_maps_flat_keys_and_preserves_explicit_inert_unknowns() {
    use monolith_core::contract::{
        modules::{ModuleConfig, ModuleId, ModuleJsonValue, Registry},
        settings::{Settings, SettingsPatch},
    };
    use serde_json::json;
    let migrated = Settings::from_file_value(
        &json!({"hardwareMonitor":false,"terminalFontSize":18,"clipboardHistory":true}),
    );
    for id in ["timer", "scratchpad", "downloads", "calendar"] {
        assert!(migrated
            .module_registry
            .get(&ModuleId::new(id).unwrap())
            .unwrap()
            .is_active());
    }
    assert!(!migrated
        .module_registry
        .get(&ModuleId::new("monitor").unwrap())
        .unwrap()
        .is_active());
    let mut entries = migrated.module_registry.modules().to_vec();
    entries.push(monolith_core::contract::modules::ModuleEntry {
        id: ModuleId::new("future").unwrap(),
        enabled: true,
        order: 99,
        config: ModuleConfig::Unknown(ModuleJsonValue::Null),
    });
    let registry = Registry::new(2, entries).unwrap();
    assert!(!registry
        .get(&ModuleId::new("future").unwrap())
        .unwrap()
        .is_active());
    let next = SettingsPatch {
        module_registry: Some(registry.clone()),
        ..Default::default()
    }
    .apply(&migrated)
    .unwrap();
    assert_eq!(
        Settings::from_file_value(&json!(next.to_file_map())).module_registry,
        registry
    );
}
struct Scratch(PathBuf);
impl Scratch {
    fn new() -> Self {
        let p = std::env::temp_dir().join(format!(
            "hi-6b1-{}-{}",
            std::process::id(),
            SERIAL.fetch_add(1, Ordering::Relaxed)
        ));
        fs::create_dir(&p).unwrap();
        Self(p)
    }
}
impl Drop for Scratch {
    fn drop(&mut self) {
        let _cleanup = fs::remove_dir_all(&self.0);
    }
}
fn ics(uid: &str, title: &str) -> String {
    format!("BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:{uid}\r\nSUMMARY:{title}\r\nDTSTART:20261031T120000Z\r\nDTEND:20261031T130000Z\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n")
}
fn calendar(dir: &Scratch, timeout: Duration) -> Arc<CalendarService> {
    CalendarService::new(CalendarConfig {
        data: dir.0.clone(),
        loopback_test: true,
        timeout,
        tz: TzConfig {
            local: Some("UTC".into()),
            dir: None,
        },
    })
    .unwrap()
}
fn agenda(s: &CalendarService, now: f64) -> CalendarChanged {
    s.current(now, 1793404800, 1793577600, 0).unwrap()
}
fn secret(dir: &Scratch, url: &str) {
    private_file::write(&dir.0.join("calendar-secret-url"), url.as_bytes(), 8192).unwrap();
}

#[tokio::test]
async fn calendar_failed_replacement_preserves_unreadable_subscription() {
    use std::os::unix::fs::PermissionsExt;
    let dir = Scratch::new();
    let s = calendar(&dir, Duration::from_secs(2));
    let path = dir.0.join("calendar-secret-url");
    fs::write(&path, b"original").unwrap();
    fs::set_permissions(&path, fs::Permissions::from_mode(0o640)).unwrap();
    let bad = CalendarFixture::start("not a calendar".into());
    assert!(s.set_subscription(Some(bad.url()), 1000.).await.is_err());
    assert_eq!(
        fs::read(&path).ok().as_deref(),
        Some(b"original".as_slice())
    );
}

#[tokio::test]
async fn calendar_subscription_setup_is_private_rolls_back_and_disconnects() {
    use std::os::unix::fs::MetadataExt;
    let dir = Scratch::new();
    let s = calendar(&dir, Duration::from_secs(2));
    let good = CalendarFixture::start(ics("connected", "Fixture subscription"));
    s.set_subscription(Some(good.url()), 1000.).await.unwrap();
    let path = dir.0.join("calendar-secret-url");
    assert_eq!(fs::metadata(&path).unwrap().mode() & 0o777, 0o600);
    let original = fs::read(&path).unwrap();
    let current = agenda(&s, 1000.);
    assert!(current.configured);
    assert_eq!(current.agenda.len(), 1);
    assert!(current.agenda[0].read_only);
    assert!(!serde_json::to_string(&current)
        .unwrap()
        .contains("private-canary-token"));
    let bad = CalendarFixture::start("not a calendar".into());
    bad.set(Reply {
        status: 403,
        body: "denied".into(),
        slow: false,
        chunked: false,
    });
    let error = s
        .set_subscription(Some(bad.url()), 2000.)
        .await
        .unwrap_err();
    assert!(!error.to_string().contains("private-canary-token"));
    assert_eq!(fs::read(&path).unwrap(), original);
    assert!(agenda(&s, 2000.).configured);
    assert_eq!(agenda(&s, 2000.).agenda.len(), 1);
    s.set_subscription(None, 3000.).await.unwrap();
    assert!(!path.exists());
    assert!(!dir.0.join("calendar-cache.json").exists());
    let current = agenda(&s, 3000.);
    assert!(!current.configured);
    assert!(current.agenda.is_empty());
}

#[test]
fn scratchpad_debounce_atomic_private_reload_and_caps() {
    use std::os::unix::fs::MetadataExt;
    let dir = Scratch::new();
    let service = ScratchpadService::new(dir.0.clone());
    service
        .apply(0, ScratchpadOp::Create { id: "n".into() })
        .unwrap();
    service
        .apply(
            100,
            ScratchpadOp::Edit {
                id: "n".into(),
                body: "First note".into(),
            },
        )
        .unwrap();
    service.save_due(849, false).unwrap();
    let file = dir.0.join("scratchpad.json");
    assert!(!file.exists());
    service.save_due(850, false).unwrap();
    let before = fs::metadata(&file).unwrap();
    assert_eq!(before.mode() & 0o777, 0o600);
    let old = fs::File::open(&file).unwrap();
    service
        .apply(
            900,
            ScratchpadOp::Edit {
                id: "n".into(),
                body: "Changed".into(),
            },
        )
        .unwrap();
    service.save_due(1650, false).unwrap();
    assert_ne!(
        old.metadata().unwrap().ino(),
        fs::metadata(&file).unwrap().ino(),
        "save must replace the inode, not truncate it"
    );
    let reloaded = ScratchpadService::new(dir.0.clone());
    assert_eq!(reloaded.current().unwrap().notes[0].body, "Changed");
    assert!(service
        .apply(
            1700,
            ScratchpadOp::Edit {
                id: "n".into(),
                body: "x".repeat(MAX_BODY_BYTES + 1)
            }
        )
        .is_err());
    assert!(!service.current().unwrap().dirty);
}
#[test]
fn scratchpad_existing_notes_sort_and_flush_across_service_restarts() {
    let dir = Scratch::new();
    let old = ScratchpadService::new(dir.0.clone());
    for (id, updated, body) in [
        ("first", 300_000, "Previously newest"),
        ("second", 100_000, "Old second note"),
    ] {
        old.apply(updated, ScratchpadOp::Create { id: id.into() })
            .unwrap();
        old.apply(
            updated,
            ScratchpadOp::Edit {
                id: id.into(),
                body: body.into(),
            },
        )
        .unwrap();
    }
    old.shutdown().unwrap();
    let old_rev = old.current().unwrap().rev;
    let service = ScratchpadService::new(dir.0.clone());
    let opened = service.current().unwrap();
    assert!((opened.rev.wrapping_sub(old_rev) as i32) > 0);
    assert_eq!(opened.notes[0].body, "Previously newest");
    assert_eq!(opened.notes[1].body, "Old second note");

    let body = "<b>plain text</b>\nSecond line 📝";
    service
        .apply(
            service.now(),
            ScratchpadOp::Edit {
                id: "second".into(),
                body: body.into(),
            },
        )
        .unwrap();
    // Closing the view only requires another read. Quitting must flush the pending debounce.
    let reopened = service.current().unwrap();
    assert!(reopened.dirty);
    assert_eq!(reopened.notes[0].body, body);
    service.shutdown().unwrap();

    let restarted = ScratchpadService::new(dir.0.clone()).current().unwrap();
    assert!(!restarted.dirty);
    assert_eq!(restarted.notes[0].body, body);
    assert_eq!(restarted.notes[0].created_ms, 100_000.0);
    assert_eq!(restarted.notes[1].body, "Previously newest");
}

#[test]
fn scratchpad_permission_failure_preserves_the_original_file() {
    use std::os::unix::fs::PermissionsExt;
    let dir = Scratch::new();
    let file = dir.0.join("scratchpad.json");
    fs::write(&file, b"private canary").unwrap();
    fs::set_permissions(&file, fs::Permissions::from_mode(0o640)).unwrap();
    let s = ScratchpadService::new(dir.0.clone());
    assert!(!s.current().unwrap().available);
    assert!(s.apply(0, ScratchpadOp::Create { id: "x".into() }).is_err());
    assert_eq!(fs::read(file).unwrap(), b"private canary");
}
#[derive(Default)]
struct Record(Mutex<Vec<Vec<OsString>>>);
impl Opener for Record {
    fn open(&self, args: &[OsString]) -> Result<(), IslandError> {
        self.0.lock().unwrap().push(args.to_vec());
        Ok(())
    }
}
struct DownloadGuard(Arc<DownloadsService>);
impl Drop for DownloadGuard {
    fn drop(&mut self) {
        let _stop = self.0.shutdown();
    }
}
fn wait(label: &str, ready: impl Fn() -> bool) {
    let end = Instant::now() + Duration::from_secs(5);
    while !ready() {
        assert!(Instant::now() < end, "timed out waiting for: {label}");
        std::thread::sleep(Duration::from_millis(10));
    }
}
#[test]
fn downloads_real_inotify_add_rename_delete_and_only_injected_opener() {
    let dir = Scratch::new();
    let recorder = Arc::new(Record::default());
    let s =
        DownloadsService::start(Some(dir.0.clone()), recorder.clone(), Pulse::default()).unwrap();
    let _guard = DownloadGuard(s.clone());
    wait("inotify armed", || s.current().unwrap().available);
    fs::write(dir.0.join("one.part"), b"download").unwrap();
    wait("inotify add", || {
        s.current()
            .unwrap()
            .items
            .iter()
            .any(|i| i.name == "one.part")
    });
    fs::rename(dir.0.join("one.part"), dir.0.join("two.pdf")).unwrap();
    wait("inotify rename", || {
        let i = s.current().unwrap().items;
        i.len() == 1 && i[0].name == "two.pdf"
    });
    s.open("two.pdf", OpenDownload::Open).unwrap();
    s.open("two.pdf", OpenDownload::Reveal).unwrap();
    assert_eq!(
        *recorder.0.lock().unwrap(),
        vec![
            vec![
                OsString::from("xdg-open"),
                dir.0.join("two.pdf").into_os_string()
            ],
            monolith_core::integrations::downloads::reveal_argv(&dir.0.join("two.pdf"))
        ]
    );
    assert!(s.open("../not-a-download", OpenDownload::Open).is_err());
    fs::remove_file(dir.0.join("two.pdf")).unwrap();
    wait("inotify delete", || s.current().unwrap().items.is_empty());
}
#[test]
fn downloads_missing_injected_directory_is_unavailable_not_real_home() {
    let s = DownloadsService::start(None, Arc::new(Record::default()), Pulse::default()).unwrap();
    let _guard = DownloadGuard(s.clone());
    wait("missing directory", || {
        s.current().unwrap().detail == "not-configured"
    });
    assert!(!s.current().unwrap().available);
    assert!(s.current().unwrap().items.is_empty());
}
#[test]
fn calendar_local_create_edit_delete_are_atomic_private_and_reload() {
    use std::os::unix::fs::MetadataExt;
    let dir = Scratch::new();
    let s = calendar(&dir, Duration::from_secs(1));
    s.apply(CalendarOp::Create {
        ics: ics("local", "Before"),
    })
    .unwrap();
    let path = dir.0.join("calendar-local.ics");
    let old = fs::File::open(&path).unwrap();
    assert_eq!(old.metadata().unwrap().mode() & 0o777, 0o600);
    s.apply(CalendarOp::Edit {
        source: CalendarSource::Local,
        uid: "local".into(),
        ics: ics("local", "After"),
    })
    .unwrap();
    assert_ne!(
        old.metadata().unwrap().ino(),
        fs::metadata(&path).unwrap().ino()
    );
    assert_eq!(agenda(&s, 0.).agenda[0].summary, "After");
    let reloaded = calendar(&dir, Duration::from_secs(1));
    assert_eq!(
        agenda(&reloaded, 0.).agenda[0].source,
        CalendarSource::Local
    );
    s.apply(CalendarOp::Delete {
        source: CalendarSource::Local,
        uid: "local".into(),
    })
    .unwrap();
    assert!(agenda(&s, 0.).agenda.is_empty());
    assert!(fs::read_to_string(path).unwrap().contains("END:VCALENDAR"));
}
#[test]
fn calendar_subscribed_events_cannot_be_edited_even_when_uid_collides() {
    let dir = Scratch::new();
    let s = calendar(&dir, Duration::from_secs(1));
    s.apply(CalendarOp::Create {
        ics: ics("same", "Local"),
    })
    .unwrap();
    let original = fs::read(dir.0.join("calendar-local.ics")).unwrap();
    assert!(s
        .apply(CalendarOp::Delete {
            source: CalendarSource::Subscription,
            uid: "same".into()
        })
        .is_err());
    assert!(s
        .apply(CalendarOp::Edit {
            source: CalendarSource::Subscription,
            uid: "same".into(),
            ics: ics("same", "Bad")
        })
        .is_err());
    assert_eq!(
        fs::read(dir.0.join("calendar-local.ics")).unwrap(),
        original
    );
}
#[tokio::test]
async fn calendar_subscription_loopback_merges_and_failure_keeps_stale_with_age() {
    let dir = Scratch::new();
    let server = CalendarFixture::start(ics("remote", "Subscribed"));
    secret(&dir, &server.url());
    let s = calendar(&dir, Duration::from_secs(1));
    s.apply(CalendarOp::Create {
        ics: ics("local", "Local"),
    })
    .unwrap();
    s.refresh(1000.).await.unwrap();
    let value = agenda(&s, 2000.);
    assert!(value.configured);
    assert!(!value.stale);
    assert_eq!(value.agenda.len(), 2);
    assert_eq!(value.age_ms, Some(1000.));
    assert!(
        value
            .agenda
            .iter()
            .find(|r| r.source == CalendarSource::Subscription)
            .unwrap()
            .read_only
    );
    server.set(Reply {
        status: 503,
        body: String::new(),
        slow: false,
        chunked: false,
    });
    assert!(s.refresh(3000.).await.is_err());
    let value = agenda(&s, 4000.);
    assert!(value.stale);
    assert_eq!(value.age_ms, Some(3000.));
    assert_eq!(value.agenda.len(), 2);
    assert_eq!(s.next_refresh_delay().unwrap(), Duration::from_secs(30));
    let loaded = calendar(&dir, Duration::from_secs(1));
    assert!(agenda(&loaded, 5000.).stale);
    assert_eq!(agenda(&loaded, 5000.).agenda.len(), 2);
}
#[tokio::test]
async fn calendar_secret_url_is_never_in_topic_or_error_or_cache() {
    let dir = Scratch::new();
    let server = CalendarFixture::start(ics("remote", "Normal"));
    let url = server.url();
    secret(&dir, &url);
    let s = calendar(&dir, Duration::from_secs(1));
    let rx = s.topic.subscribe();
    s.refresh(1000.).await.unwrap();
    let emitted = serde_json::to_string(&*rx.borrow()).unwrap();
    assert!(!emitted.contains(&url));
    assert!(!serde_json::to_string(&agenda(&s, 1000.))
        .unwrap()
        .contains(&url));
    assert!(!fs::read_to_string(dir.0.join("calendar-cache.json"))
        .unwrap()
        .contains(&url));
    server.set(Reply {
        status: 200,
        body: ics("remote", &url),
        slow: false,
        chunked: false,
    });
    let error = s.refresh(2000.).await.unwrap_err();
    assert!(!format!("{error:?}").contains(&url));
    assert!(!serde_json::to_string(&*rx.borrow()).unwrap().contains(&url));
}
#[tokio::test]
async fn calendar_body_limit_rejects_one_extra_byte_in_chunked_response() {
    let dir = Scratch::new();
    let mut body = ics("remote", "Cap");
    body.push_str(&" ".repeat(BODY_CAP - body.len()));
    let server = CalendarFixture::start(body.clone());
    secret(&dir, &server.url());
    let s = calendar(&dir, Duration::from_secs(2));
    s.refresh(1000.).await.unwrap();
    body.push(' ');
    server.set(Reply {
        status: 200,
        body,
        slow: false,
        chunked: true,
    });
    assert!(s.refresh(2000.).await.is_err());
    assert!(agenda(&s, 2000.).stale);
}
#[tokio::test]
async fn calendar_timeout_is_bounded_and_has_no_fabricated_last_success() {
    let dir = Scratch::new();
    let server = CalendarFixture::start(ics("remote", "Slow"));
    server.set(Reply {
        status: 200,
        body: ics("remote", "Slow"),
        slow: true,
        chunked: false,
    });
    secret(&dir, &server.url());
    let s = calendar(&dir, Duration::from_millis(50));
    let start = Instant::now();
    assert!(s.refresh(1000.).await.is_err());
    assert!(start.elapsed() < Duration::from_secs(1));
    let v = agenda(&s, 2000.);
    assert_eq!(v.updated_at, None);
    assert_eq!(v.age_ms, None);
    assert!(v.agenda.is_empty());
}
#[tokio::test]
async fn calendar_group_only_url_file_is_rejected_before_any_request() {
    use std::os::unix::fs::{MetadataExt, PermissionsExt};
    let dir = Scratch::new();
    let url = "https://invalid.test/private-secret-canary";
    secret(&dir, url);
    assert_eq!(
        fs::metadata(dir.0.join("calendar-secret-url"))
            .unwrap()
            .mode()
            & 0o777,
        0o600
    );
    fs::set_permissions(
        dir.0.join("calendar-secret-url"),
        fs::Permissions::from_mode(0o640),
    )
    .unwrap();
    let s = calendar(&dir, Duration::from_millis(50));
    assert!(s.refresh(1000.).await.is_err());
    assert!(!agenda(&s, 1000.).configured);
}

#[tokio::test]
async fn calendar_skip_settings_preserves_existing_subscription_and_local_events() {
    use monolith_core::contract::settings::{Settings, SettingsPatch};
    use serde_json::json;

    let dir = Scratch::new();
    let s = calendar(&dir, Duration::from_secs(2));
    // Skipping optional setup does not touch calendar-secret-url or block local events.
    let skipped = serde_json::from_value::<SettingsPatch>(json!({"calendarSetupSkipped": true}))
        .unwrap()
        .apply(&Settings::default())
        .unwrap();
    assert!(skipped.calendar_setup_skipped);
    s.apply(CalendarOp::Create {
        ics: ics("local-1", "Local dentist"),
    })
    .unwrap();
    assert!(!dir.0.join("calendar-secret-url").exists());
    let local_only = agenda(&s, 1000.);
    assert!(!local_only.configured);
    assert_eq!(local_only.agenda.len(), 1);
    assert_eq!(local_only.agenda[0].summary, "Local dentist");
    assert!(!local_only.agenda[0].read_only);

    // Connecting later via Settings keeps existing local events and adds subscription events.
    let server = CalendarFixture::start(ics("remote-1", "Team sync"));
    s.set_subscription(Some(server.url()), 2000.).await.unwrap();
    let connected = agenda(&s, 2000.);
    assert!(connected.configured);
    assert_eq!(connected.agenda.len(), 2);
    assert!(connected
        .agenda
        .iter()
        .any(|e| e.summary == "Local dentist"));
    assert!(connected.agenda.iter().any(|e| e.summary == "Team sync"));
}

#[tokio::test]
async fn calendar_serializes_disconnect_with_pending_refresh() {
    let dir = Scratch::new();
    let s = calendar(&dir, Duration::from_secs(5));
    let old = CalendarFixture::start(ics("old", "Old"));
    secret(&dir, &old.url());
    let (received, release) = old.hold_next();
    let refresh = tokio::spawn({
        let s = s.clone();
        async move { s.refresh(1000.).await }
    });
    tokio::time::timeout(Duration::from_secs(5), received)
        .await
        .unwrap()
        .unwrap();
    let disconnect = s.set_subscription(None, 2000.);
    tokio::pin!(disconnect);
    // Poll the edit up to its first suspension before releasing the old response.
    tokio::select! {
        biased;
        _ = &mut disconnect => panic!("disconnect overtook refresh"),
        () = std::future::ready(()) => release.send(()).unwrap(),
    }
    refresh.await.unwrap().unwrap();
    disconnect.await.unwrap();
    let current = agenda(&s, 2000.);
    assert!(!dir.0.join("calendar-secret-url").exists());
    assert!(!dir.0.join("calendar-cache.json").exists(), "{current:?}");
    assert!(!current.configured && !current.stale && current.updated_at.is_none());
    assert!(current.agenda.is_empty());
    assert!(agenda(&calendar(&dir, Duration::from_secs(1)), 2000.)
        .agenda
        .is_empty());
}

#[tokio::test]
async fn calendar_serializes_replacement_with_pending_rollback() {
    let dir = Scratch::new();
    let s = calendar(&dir, Duration::from_secs(5));
    let old = CalendarFixture::start(ics("old", "Old"));
    secret(&dir, &old.url());
    let bad = CalendarFixture::start("invalid".into());
    let next = CalendarFixture::start(ics("new", "New"));
    let (received, release) = bad.hold_next();
    let replace = tokio::spawn({
        let s = s.clone();
        let url = bad.url();
        async move { s.set_subscription(Some(url), 1000.).await }
    });
    tokio::time::timeout(Duration::from_secs(5), received)
        .await
        .unwrap()
        .unwrap();
    let edit = s.set_subscription(Some(next.url()), 2000.);
    tokio::pin!(edit);
    tokio::select! {
        biased;
        _ = &mut edit => panic!("edit overtook replacement"),
        () = std::future::ready(()) => release.send(()).unwrap(),
    }
    let (first, second) = tokio::join!(replace, edit);
    assert!(first.unwrap().is_err());
    second.unwrap();
    assert_eq!(agenda(&s, 2000.).agenda[0].uid, "new");
    assert!(fs::read_to_string(dir.0.join("calendar-secret-url")).unwrap() == next.url());
    assert_eq!(
        agenda(&calendar(&dir, Duration::from_secs(1)), 2000.).agenda[0].uid,
        "new"
    );
}

#[tokio::test]
async fn calendar_cancelled_replacement_preserves_working_feed() {
    let dir = Scratch::new();
    let s = calendar(&dir, Duration::from_secs(5));
    let old = CalendarFixture::start(ics("old", "Original"));
    s.set_subscription(Some(old.url()), 1000.).await.unwrap();
    let cache = dir.0.join("calendar-cache.json");
    let original = fs::read(&cache).unwrap();
    let bad = CalendarFixture::start("invalid".into());
    let (received, release) = bad.hold_next();
    let replace = tokio::spawn({
        let s = s.clone();
        let url = bad.url();
        async move { s.set_subscription(Some(url), 2000.).await }
    });
    tokio::time::timeout(Duration::from_secs(5), received)
        .await
        .unwrap()
        .unwrap();
    replace.abort();
    assert!(replace.await.unwrap_err().is_cancelled());
    release.send(()).unwrap();
    assert_eq!(agenda(&s, 2000.).agenda[0].uid, "old");
    assert_eq!(fs::read(cache).unwrap(), original);
    let reopened = calendar(&dir, Duration::from_secs(5));
    assert_eq!(agenda(&reopened, 2000.).agenda[0].uid, "old");
    assert!(
        fs::read_to_string(dir.0.join("calendar-secret-url")).unwrap() == old.url(),
        "cancelled edit replaced the saved URL"
    );
    reopened.refresh(3000.).await.unwrap();
    assert_eq!(agenda(&reopened, 3000.).agenda[0].uid, "old");
}

fn folded_calendar(url: &str) -> String {
    let split = url.len() - 5;
    let folded = format!("{}\r\n {}", &url[..split], &url[split..]);
    let today = jiff::Timestamp::now().strftime("%Y%m%d").to_string();
    let body = ics("remote", &folded).replace("20261031", &today);
    assert!(!body.contains(url));
    body
}

#[tokio::test]
async fn calendar_folded_url_is_rejected_before_caching() {
    let dir = Scratch::new();
    let s = calendar(&dir, Duration::from_secs(5));
    let server = CalendarFixture::start(ics("safe", "Safe"));
    let url = server.url();
    s.set_subscription(Some(url.clone()), 1000.).await.unwrap();
    let cache = dir.0.join("calendar-cache.json");
    let original = fs::read(&cache).unwrap();
    server.set(Reply {
        status: 200,
        body: folded_calendar(&url),
        slow: false,
        chunked: false,
    });
    let result = s.refresh(2000.).await;
    assert!(result.is_err(), "accepted folded credential");
    assert_eq!(fs::read(cache).unwrap(), original);
    assert_eq!(agenda(&s, 2000.).agenda[0].uid, "safe");
}

#[tokio::test]
async fn calendar_folded_previous_url_cannot_escape_through_replacement() {
    let dir = Scratch::new();
    let s = calendar(&dir, Duration::from_secs(5));
    let old = CalendarFixture::start(ics("safe", "Safe"));
    let url = old.url();
    s.set_subscription(Some(url.clone()), 1000.).await.unwrap();
    let next = CalendarFixture::start(folded_calendar(&url));
    let rx = s.topic.subscribe();
    let (received, release) = next.hold_next();
    let edit = tokio::spawn({
        let s = s.clone();
        let next_url = next.url();
        async move { s.set_subscription(Some(next_url), 2000.).await }
    });
    tokio::time::timeout(Duration::from_secs(5), received)
        .await
        .unwrap()
        .unwrap();
    let pending = agenda(&s, 2000.);
    release.send(()).unwrap();
    let result = edit.await.unwrap();
    assert_eq!(pending.agenda[0].uid, "safe");
    let now = jiff::Timestamp::now().as_second();
    let read = |svc: &CalendarService| svc.current(2000., now - 86400, now + 86400, 0).unwrap();
    let reload = calendar(&dir, Duration::from_secs(5));
    let leaked = [read(&s), rx.borrow().clone().unwrap(), read(&reload)]
        .map(|value| serde_json::to_string(&value).unwrap().contains(&url));
    assert_eq!(leaked, [false; 3], "current, topic, reload");
    assert!(result.is_err());
    assert_eq!(agenda(&reload, 2000.).agenda[0].uid, "safe");
}

#[tokio::test]
async fn calendar_folded_legacy_cache_is_checked_before_url_changes() {
    let dir = Scratch::new();
    let old = CalendarFixture::start(ics("old", "Original"));
    let url = old.url();
    secret(&dir, &url);
    let cached = serde_json::json!({"body": folded_calendar(&url), "fetchedAt": 1000.});
    private_file::write(
        &dir.0.join("calendar-cache.json"),
        &serde_json::to_vec(&cached).unwrap(),
        BODY_CAP,
    )
    .unwrap();
    let s = calendar(&dir, Duration::from_secs(5));
    assert!(!dir.0.join("calendar-cache.json").exists());
    let next = CalendarFixture::start("invalid".into());
    secret(&dir, &next.url());
    assert!(s.refresh(2000.).await.is_err());
    let now = jiff::Timestamp::now().as_second();
    let current = s.current(2000., now - 86400, now + 86400, 0).unwrap();
    assert!(
        !serde_json::to_string(&current).unwrap().contains(&url),
        "old URL returned after file change"
    );
    assert!(!serde_json::to_string(&*s.topic.subscribe().borrow())
        .unwrap()
        .contains(&url));
}
