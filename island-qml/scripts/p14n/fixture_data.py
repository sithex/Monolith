"""Identical notification inputs for the private Qt and Tauri probes."""


def note(uid, app, title, body, *, source='system', urgency='normal', actions=()):
    return dict(id=uid, appName=app, title=title, body=body, iconPng=None, source=source,
                urgency=urgency, actions=[dict(key=k, label=v) for k, v in actions],
                progress=None, receivedAt=1796006000000, canInvokeActions=bool(actions), rev=1)


def popup(n, remaining=None):
    return dict(notification=n, ttlMs=6500, remainingMs=remaining, paused=remaining is not None)


COLOUR = popup(note('c', 'Colour picker', 'Copied #12ab34', 'The colour is on your clipboard.', source='alert', urgency='low'))
PLAIN = popup(note('m', 'Mail', 'New message from Sam', 'First line\nSecond line', actions=(('open', 'Open'), ('inline-reply', 'Reply'))), 4200)
CRITICAL = popup(note('s', 'Calendar', 'Standup in 5 minutes', None, urgency='critical'))
FAILURE = popup(note('f', 'Colour picker', "Couldn't pick a colour", 'Fixture picker failure', source='alert', urgency='low'), 4000)
POPUPS = {'colour': [COLOUR], 'plain': [PLAIN], 'critical': [CRITICAL], 'picker_failure': [FAILURE],
          'stack': [COLOUR, PLAIN, CRITICAL, FAILURE], 'banner': [PLAIN, CRITICAL]}


def prompt(name, kind, text, choices, **fields):
    return dict(id=name, kind=kind, text=text, textTruncated=False, description='', answerable=True,
                answered=False, note=None, more=0, choices=[dict(id=k, label=v, style=s) for k,v,s in choices]) | fields


APPROVALS = {
    'approval_waiting': dict(waitingUnknown=True, prompt=None),
    'approval_prompt': dict(waitingUnknown=False, prompt=prompt('copy-fixture', 'approval', 'printf "fixture only"',
                            [('once', 'Once', 'once'), ('session', 'Session', 'session'),
                             ('always', 'Always', 'always'), ('deny', 'Deny', 'deny')], more=2)),
    'approval_clarify': dict(waitingUnknown=False, prompt=prompt('clarify-fixture', 'clarify', 'Which colour?',
                             [('1', 'Green', 'choice'), ('2', 'Blue', 'choice')])),
    'approval_readonly': dict(waitingUnknown=False, prompt=prompt('readonly-fixture', 'approval', 'Read-only fixture', [],
                              answerable=False, note='Open the terminal to answer this')),
}