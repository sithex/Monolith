"""One scratch config for both renderers; never read the user's settings."""
import json

SETTINGS = {
    'terminalScrollback': 4242, 'terminalCursorBlink': False, 'clickSounds': False,
    'hourFormat': 'h12', 'swipeNavigation': True, 'showDate': True, 'hoverDelay': 180,
    'displayBackend': 'x11',
}


def layout(plan):
    return {'version': 1, 'preset': {'custom': {'width': plan['width'], 'maxHeight': plan['height']}},
            'unchangedSizing': False, 'buttonDiameter': 40, 'gap': 10,
            'buttons': [dict(id=id_, side=side, slot=slot, action=action, label=None)
                        for id_, side, slot, action in (
                            ('apps', 'left', 0, 'appGrid'), ('timer', 'left', 1, 'timer'),
                            ('settings', 'right', 0, 'settings'), ('volume', 'right', 1, 'volume'),
                            ('nowplaying', 'bottom', 0, 'nowPlaying'))]}


def seed(config, data, plan):
    for directory, name, value in ((config, 'settings', SETTINGS), (config, 'appearance', plan['scheme']),
                                   (data, 'layout', layout(plan))):
        (directory / f'{name}.json').write_text(json.dumps(value) + '\n')


def verify(settings, snapshot, plan):
    actual = {k: settings.get(k) for k in SETTINGS}
    if actual != SETTINGS:
        raise ValueError(f'fixture settings differ: {actual!r} != {SETTINGS!r}')
    expected = layout(plan)
    expected.pop('unchangedSizing')
    preset = expected['preset']['custom']
    expected['preset'] = {'type': 'custom', **preset}
    for button in expected['buttons']:
        button['action'] = {'type': button['action']}
    if snapshot.get('unchangedSizing') is not False or snapshot.get('layout') != expected:
        raise ValueError(f'fixture layout differs: {snapshot!r} != {expected!r}')
    return {'settings': actual, 'layout': snapshot['layout'], 'unchangedSizing': False}
