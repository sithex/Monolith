//! PlasmaShell panel discovery over zbus, on a private, scratch-only bus.
//!
//! A fake `org.kde.plasmashell` proves the exact same script text is sent to
//! `evaluateScript`, that its reply is parsed into the same panel data, and that a missing
//! or hung plasmashell is a bounded error (the old qdbus spawn was bounded at 3 s).
#![cfg(target_os = "linux")]
#![allow(clippy::unwrap_used, clippy::expect_used)]

use crate::private_bus::PrivateBus;
use monolith_core::{
    error::ErrorCode,
    integrations::{
        dbus_util,
        plasma::anchor::{anchor_from_data, query_panels, DISCOVERY_SCRIPT, PLASMASHELL},
    },
};
use serde_json::json;
use std::{
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};
use zbus::Connection;

/// What the real script prints for the panel the unit tests also model.
const PANELS: &str = r#"[{"id":4,"x":1920,"y":0,"height":32,"location":"top","widgets":[{"id":42,"type":"local.hermes.island.notch3","x":1200,"width":160,"height":28,"y":2}]}]"#;

struct FakeShell {
    log: Arc<Mutex<Vec<String>>>,
    reply: String,
    delay: Option<Duration>,
}

#[zbus::interface(name = "org.kde.PlasmaShell")]
impl FakeShell {
    #[zbus(name = "evaluateScript")]
    async fn evaluate_script(&self, script: String) -> String {
        self.log.lock().unwrap().push(script);
        if let Some(delay) = self.delay {
            tokio::time::sleep(delay).await;
        }
        self.reply.clone()
    }
}

async fn fake_shell(
    address: &str,
    log: Arc<Mutex<Vec<String>>>,
    reply: &str,
    delay: Option<Duration>,
) -> Connection {
    zbus::connection::Builder::address(address)
        .name(PLASMASHELL)
        .serve_at(
            "/PlasmaShell",
            FakeShell {
                log,
                reply: reply.into(),
                delay,
            },
        )
        .build()
        .await
        .unwrap()
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn panel_discovery_sends_the_same_script_and_parses_the_reply() {
    let bus = PrivateBus::start("anchor-discovery");
    let log: Arc<Mutex<Vec<String>>> = Default::default();
    let _shell = fake_shell(&bus.address(), log.clone(), PANELS, None).await;
    let connection = dbus_util::connect(&bus.address()).await.unwrap();

    let panels = query_panels(&connection).await.unwrap();
    assert_eq!(*log.lock().unwrap(), [DISCOVERY_SCRIPT.to_owned()]);

    let outputs = json!({"outputs":[{"connected":true,"enabled":true,"priority":1,"name":"DP-1","pos":{"x":1920,"y":0},"size":{"width":2560,"height":1440}}]});
    let anchor = anchor_from_data(&outputs, &panels).unwrap();
    assert_eq!(anchor.panel, 4);
    assert_eq!(anchor.widget, 42);
    assert_eq!(anchor.center, 3200.0);
    assert_eq!(anchor.pill.x, 3120.0);
    assert_eq!(anchor.pill.y, 2.0);
    assert_eq!(anchor.pill.width, 160.0);
    assert_eq!(anchor.pill.height, 28.0);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn missing_or_hung_plasmashell_is_a_bounded_error() {
    let bus = PrivateBus::start("anchor-errors");
    let connection = dbus_util::connect(&bus.address()).await.unwrap();

    // Nobody owns org.kde.plasmashell: the old qdbus spawn failed; this is an Err too.
    assert!(query_panels(&connection).await.is_err());

    // A plasmashell that never answers: the per-call bound ends it well under 4 s.
    let log: Arc<Mutex<Vec<String>>> = Default::default();
    let _shell = fake_shell(&bus.address(), log, PANELS, Some(Duration::from_secs(30))).await;
    let started = Instant::now();
    let error = query_panels(&connection).await.unwrap_err();
    assert_eq!(error.code, ErrorCode::Timeout);
    assert!(started.elapsed() < Duration::from_secs(4));
}
