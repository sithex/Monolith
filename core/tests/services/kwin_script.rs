//! Companion KWin script lifecycle over zbus, on a private, scratch-only bus.
//!
//! A fake KWin proves the load path is the same three calls the old `qdbus` spawns made
//! (`unloadScript` → `loadDeclarativeScript` with the same path/name → `run` on the
//! returned id), and that a missing or refusing KWin fails like the old "qdbus failed" path.
#![cfg(target_os = "linux")]
#![allow(clippy::unwrap_used, clippy::expect_used)]

use crate::private_bus::PrivateBus;
use monolith_core::integrations::plasma::companion::{CompanionBus, SCRIPT_NAME};
use std::sync::{Arc, Mutex};
use zbus::Connection;

type Log = Arc<Mutex<Vec<String>>>;

struct FakeScripting {
    log: Log,
    paths: Arc<Mutex<Vec<String>>>,
    refuse: bool,
}

#[zbus::interface(name = "org.kde.kwin.Scripting")]
impl FakeScripting {
    #[zbus(name = "unloadScript")]
    async fn unload_script(&self, name: String) -> bool {
        self.log.lock().unwrap().push(format!("unload {name}"));
        true
    }
    #[zbus(name = "loadDeclarativeScript")]
    async fn load_declarative_script(&self, path: String, name: String) -> i32 {
        let body = std::fs::read_to_string(&path).unwrap_or_default();
        assert!(
            body.contains("onCursorPosChanged"),
            "the real companion script is passed"
        );
        self.paths.lock().unwrap().push(path);
        self.log.lock().unwrap().push(format!("load {name}"));
        if self.refuse {
            -1
        } else {
            7
        }
    }
}

struct FakeScript {
    log: Log,
}

#[zbus::interface(name = "org.kde.kwin.Script")]
impl FakeScript {
    #[zbus(name = "run")]
    async fn run(&self) {
        self.log.lock().unwrap().push("run".into());
    }
}

async fn fake_kwin(
    address: &str,
    log: Log,
    paths: Arc<Mutex<Vec<String>>>,
    refuse: bool,
) -> Connection {
    zbus::connection::Builder::address(address)
        .name("org.kde.KWin")
        .serve_at(
            "/Scripting",
            FakeScripting {
                log: log.clone(),
                paths,
                refuse,
            },
        )
        .serve_at("/Scripting/Script7", FakeScript { log })
        .build()
        .await
        .unwrap()
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn companion_script_loads_unloads_and_runs_over_zbus() {
    let bus = PrivateBus::start("kwin-script");
    let address = bus.address();
    let log: Log = Default::default();
    let paths = Arc::new(Mutex::new(Vec::new()));
    let kwin = fake_kwin(&address, log.clone(), paths.clone(), false).await;
    let companion = CompanionBus::start_at(&address, None).await.unwrap();
    let dir = bus.root.join("run/monolith");

    companion.load_script_in(dir.clone()).await.unwrap();
    assert_eq!(
        *log.lock().unwrap(),
        vec![
            format!("unload {SCRIPT_NAME}"),
            format!("load {SCRIPT_NAME}"),
            "run".to_owned(),
        ]
    );
    // The same file path and plugin name as the old qdbus load.
    assert_eq!(
        paths.lock().unwrap().as_slice(),
        [dir.join("companion-gaze.qml").to_str().unwrap()]
    );
    assert!(dir.join("companion-gaze.qml").is_file());

    companion.unload_script().await.unwrap();
    assert_eq!(
        log.lock().unwrap().last().unwrap(),
        &format!("unload {SCRIPT_NAME}")
    );

    // KWin gone: the old "qdbus failed" path was an Err; so is this one.
    drop(kwin);
    assert!(companion.load_script_in(dir).await.is_err());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn refused_script_is_an_error_and_never_runs() {
    let bus = PrivateBus::start("kwin-script-refuse");
    let address = bus.address();
    let log: Log = Default::default();
    let paths = Arc::new(Mutex::new(Vec::new()));
    let _kwin = fake_kwin(&address, log.clone(), paths, true).await;
    let companion = CompanionBus::start_at(&address, None).await.unwrap();

    let error = companion
        .load_script_in(bus.root.join("run/monolith"))
        .await
        .unwrap_err();
    assert!(error.to_string().contains("refused"), "{error}");
    assert!(!log.lock().unwrap().iter().any(|line| line == "run"));
}
