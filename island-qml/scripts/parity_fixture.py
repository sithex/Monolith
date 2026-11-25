"""One scratch config for both renderers; never read the user's settings."""
import json

# contract/modules.rs: default ordering and configs, with the same visible
# modules as parity_data's launcher fixture (including bottom Now Playing).
MODULE_IDS = ('terminal', 'monitor', 'ai', 'agent-tracker', 'settings', 'notifications', 'clipboard',
              'music', 'timer', 'calendar', 'scratchpad', 'downloads', 'mixer', 'brightness',
              'update-badge', 'shelf', 'quick-toggles', 'system-tiles', 'autoclicker')
MODULE_CONFIGS = {
    'terminal': {'fontSize': 13.0},
    'notifications': {'systemNotificationMirror': False, 'toastTtlMs': 6000.0, 'redactBodies': False, 'dnd': False},
    'clipboard': {'historySize': 100.0, 'persist': False},
    'music': {'lyrics': True, 'equalizer': True, 'equalizerBands': 16},
}
REGISTRY = {'version': 2, 'modules': [
    dict(id=id_, enabled=i < 15, order=i,
         config={'type': id_.split('-')[0] + ''.join(s.title() for s in id_.split('-')[1:]),
                 **MODULE_CONFIGS.get(id_, {})})
    for i, id_ in enumerate(MODULE_IDS)]}

SETTINGS = {
    'terminalScrollback': 4242, 'terminalCursorBlink': False, 'clickSounds': False,
    'hourFormat': 'h12', 'swipeNavigation': True, 'showDate': True, 'hoverDelay': 180,
    'displayBackend': 'x11', 'moduleRegistry': REGISTRY,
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
