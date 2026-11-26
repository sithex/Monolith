#!/usr/bin/env python3
"""Shared synthetic parity data for the Tauri UI (test-only) and the QML port (P9a).

Nothing in island-tauri/ or the QML app changes.  Two Tauri routes are used, both from inside the
scratch webview via the existing test control `ev(<ONE JS expression>)`:

  1. PUSH topics  -> `__TAURI_INTERNALS__.invoke('plugin:event|emit', {event, payload})`.
     The island window has `core:event:default` (capabilities/island.json), which includes emit, so
     the real `listen()` stores (appStores, launcherStore, mediaStore, notifications, ...) receive the
     payload exactly as if the backend had sent it.  `invoke` itself is non-writable, so it is only
     CALLED, never stubbed.  Revs start at REV_BASE so a later low-rev backend event is rejected by
     the stores' wrapping-u32 `newer()` guard.
  2. PULL commands (system_stats, process_list, monolith_cost, ai_usage) -> a `window.fetch` shim.
     Tauri 2 sends every command as fetch('ipc://localhost/<cmd>', POST) (ipc-protocol.js); the shim
     answers only the listed commands with JSON + `Tauri-Response: ok` and passes everything else
     through.  Needed because these views poll with invoke and expose no event.

parity-tauri.py installs the scratch page fixture and checks the event acknowledgements.
parity-qml.py attaches the same bundle to the capture plan.

CLI: parity_data.py [--json | --js | --shape] [--now MS] [--rev-base N] [--group A|C]
"""
import argparse
import json
import pathlib
import re
import sys
import time

REV_BASE = 1_000_000
HERE = pathlib.Path(__file__).resolve().parent
P6TEST = HERE.parent / 'qml' / 'views' / 'P6Test.qml'

# window.__parityInjected = {done, emitted, errors[], shim}
TAURI_READY_JS = '!!(window.__parityInjected&&window.__parityInjected.done)'

# Groups from parity.py: A = launcher..autoclicker, C = monitor processes updates ai agents claude-code error.
GROUP_EVENTS = {
    'A': ['launcher-changed', 'media-changed', 'notification-snapshot', 'timer-changed', 'scratchpad-changed',
          'mixer-changed', 'brightness-changed', 'downloads-changed', 'transfers-changed', 'shelf-changed',
          'toggles-changed', 'tiles-changed', 'autoclicker-changed'],
    'C': ['updates-changed', 'agents-changed'],
}
GROUP_PULL = {'C': ['system_stats', 'process_list', 'monolith_cost', 'ai_usage']}


def voice_panel_fixture():
    return dict(voicesAvailable=True, muteAvailable=True, muted=False,
                active='necron4', choices=['necron4', 'friendly'])


def _art():
    """The exact album-art data URL QML's P6Test uses, so both sides draw the same cover."""
    try:
        m = re.search(r'property string art:\s*"(data:image/png;base64,[A-Za-z0-9+/=]+)"', P6TEST.read_text())
        if m:
            return m.group(1)
    except OSError:
        pass
    # 1x1 transparent PNG fallback (still passes parseMedia's data:image/png check)
    return ('data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=')


# ------------------------------------------------------------------------------------------------ push
def events(now, rev_base=REV_BASE, art=None):
    """[(event-name, payload)] in application order. Payloads match island-tauri/ui/ipc/bindings.ts types
    (camelCase). Same values as QML P6Test.fixtures()/apps() except where Tauri's real types differ (see NOTES)."""
    r = rev_base
    art = art or _art()
    cfg = dict(intervalMs=100, jitterPercent=10, target='mouse', button='left', key='', kind='single', pressMs=0,
               mode='toggle', burstCount=5, clickLimit=0, timeLimitS=0, startDelayS=0, hotkey='F8', stopHotkey='F9')
    launcher = [dict(id=v, enabled=True, locked=v in ('terminal', 'settings'), known=True, view=v) for v in
                ['terminal', 'monitor', 'ai', 'agents', 'settings', 'notifications', 'clipboard', 'music', 'timer',
                 'calendar', 'scratchpad', 'downloads', 'mixer', 'brightness', 'updates']]
    launcher += [dict(id=v, enabled=False, locked=False, known=True, view=v) for v in ('shelf', 'controls')]

    def note(i, app, title, body, urgency):
        return dict(rev=r + i, id=f'n{i}', source='system', appName=app, title=title, body=body, iconPng=None,
                    urgency=urgency, receivedAt=now - i * 90000,
                    actions=[dict(key='open', label='Open')] if i == 2 else [], canInvokeActions=True, progress=None)

    def sink(i, name, desc, vol, state):
        return dict(index=i, name=name, description=desc, muted=False, volumePercent=vol, channels=2, state=state)

    def stream(i, app, binary, pid, muted, vol):
        return dict(index=i, sinkIndex=1, appName=app, binary=binary, pid=pid, mediaName=None, iconName=None,
                    muted=muted, corked=False, volumePercent=vol)

    def dl(name, size, ago, kind, state):
        return dict(name=name, sizeBytes=size, mtimeMs=now - ago, kind=kind, state=state)

    def shelf(uri, name, path, folder, present):
        return dict(id=uri, name=name, path=path, uri=uri, folder=folder, present=present, addedMs=now)

    out = [
        ('launcher-changed', dict(rev=r, editing=False, items=launcher)),
        ('media-changed', dict(rev=r, nowPlaying=dict(
            player='Spotify', title='Midnight City', artist='M83', album="Hurry Up, We're Dreaming", playing=False,
            positionMs=61000, durationMs=243000, artUrl=None, canControl=True,
            busName='org.mpris.MediaPlayer2.spotify', status='paused', rate=1.0, sampledAtMs=now, trackId=None,
            canSeek=True, canGoNext=True, canGoPrevious=True, volumePercent=None, volumeWritable=False, pid=None))),
        ('notification-snapshot', dict(rev=r + 10, items=[
            note(1, 'Firefox', 'Download complete', 'island-qml.tar.zst finished', 'normal'),
            note(2, 'Mail', 'Nick, your build is green', 'All 412 tests passed on branch qml/p6', 'normal'),
            note(3, 'Firefox', 'Download complete', 'island-qml.tar.zst finished', 'normal'),
            note(4, 'Calendar', 'Standup in 5 minutes', None, 'critical')])),
        ('timer-changed', dict(rev=r, completedKind=None, available=True, detail='', sampledAtMs=now,
                               countdownStatus='paused', remainingMs=300000, pomodoroStatus='idle', phase='focus',
                               phaseRemainingMs=0, round=1, stopwatchStatus='idle', elapsedMs=0, laps=[])),
        ('scratchpad-changed', dict(rev=r, available=True, detail='', dirty=False, notes=[
            dict(id='a', title='Ideas', body='Port the launcher drag-reorder after P7.', createdMs=now, updatedMs=now, pinned=True),
            dict(id='b', title='Todo', body='Check album scheme on light skins', createdMs=now - 2000, updatedMs=now - 1000, pinned=False)])),
        ('mixer-changed', dict(rev=r, available=True, detail='', defaultSink='alsa_out.speakers', apps=[], sinks=[
            sink(1, 'alsa_out.speakers', 'Built-in Speakers', 72, 'running'),
            sink(2, 'alsa_out.hdmi', 'HDMI / DisplayPort', 35, 'idle')], streams=[
            stream(11, 'Spotify', 'spotify', 1, False, 55), stream(12, 'Firefox', 'firefox', 2, True, 80),
            stream(13, 'Discord', 'discord', 3, False, 100)])),
        ('brightness-changed', dict(rev=r, available=True, detail='', displays=[
            dict(name='eDP-1', label='Built-in display', isInternal=True, percent=64, dragging=False),
            dict(name='DP-2', label='DELL U2723QE', isInternal=False, percent=30, dragging=False)])),
        ('downloads-changed', dict(rev=r, available=True, detail='', items=[
            dl('island-qml.tar.zst', 48234496, 120000, 'archive', 'ready'),
            dl('wallpaper-4k.png', 9123456, 3600000 * 3, 'image', 'ready'),
            dl('talk-recording.mp4.part', 150123456, 5000, 'video', 'inProgress'),
            dl('notes.pdf', 523456, 86400000 * 2, 'document', 'ready')])),
        ('transfers-changed', dict(rev=r, available=True, detail='', items=[
            dict(id='/org/kde/job/1', app='org.kde.dolphin', title='Copying 12 files', percent=42,
                 processedBytes=220000000, totalBytes=520000000, processedFiles=5, totalFiles=12, speed=31000000,
                 suspended=False, destination='/data/Backups')])),
        ('shelf-changed', dict(rev=r, enabled=True, maxItems=24, items=[
            shelf('file:///data/a.txt', 'design-notes.txt', '/data/design-notes.txt', False, True),
            shelf('file:///data/Pictures', 'Pictures', '/data/Pictures', True, True),
            shelf('file:///data/gone.png', 'gone.png', '/data/gone.png', False, False)])),
        ('toggles-changed', dict(rev=r, available=True, detail='', powerAvailable=True, powerDetail='',
                                 powerProfile='balanced', powerChoices=['power-saver', 'balanced', 'performance'],
                                 degraded=None, heldBy=[], micAvailable=True, micDetail='', micMuted=False,
                                 dnd=True, powerRequest=None, micRequest=None)),
        ('tiles-changed', dict(rev=r, available=True, detail='',
            keepAwake=dict(available=True, detail='', on=True, remainingMs=1500000),
            output=dict(available=True, detail='', current='alsa_out.speakers', choices=[
                dict(name='alsa_out.speakers', description='Built-in Speakers', muted=False),
                dict(name='alsa_out.hdmi', description='HDMI / DisplayPort', muted=False)]),
            network=dict(available=True, detail='', state='connectedGlobal', connectivity='full', kind='wifi',
                         showWifi=True, wifiEnabled=True),
            tailscale=dict(available=True, detail='', backend='Running', selfName='desktop', onlineCount=2, peers=[
                dict(hostName='laptop', online=True, os='linux', lastSeen=None, firstIp=None),
                dict(hostName='phone', online=True, os='android', lastSeen=None, firstIp=None),
                dict(hostName='old-box', online=False, os='linux', lastSeen=None, firstIp=None)]),
            voice=dict(available=True, detail='', active='necron4', choices=['necron4', 'friendly']),
            pickerAvailable=True, pickerBusy=False, screenshotBusy=False, lastColour=None, actionError=None)),
        ('autoclicker-changed', dict(rev=r, available=True, detail='', config=cfg, armed=True, running=False,
                                     starting=False, clicks=1280, sessionMs=64000, lifetimeClicks=48210,
                                     lifetimeMs=3600000, hotkeyState='bound', hotkeyDetail='', stopHotkeyState='off',
                                     stopHotkeyDetail='')),
        # group C (same values as ParityCapture.qml's "updates" recipe)
        ('updates-changed', dict(rev=r + 100, backend='pacman', available=True, detail='', error=None, stale=False,
                                 count=2, repoCount=1, aurCount=1, ageSecs=30, needsReboot=True, nextCheckInSecs=900,
                                 items=[dict(name='fixture-repo', oldVersion='1.2.3', newVersion='1.3.0', source='repo', ignored=False, arch=None),
                                        dict(name='fixture-aur', oldVersion='2.0.0', newVersion='2.0.1', source='aur', ignored=True, arch=None)])),
        ('agents-changed', dict(rev=r, available=True, detail='', overflow=0, chips=[
            dict(id='p8-fixture', label='Sample QML port', model='Claude Sonnet', provider='anthropic', elapsedSecs=48,
                 apiCallCount=12, isDelegated=False, children=1),
            dict(id='p8-review', label='review', model='Claude Sonnet', provider='anthropic', elapsedSecs=20,
                 apiCallCount=3, isDelegated=True, children=0)])),
    ]
    return out


# ------------------------------------------------------------------------------------------------ pull
def ai_usage(now):
    """AiUsage {account, local, providers, fetchedAt}: `account`/`local` are the same JSON QML's P8Fixtures.ai()
    feeds AiStatsView (`ai.fixture`), so both UIs render identical numbers."""
    s = now / 1000
    breakdown = dict(claude=dict(costUsd=1.68), codex=dict(costUsd=.52), other=dict(costUsd=.24))
    summary = dict(estimatedCostUsd=2.44, totalTokens=1530248, cacheReadShare=.82, byProvider=breakdown,
                   models=[dict(name='Claude Sonnet', family='claude', estimatedCostUsd=1.68),
                           dict(name='GPT Codex', family='codex', estimatedCostUsd=.52)],
                   projects=[dict(name='Monolith fixture', family='claude', estimatedCostUsd=1.68)])
    p = dict(usedSessions=12, pricedSessions=8, includedSessions=4, subagentSessions=3, emptySessions=2, avgCostUsd=.305,
             medianCostUsd=.23, maxCostUsd=.66, costPerCallUsd=.032, cacheHitRate=.82, promptTokens=100000,
             cacheReadTokens=82000, cacheWriteTokens=6000, inputTokens=12000, apiCalls=142, toolCalls=90, messages=240,
             outputTokens=4200, reasoningTokens=1800, avgDurationS=900, totalDurationS=10800,
             sources=[dict(name='tui', sessions=8, costUsd=1.68), dict(name='subagent', sessions=4, costUsd=.76)],
             topSessions=[dict(title='Sample port investigation', model='Claude Sonnet', family='claude',
                               estimatedCostUsd=.66, promptTokens=41412, outputTokens=2104, apiCallCount=12, durationS=940)])
    period = dict(today=summary, week=dict(summary, estimatedCostUsd=9.05), month=dict(summary, estimatedCostUsd=24.45))

    def bucket(i, start):
        return dict(startS=start, date=time.strftime('%Y-%m-%d', time.gmtime(start)), estimatedCostUsd=i % 7 / 6,
                    totalTokens=i * 2053, sessions=i % 4,
                    byProvider=dict(claude=dict(costUsd=i % 3 / 8), codex=dict(costUsd=i % 5 / 8), other=dict(costUsd=i % 2 / 8)))

    iso = lambda ms: time.strftime('%Y-%m-%dT%H:%M:%S', time.gmtime(ms / 1000)) + '.%03dZ' % (ms % 1000)
    account = dict(accounts=[
        dict(provider='anthropic', plan='Max', windows=[dict(label='Session', used_percent=43, resets_at=iso(now + 9710000)),
                                                         dict(label='Weekly', used_percent=36, resets_at=iso(now + 350000000))]),
        dict(provider='openai-codex', plan='Plus', windows=[dict(label='Session', used_percent=20, resets_at=iso(now + 14510000)),
                                                            dict(label='Weekly', used_percent=49, resets_at=iso(now + 280000000))])])
    local = dict(available=True, dashboard=dict(
        periodBasis='session_started_at', periods=period,
        hours=[bucket(i, s + (i - 23) * 3600) for i in range(24)], days=[bucket(i, s + (i - 90) * 86400) for i in range(91)],
        activity=dict(estimatedCostUsd=48, activeDays=58, streak=6, busiestDay=dict(date='2026-11-22', costUsd=5.78)),
        active=[dict(project='Monolith', model='Claude Sonnet', family='claude', startedAtS=s - 1480,
                     lastActivityAtS=s - 32, outputTokens=4211, costUsd=.66)]),
        insights=dict(periodBasis='session_started_at', periods=dict(today=p, week=p, month=p)))
    return dict(account=account, local=local, fetchedAt=iso(now),
                providers=[dict(id='anthropic', label='Anthropic'), dict(id='openai-codex', label='OpenAI Codex')])


def pull(now):
    """Pull-command fixtures keyed by Tauri command name (JSON the command would return on Ok)."""
    GB = 1 << 30
    procs = [(100, 1, 'island', 'monolith-island --fixture', 6.2, 310, 21, True), (101, 100, 'WebKitWebProcess', 'WebKitWebProcess 4', 3.1, 420, 18, True),
             (230, 1, 'firefox', 'firefox', 9.4, 1480, 94, True), (231, 230, 'firefox', 'firefox -contentproc', 4.8, 920, 44, True),
             (320, 1, 'code', 'code --no-sandbox', 2.2, 760, 51, True), (410, 1, 'pipewire', 'pipewire', 0.8, 38, 6, True),
             (1, 0, 'systemd', '/sbin/init', 0.0, 18, 1, False)]
    rows = [dict(pid=pid, ppid=pp, startTicks=1000 + pid, name=n, command=c, cpu=cpu, memoryBytes=mb << 20, gpu=None,
                 vramBytes=None, threads=t, own=own) for pid, pp, n, c, cpu, mb, t, own in procs]
    return dict(
        system_stats=dict(cpu=23.5, memPct=48.0, memUsed=int(15.4 * GB), memTotal=32 * GB, uptime=93784.0,
                          loadAverage=[0.85, 0.62, 0.48], cpuCount=16, hostname='fixture-host', platform='linux',
                          disk=dict(total=1000 * GB, used=420 * GB, available=580 * GB, percent=42.0, path='/'),
                          network=dict(rxBytesPerSecond=1250000, txBytesPerSecond=310000, interfaces=['eth0'])),
        process_list=dict(rows=rows, gpuAvailable=False, memoryTotal=32 * GB, cpuCount=16),
        monolith_cost=dict(cpu=1.4, pssBytes=412 << 20, wakeups=38.0, processes=7, threads=61, plasmashellCpu=0.9,
                           kwinCpu=0.6, windowSecs=10),
        ai_usage=ai_usage(now))


def bundle(now, rev_base=REV_BASE, group=None):
    ev = events(now, rev_base)
    pl = pull(now)
    if group:
        ev = [(n, p) for n, p in ev if n in GROUP_EVENTS[group]]
        pl = {k: v for k, v in pl.items() if k in GROUP_PULL.get(group, [])}
    return {'now': now, 'revBase': rev_base, 'events': [dict(event=n, payload=p) for n, p in ev], 'pull': pl}


# ------------------------------------------------------------------------------------------------ JS
_JS = r"""(()=>{
const D=%(data)s;
const S=window.__parityInjected=window.__parityInjected||{done:false,emitted:0,errors:[],shim:false};
S.done=false;S.errors=[];
window.__parityPull=Object.assign(window.__parityPull||{},D.pull);
if(!window.__parityFetch){
  const real=window.fetch.bind(window);
  const re=/^(?:ipc:\/\/localhost|https?:\/\/ipc\.localhost)\/([^\/?#]+)/;
  const f=function(input,init){
    const url=typeof input==='string'?input:(input&&input.url)||String(input);
    const m=re.exec(url);
    if(m&&Object.prototype.hasOwnProperty.call(window.__parityPull,m[1])){
      return Promise.resolve(new Response(JSON.stringify(window.__parityPull[m[1]]),
        {status:200,headers:{'Content-Type':'application/json','Tauri-Response':'ok'}}));
    }
    return real(input,init);
  };
  window.fetch=f;
  window.__parityFetch=f;
}
S.shim=window.fetch===window.__parityFetch;
const I=window.__TAURI_INTERNALS__;
(async()=>{
  for(const e of D.events){
    try{await I.invoke('plugin:event|emit',{event:e.event,payload:e.payload});S.emitted++;}
    catch(x){S.errors.push(e.event+': '+String(x));}
  }
  S.done=true;
})();
return 'started';
})()"""


def tauri_inject_js(now=None, rev_base=REV_BASE, group=None, only=None):
    """ONE JS expression for `ev()`. Installs the fetch shim and emits the push events in order.
    `only` limits emitted events by name (re-emission needs a higher `rev_base`, because stores drop equal revs)."""
    now = int(now if now is not None else time.time() * 1000)
    data = bundle(now, rev_base, group)
    if only:
        data['events'] = [e for e in data['events'] if e['event'] in only]
    return _JS % {'data': json.dumps(data, separators=(',', ':'))}


NOTES = """\
Fixture shape (QML): bundle = {now, revBase, events:[{event, payload}], pull:{cmd: json}}.
  event names are the kebab-case Tauri topics ViewData.applyEvent already takes; payload keys are camelCase.
Known deliberate differences from QML P6Test (QML should adopt the Tauri value so both draw the same):
  - IslandNotification.source: Tauri type is 'system'|'hermes'|'alert' (P6Test uses 'dbus').
  - media nowPlaying also carries trackId/canSeek/canGoNext/canGoPrevious/volumePercent/volumeWritable/pid
    (Tauri's parseMedia requires them; QML tolerates them).
  - updates-changed adds nextCheckInSecs; agents-changed has no QML fixture yet (Tauri chips only).
NOT injectable (reported limitation): agent_live_raw / claude_code_raw (raw plugin-db/log JSON, no event, large
  schema) and clipboard (disabled by default settings on both sides -> both render 'unavailable').
  Agents/Claude-code states therefore show the empty/backend-derived view in Tauri while QML shows P8Fixtures.
"""


def main():
    ap = argparse.ArgumentParser(description=(__doc__ or '').split('\n')[0])
    ap.add_argument('--now', type=int, default=int(time.time() * 1000))
    ap.add_argument('--rev-base', type=int, default=REV_BASE)
    ap.add_argument('--group', choices=['A', 'C'])
    g = ap.add_mutually_exclusive_group()
    g.add_argument('--json', action='store_true', help='bundle for QML / debugging (default)')
    g.add_argument('--js', action='store_true', help='the JS expression passed to ev()')
    g.add_argument('--shape', action='store_true', help='print notes + event/pull key list')
    a = ap.parse_args()
    if a.js:
        print(tauri_inject_js(a.now, a.rev_base, a.group))
    elif a.shape:
        b = bundle(a.now, a.rev_base, a.group)
        print(NOTES)
        print('events:', ', '.join(e['event'] for e in b['events']))
        print('pull  :', ', '.join(b['pull']))
    else:
        json.dump(bundle(a.now, a.rev_base, a.group), sys.stdout, indent=1)
        print()


if __name__ == '__main__':
    main()
