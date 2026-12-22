//! Companion KWin script lifecycle over zbus, on a private, scratch-only bus.
//!
//! A fake KWin proves the load path (`unloadScript` → `loadDeclarativeScript` with the private
//! file and plugin name → `start`), that a script starts even when KWin hands out a number
//! another script still holds, and that a missing or refusing KWin is an error.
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
    #[zbus(name = "start")]
    async fn start(&self) {
        self.log.lock().unwrap().push("start".into());
    }
}

/// One script the fake KWin holds; `id` is the number in its `/Scripting/Script<id>` path.
struct Loaded {
    name: String,
    id: usize,
    started: bool,
}

type Scripts = Arc<Mutex<Vec<Loaded>>>;

/// KWin 6's own numbering: a new script's id is the number of scripts loaded at that moment, so
/// it can repeat one still in use. The object path then stays with the script that had it first.
struct NumberingScripting {
    scripts: Scripts,
}

#[zbus::interface(name = "org.kde.kwin.Scripting")]
impl NumberingScripting {
    #[zbus(name = "unloadScript")]
    async fn unload_script(&self, name: String) -> bool {
        let mut scripts = self.scripts.lock().unwrap();
        let before = scripts.len();
        scripts.retain(|script| script.name != name);
        scripts.len() != before
    }
    #[zbus(name = "loadDeclarativeScript")]
    async fn load_declarative_script(&self, _path: String, name: String) -> i32 {
        let mut scripts = self.scripts.lock().unwrap();
        let id = scripts.len();
        scripts.push(Loaded {
            name,
            id,
            started: false,
        });
        i32::try_from(id).unwrap()
    }
    #[zbus(name = "start")]
    async fn start(&self) {
        for script in self.scripts.lock().unwrap().iter_mut() {
            script.started = true;
        }
    }
}

/// The object at `/Scripting/Script<id>`: reaches only the first script that got this number.
struct NumberedScript {
    id: usize,
    scripts: Scripts,
}

#[zbus::interface(name = "org.kde.kwin.Script")]
impl NumberedScript {
    #[zbus(name = "run")]
    async fn run(&self) {
        let mut scripts = self.scripts.lock().unwrap();
        if let Some(script) = scripts.iter_mut().find(|script| script.id == self.id) {
            script.started = true;
        }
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
        .serve_at("/Scripting", FakeScripting { log, paths, refuse })
        .build()
        .await
        .unwrap()
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn companion_script_loads_starts_and_unloads_over_zbus() {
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
            "start".to_owned(),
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
async fn refused_script_is_an_error_and_never_starts() {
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
    assert!(!log.lock().unwrap().iter().any(|line| line == "start"));
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn reloaded_script_starts_when_its_number_is_still_taken() {
    let bus = PrivateBus::start("kwin-script-number");
    let address = bus.address();
    let loaded = |name: &str, id| Loaded {
        name: name.to_owned(),
        id,
        started: true,
    };
    // An earlier island's companion script is still loaded, with another script after it. Once
    // it is unloaded two scripts remain, so the new copy gets number 2, which "after" holds.
    let scripts: Scripts = Arc::new(Mutex::new(vec![
        loaded("before", 0),
        loaded(SCRIPT_NAME, 1),
        loaded("after", 2),
    ]));
    let mut kwin = zbus::connection::Builder::address(address.as_str())
        .name("org.kde.KWin")
        .serve_at(
            "/Scripting",
            NumberingScripting {
                scripts: scripts.clone(),
            },
        );
    for id in 0..3 {
        kwin = kwin.serve_at(
            format!("/Scripting/Script{id}"),
            NumberedScript {
                id,
                scripts: scripts.clone(),
            },
        );
    }
    let _kwin = kwin.build().await.unwrap();
    let companion = CompanionBus::start_at(&address, None).await.unwrap();

    companion
        .load_script_in(bus.root.join("run/monolith"))
        .await
        .unwrap();

    let scripts = scripts.lock().unwrap();
    let ours = scripts.iter().find(|s| s.name == SCRIPT_NAME).unwrap();
    assert_eq!(ours.id, 2, "the number really is taken twice");
    assert!(ours.started, "the reloaded companion script was started");
}
