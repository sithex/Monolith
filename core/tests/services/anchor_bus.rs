//! Verify that the same dispatch produces identical replies over D-Bus and a scratch socket.
#![cfg(target_os = "linux")]
#![allow(clippy::unwrap_used)]
use crate::private_bus::PrivateBus;
use monolith_core::{
    integrations::plasma::{
        companion::{CompanionBus, BUS_NAME},
        panel_socket::{
            anchor_bus::{AnchorDispatch, AnchorRegistration, INTERFACE, OBJECT_PATH},
            PanelCommand, PanelSocket,
        },
    },
    runtime::block_on,
    singleton::InstanceGuard,
};
use serde_json::json;
use std::{
    io::{BufRead, BufReader, Write},
    os::unix::net::UnixStream,
    sync::{mpsc, Arc},
    time::Duration,
};

#[test]
fn anchor_methods_match_the_socket_wire_json_and_dispatch() {
    let bus = PrivateBus::start("anchor");
    let mut instance = InstanceGuard::acquire(&bus.root.join("panel")).unwrap();
    let (tx, rx) = mpsc::channel();
    let dispatch: Arc<AnchorDispatch> = Arc::new(move |command| {
        tx.send(command)?;
        if command == PanelCommand::PinAt(99) {
            anyhow::bail!("Actor queue full");
        }
        let mut reply = json!({"online": true, "mode": "idle", "background": "#123456"});
        if matches!(command, PanelCommand::PinAt(_)) {
            reply["ok"] = json!(true);
        }
        Ok(reply)
    });
    let registration = AnchorRegistration::attach(dispatch.clone()).unwrap();
    let mut socket = PanelSocket::start(&mut instance, move |command| dispatch(command)).unwrap();
    let address = bus.address();
    let _island = block_on(CompanionBus::start_at(&address, None)).unwrap();
    let notch = block_on(zbus::connection::Builder::address(address.as_str()).build()).unwrap();
    let bus_reply = |method, id: Option<&str>| {
        let reply = match id {
            Some(id) => block_on(notch.call_method(
                Some(BUS_NAME),
                OBJECT_PATH,
                Some(INTERFACE),
                method,
                &(id,),
            )),
            None => block_on(notch.call_method(
                Some(BUS_NAME),
                OBJECT_PATH,
                Some(INTERFACE),
                method,
                &(),
            )),
        };
        reply.unwrap().body().deserialize::<String>().unwrap()
    };

    let socket_reply = |line: &str| {
        let mut client = UnixStream::connect(instance.socket_path()).unwrap();
        client
            .set_read_timeout(Some(Duration::from_secs(3)))
            .unwrap();
        client.write_all(line.as_bytes()).unwrap();
        let mut reply = String::new();
        BufReader::new(client).read_line(&mut reply).unwrap();
        reply.strip_suffix('\n').unwrap().to_owned()
    };
    let compare_reply = |method, socket_line: &str, result: String, command| {
        assert_eq!(result, socket_reply(socket_line), "{method}");
        assert_eq!(rx.recv_timeout(Duration::from_secs(1)).unwrap(), command);
        assert_eq!(rx.recv_timeout(Duration::from_secs(1)).unwrap(), command);
        assert!(rx.try_recv().is_err());
    };
    for (method, socket_line, command) in [
        ("Status", "status\n", PanelCommand::Status),
        ("Moved", "moved\n", PanelCommand::Moved),
    ] {
        compare_reply(method, socket_line, bus_reply(method, None), command);
    }
    for (id, command) in [("4294967295", u32::MAX), ("00042", 42), ("99", 99)] {
        compare_reply(
            "Pin",
            &format!("pin {id}\n"),
            bus_reply("Pin", Some(id)),
            PanelCommand::PinAt(command),
        );
    }
    let oversized_id = format!("{}1", "0".repeat(59));
    for id in [
        "",
        "0",
        "-42",
        "4294967296",
        "４２",
        "2\nquit",
        &oversized_id,
    ] {
        let reply = bus_reply("Pin", Some(id));
        assert_eq!(reply, r#"{"ok":false}"#);
        assert_eq!(reply, socket_reply(&format!("pin {id}\n")));
        assert!(rx.try_recv().is_err());
    }
    drop(registration);
    let reply = bus_reply("Status", None);
    assert_eq!(reply, r#"{"ok":false}"#);
    assert!(rx.try_recv().is_err());
    socket.shutdown().unwrap();
    instance.shutdown().unwrap();
}
