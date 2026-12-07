"""Source-level private KWin probe of real ViewPager / Settings / Notifications UI."""
import json
import re
import shutil
import sys
import time


def prepare(root, app, scripts, module, rev):
    # Local QML graph only; no source or resource changes to shared test fixtures.
    src = module / 'qml'
    shutil.copytree(app, src)
    shutil.copy(scripts / 'GearProbe.qml', src)
    if rev:
        import subprocess
        (src / 'ViewPager.qml').write_bytes(subprocess.check_output(
            ['git', 'show', f'{rev}:island-qml/qml/ViewPager.qml'], cwd=app))
    theme = module / 'Theme.qml'
    defaults = {
        'is_light': 'false', 'translucent': 'false', 'scheme_id': '"skin"', 'scheme_label': '"Skin"',
        'v_stroke_hi': 'border', 'primary': 'text', 'raised': 'surface', 'v_fill_low': 'v_fill_soft',
    }
    theme.write_text(theme.read_text().rstrip().removesuffix('}') + '\n'
                     + '\n'.join(f'property var {k}: {v}' for k, v in defaults.items())
                     + '\nfunction schemes_json() { return "[]" }'
                       '\nfunction glyph_paths_json(name, active) { return "[]" }\n}')
    with (module / 'qmldir').open('a') as f:
        f.write('singleton Shell 1.0 Shell.qml\nIslandIcon 1.0 qml/IslandIcon.qml\n')
    (module / 'Shell.qml').write_text('''pragma Singleton
import QtQuick
QtObject {
    property string view: "notifications"
    property string view_label: view
    property string view_icon: "bell"
    property string mode: "large"
    property bool has_native_pill: false
    property bool is_home: false
    property bool show_transport: false
    property bool playing: false
    property bool game_mode: false
    property real stage_offset_x: 0
    function select_view(name) { view = name }
    function view_labels_json() { return "{}" }
    function report_content_size(w, h, ready) {}
    function release_caches() {}
    function go_back() { select_view("notifications") }
    function begin_drag(x, y, at) {}
    function update_drag(x, y, at) {}
    function end_drag(x, y, cancel) {}
}
''')
    backend = module / 'Backend.qml'
    backend.write_text(backend.read_text().replace('"p14n-component"', '"p8-render"'))
    return src / 'GearProbe.qml'


def check(app, seat, stream):
    import subprocess
    for label in ('cold', 'warm'):
        mark = json.loads(stream(app, r'P14N_GEAR_CLICK (.+)', 8))
        assert mark['label'] == label, mark
        for event in (f"move {mark['x']} {mark['y']}", 'press', 'release'):
            at = time.time_ns() // 1_000_000
            print(f'P14N_GEAR_INPUT {label} {at} {event}', flush=True)
            seat.stdin.write((event + '\n').encode())
            stream(seat, r'P5_SEAT_ACK \d+')
        try:
            landed = json.loads(stream(app, r'P14N_GEAR_LANDED (.+)', 3))
        except (AssertionError, TimeoutError, subprocess.TimeoutExpired) as exc:
            raise AssertionError(f'{label}: gear did not focus and highlight notificationsEnabled') from exc
        assert landed['label'] == label and landed['row'] == 'notificationsEnabled', landed
        assert landed['focused'] and landed['highlight'] and 0 <= landed['at'] - at < 1200, landed
        print(f"P14N_GEAR_RESULT {label} {landed['at'] - at}ms {landed}", flush=True)
    stream(app, r'P14N_GEAR_PASS', 5)
    assert app.wait(timeout=5) == 0
