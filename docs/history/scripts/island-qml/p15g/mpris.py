#!/usr/bin/env python3
"""A paused MPRIS player on the harness's private session bus."""
import os
from pathlib import Path
import sys

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

PLAYER = 'org.mpris.MediaPlayer2.Player'
ROOT = 'org.mpris.MediaPlayer2'


class Fixture(dbus.service.Object):
    def __init__(self, name, artwork):
        super().__init__(name, '/org/mpris/MediaPlayer2')
        self.props = {
            'PlaybackStatus': dbus.String('Paused'), 'Position': dbus.Int64(3_000_000),
            'CanControl': dbus.Boolean(False),
            'Metadata': dbus.Dictionary({
                'mpris:trackid': dbus.ObjectPath('/p15g/track/1'),
                'mpris:length': dbus.Int64(180_000_000),
                'mpris:artUrl': dbus.String(artwork.as_uri()),
                'xesam:title': dbus.String('P15-G album art fixture'),
                'xesam:album': dbus.String('Private KWin'),
                'xesam:artist': dbus.Array(['Monolith'], signature='s'),
            }, signature='sv'),
        }

    @dbus.service.method('org.freedesktop.DBus.Properties', in_signature='s', out_signature='a{sv}')
    def GetAll(self, interface):
        return self.props if interface == PLAYER else {'Identity': 'P15G'} if interface == ROOT else {}

    @dbus.service.method('org.freedesktop.DBus.Properties', in_signature='ss', out_signature='v')
    def Get(self, interface, name):
        return self.GetAll(interface)[name]


def main():
    runtime = Path(os.environ['XDG_RUNTIME_DIR']).resolve(strict=True)
    address = os.environ['DBUS_SESSION_BUS_ADDRESS']
    art = Path(sys.argv[1]).resolve(strict=True)
    if not (runtime.parent.name.startswith('p15g-') and runtime.name == 'rt' and
            address == f'unix:path={runtime.parent}/bus' and art.parent == runtime):
        raise RuntimeError('refusing non-private MPRIS fixture')
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    conn = dbus.bus.BusConnection(address)
    name = dbus.service.BusName(ROOT + '.p15g', bus=conn, do_not_queue=True)
    obj = Fixture(name, art)
    print('P15G_MPRIS_READY', flush=True)
    try:
        GLib.MainLoop().run()
    finally:
        obj.remove_from_connection()


if __name__ == '__main__':
    main()
