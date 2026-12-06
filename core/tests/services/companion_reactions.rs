//! Companion reactions end-to-end on a private, scratch-only D-Bus bus:
//! `Arrived()` coalescing / backlog / replacement suppression, and `Opened()` closed→open edges.
#![cfg(target_os = "linux")]
#![allow(clippy::unwrap_used, clippy::expect_used)]

use crate::private_bus::PrivateBus;
use monolith_core::{
    contract::{
        island::{IslandMode, IslandView},
        settings::Settings,
    },
    error::IslandError,
    integrations::{
        notifications::{hub::Hub, linux_monitor::next, NotificationInput, NotificationSource},
        plasma::companion::{CompanionBus, OBJECT_PATH, REACTIONS_INTERFACE},
    },
    runtime::block_on,
    services::{autostart::Autostart, settings::SettingsService},
    state::{
        actor::{self, MonotonicClock, Sink, Snapshot},
        machine::{Effect, Intent},
    },
};
use std::{num::NonZeroUsize, sync::Arc, time::Duration};
use zbus::MessageStream;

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
