#!/usr/bin/env python3
"""First real layer-shell buffer on a delayed notch's output, without any toggle."""
import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'p13c'))
from bench import SharedCompositor, WT, build_recorder, wait_for


def first_map(log):
    outputs, layers, attached = {}, {}, set()
    for line in log.splitlines():
        if m := re.search(r'wl_output#(\d+)\.name\("([^"]+)"\)', line):
            outputs[m[1]] = m[2]
        # The baseline maps before attach_root_window can set the scope, so it
        # appears as LayerShellQt's default "window" on the wire.
        if m := re.search(r'get_layer_surface\(new id zwlr_layer_surface_v1#\d+, wl_surface#(\d+), (.*?), \d+, "(?:window|hermes-island)"\)', line):
            layers[m[1]] = m[2]
        if m := re.search(r'wl_surface#(\d+)\.attach\(wl_buffer#\d+,', line):
            attached.add(m[1])
        if m := re.search(r'wl_surface#(\d+)\.commit\(', line):
            if m[1] in attached and m[1] in layers:
                output = layers[m[1]]
                return outputs.get(output.removeprefix('wl_output#'), output)
    return None


def run(comp, binary):
    root = comp.root
    env = {**comp.wl_env, 'QT_QPA_PLATFORM': 'wayland'}
    outputs = wait_for('two virtual KWin outputs', lambda: json.loads(subprocess.check_output(
        ['kscreen-doctor', '-j'], env=env, stderr=subprocess.DEVNULL))['outputs'])
    assert len(outputs) == 2, outputs
    first, second = sorted(outputs, key=lambda o: (o['pos']['x'], o['pos']['y']))
    assert first['pos'] != second['pos'], outputs
    comp.seat(f"move {first['pos']['x'] + 100} {first['pos']['y'] + 100}")
    # Tauri's parser takes priority=1 from KScreen. Make the second physical output
    # the configured primary without mutating any compositor output configuration.
    first['priority'], second['priority'] = 2, 1
    (root / 'outputs.json').write_text(json.dumps({'outputs': outputs}))
    target = second['name']
    x, y = second['pos']['x'], second['pos']['y']
    panels = [{'id': 7, 'x': x, 'y': y, 'screenX': x, 'screenY': y, 'location': 'top',
               'height': 32, 'widgets': [{'id': 42, 'type': 'local.hermes.island.notch3',
                                         'x': 490, 'y': 0, 'width': 300, 'height': 32}]}]
    helpers = root / 'bin'
    helpers.mkdir()
    for name, script in {
        'kscreen-doctor': 'exec /usr/bin/cat "$P14S_FIXTURE/outputs.json"',
        'qdbus6': 'if [ "$1" != org.kde.plasmashell ]; then exit 1; fi\n'
                  'printf "attempt\\n" >> "$P14S_FIXTURE/attempts"\n'
                  'if [ -f "$P14S_FIXTURE/panels.json" ]; then exec /usr/bin/cat "$P14S_FIXTURE/panels.json"; fi\n'
                  'printf "[]\\n"',
    }.items():
        path = helpers / name
        path.write_text('#!/bin/sh\n' + script + '\n')
        path.chmod(0o700)
    for d in ('appdata', 'appcfg', 'apprt'):
        (root / d).mkdir()
    env.update(PATH=f'{helpers}:/usr/bin:/bin', XDG_CURRENT_DESKTOP='KDE',
               WAYLAND_DEBUG='client', RUST_LOG='info', P14S_FIXTURE=str(root),
               MONOLITH_REPO_ROOT=str(WT), MONOLITH_DATA_DIR=str(root / 'appdata'),
               MONOLITH_CONFIG_DIR=str(root / 'appcfg'), MONOLITH_RUNTIME_DIR=str(root / 'apprt'))
    comp._assert_private_env(env)
    proc = comp.spawn('island', [str(binary), '--ui', 'island'], env)
    log_path = comp.out / 'island.log'
    read_log = lambda: log_path.read_text(errors='replace')
    # Let the bounded startup discoverer exhaust its budget. Release the anchor only
    # on observing the panel socket (the host runs) and with no input sent to the app.
    wait_for('startup exhausted without the anchor', lambda: (root / 'apprt/panel.sock').exists(), 45)
    assert (root / 'attempts').read_text().count('attempt\n') >= 2
    temp = root / 'panels.tmp'
    temp.write_text(json.dumps(panels))
    temp.rename(root / 'panels.json')
    actual = wait_for('first committed island buffer', lambda: first_map(read_log()) or proc.poll(), 15)
    print(f'active={first["name"]} target={target} first_mapped={actual}', flush=True)
    assert actual == target, f'first island buffer mapped on {actual}, expected {target}'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--binary', type=Path, required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    build_recorder()
    comp = SharedCompositor(args.out, 'startup', prefix='p14s', outputs=2)
    try:
        comp.start()
        run(comp, args.binary.resolve())
    finally:
        comp.stop()


if __name__ == '__main__':
    main()
