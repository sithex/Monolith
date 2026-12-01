#!/usr/bin/env python3
"""Minimal freedesktop notification owner for probe.py's private session bus."""
import os
from pathlib import Path
import re
import time

from gi.repository import Gio, GLib

runtime = Path(os.environ['XDG_RUNTIME_DIR']).resolve(strict=True)
assert runtime.name == 'rt' and runtime.parent.name.startswith('p14n-probe-'), runtime
assert os.environ['DBUS_SESSION_BUS_ADDRESS'] == f'unix:path={runtime.parent}/bus'
conn = Gio.bus_get_sync(Gio.BusType.SESSION)
path = '/org/freedesktop/Notifications'
name = 'org.freedesktop.Notifications'
methods = {
    name: {'Notify': ('susssasa{sv}i', 'u'), 'Inhibit': ('ssa{sv}', 'u'),
           'UnInhibit': ('u', ''), 'CloseNotification': ('u', ''),
           'GetServerInformation': ('', 'ssss')},
    'org.kde.NotificationManager': {'InvokeAction': ('us', '')},
}


def fields(sig):
    return re.findall(r'a\{sv\}|as|[sui]', sig)


def schema(interface, entries):
    xml = f'<node><interface name="{interface}">'
    for method, (inputs, outputs) in entries.items():
        xml += f'<method name="{method}">'
        for direction, sig in [('in', inputs), ('out', outputs)]:
            xml += ''.join(f'<arg type="{t}" direction="{direction}"/>' for t in fields(sig))
        xml += '</method>'
    return Gio.DBusNodeInfo.new_for_xml(xml + '</interface></node>')


serial = 0


def handle(bus, _sender, _path, _interface, method, params, call):
    global serial
    args = params.unpack()
    print(f'P14N_OWNER {time.time_ns() // 1_000_000} {method} {args}', flush=True)
    if method == 'Notify':
        serial += 1
        call.return_value(GLib.Variant('(u)', (args[1] or serial,)))
    elif method == 'Inhibit':
        call.return_value(GLib.Variant('(u)', (47,)))
    elif method == 'GetServerInformation':
        call.return_value(GLib.Variant('(ssss)', ('p14n-fixture', 'Monolith', '1', '1.2')))
    else:
        call.return_value(None)
        if method in ('InvokeAction', 'CloseNotification'):
            bus.emit_signal(None, path, name,
                            'ActionInvoked' if method == 'InvokeAction' else 'NotificationClosed',
                            GLib.Variant('(us)' if method == 'InvokeAction' else '(uu)',
                                         args if method == 'InvokeAction' else (args[0], 3)))


for interface, entries in methods.items():
    info = schema(interface, entries)
    conn.register_object(path, info.interfaces[0], handle, None, None)
winner = conn.call_sync('org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus',
                        'RequestName', GLib.Variant('(su)', (name, 4)), GLib.VariantType('(u)'),
                        Gio.DBusCallFlags.NONE, 2000, None)
assert winner.unpack() == (1,), winner
print('P14N_OWNER_READY', flush=True)
GLib.MainLoop().run()
