#!/usr/bin/env python3
"""Tauri-side parity capture: one PNG per island state on a fixed 1280x800 canvas.

  python3 parity-tauri.py --bin ABS/hermes-island --out ABS/outdir --plan plan.json

plan.json  {"scheme": "skin" | "catppuccin-latte", "width": 760, "height": 640,
            "states": [{"id": "settings", "view": "settings"}, ...]}
Output     <out>/<id>.png (1280x800 RGBA), <out>/meta.json, <out>/measurements.json,
           morph frames <out>/open-080.png ... close-600.png when the plan asks for `morph`.
meta.json  {id: {bbox:[x,y,w,h], baseline?, ...}}; a state that could not be captured gets
           {error: "..."} and NO png. Nothing is ever captured under a different label.

REUSE.  The lifecycle (private data dir, fixture palette adapter, `--test-instance --fixture-pty`
launch, test-control socket, `ev`/`dispatch`, shutdown) is the skill's island-shots.py, executed
from an in-memory copy with five anchored text patches (each must match exactly once or we abort,
so a changed skill fails closed instead of silently falling back):
  1. `LIVE` (the user's real config, normally copied in) -> a generated sentinel fixture dir
  2. temp dir -> a short path under our private root (sun_path is 108 bytes)
  3. `env = os.environ.copy()` -> a scrubbed env + isolation vars (see ISOLATION)
  4. the app Popen gets a bwrap prefix
  5. a `parity` mode that calls run_states() with the script's own ev/dispatch/app/base
The skill file is read, never written.

ISOLATION (nothing reaches the live session; checked, not assumed).
  * this process: os.environ is replaced (env -i equivalent) before anything is spawned.
  * own Xvfb 1280x800 (-nolisten tcp) and own dbus-daemon on a socket under the private root.
  * app inside bwrap: --unshare-pid/net/ipc/uts, read-only host /, tmpfs over /home /run /tmp /sys, minimal /dev
    (no /dev/snd, no /dev/dri), only the app binary, the private root and ONE X socket bound in.
    The real $HOME, ~/.config, ~/.hermes, /run/user/1000 (incl. the portal mount /run/user/1000/doc),
    PipeWire/Pulse sockets and the system bus are not reachable.
  * XDG_RUNTIME_DIR is a private 0700 dir holding a SENTINEL file; PULSE_SERVER / PIPEWIRE_REMOTE /
    DBUS_SYSTEM_BUS_ADDRESS point at deliberately invalid paths.
  * settings.json is a generated sentinel (terminalScrollback=4242); it is read back through the app and the
    run aborts if the app is not using it. `findmnt /run/user/1000/doc` is recorded before and after.
"""
import argparse, ctypes, glob, json, os, re, select, shutil, signal, socket, subprocess, sys, tempfile, time
from pathlib import Path

from parity_fixture import seed, verify
from parity_data import tauri_inject_js, voice_panel_fixture

CANVAS = (1280, 800)
SENTINEL_SCROLLBACK = 4242          # valid settings value used as a "this is the fixture" marker
NOMINAL_MS = (0, 80, 160, 240, 400, 600)
SKILL = Path.home() / '.hermes/skills/software-development/monolith/scripts/island-shots.py'
DEFAULT_SCRATCH = Path.home() / '.hermes/cache/scratch/monolith-p9a'
VIEWS = {'terminal', 'monitor', 'ai', 'settings', 'notifications', 'clipboard', 'launcher', 'music', 'quickInfo',
         'timer', 'calendar', 'scratchpad', 'downloads', 'controls', 'mixer', 'brightness', 'agents', 'updates',
         'shelf', 'autoclicker'}


def log(*a):
    print('[parity-tauri]', *a, file=sys.stderr, flush=True)


# --------------------------------------------------------------------------------------- X11 grabbing
class Grabber:
    """Read the redirected GTK window's premultiplied ARGB, not the Xvfb root."""

    Xid = ctypes.c_ulong
    Int = ctypes.c_int
    UInt = ctypes.c_uint
    Ptr = ctypes.c_void_p

    @staticmethod
    def bind(lib, name, result, *args):
        fn = getattr(lib, name)
        fn.restype, fn.argtypes = result, args
        return fn

    class XErrorEvent(ctypes.Structure):
        _fields_ = [('type', ctypes.c_int), ('display', ctypes.c_void_p),
                    ('resource', ctypes.c_ulong), ('serial', ctypes.c_ulong),
                    ('error_code', ctypes.c_ubyte), ('request_code', ctypes.c_ubyte)]

    class XImage(ctypes.Structure):
        _fields_ = [('width', ctypes.c_int), ('height', ctypes.c_int), ('xoffset', ctypes.c_int),
                    ('format', ctypes.c_int), ('data', ctypes.c_void_p), ('byte_order', ctypes.c_int),
                    ('bitmap_unit', ctypes.c_int), ('bitmap_bit_order', ctypes.c_int),
                    ('bitmap_pad', ctypes.c_int), ('depth', ctypes.c_int), ('bytes_per_line', ctypes.c_int),
                    ('bits_per_pixel', ctypes.c_int)]

    def __init__(self):
        from PIL import Image
        x = ctypes.CDLL('libX11.so.6')
        composite = ctypes.CDLL('libXcomposite.so.1')
        ptr, xid, sint, uint = self.Ptr, self.Xid, self.Int, self.UInt
        p = ctypes.POINTER
        bind = self.bind
        self.dpy = bind(x, 'XOpenDisplay', ptr, ctypes.c_char_p)(os.environ['DISPLAY'].encode())
        if not self.dpy:
            raise RuntimeError('XOpenDisplay failed for the private display')
        self.root = bind(x, 'XDefaultRootWindow', xid, ptr)(self.dpy)
        self.query = bind(x, 'XQueryTree', sint, ptr, xid, p(xid), p(xid), p(p(xid)), p(uint))
        self.geometry = bind(x, 'XGetGeometry', sint, ptr, xid, p(xid), p(sint), p(sint),
                             p(uint), p(uint), p(uint), p(uint))
        self.get_image = bind(x, 'XGetImage', p(self.XImage), ptr, xid, sint, sint, uint, uint, xid, sint)
        self.free = bind(x, 'XFree', sint, ptr)
        self.destroy_image = bind(x, 'XDestroyImage', sint, p(self.XImage))
        self.lock = bind(x, 'XGrabServer', sint, ptr)
        self.unlock = bind(x, 'XUngrabServer', sint, ptr)
        self.flush = bind(x, 'XFlush', sint, ptr)
        error_cb = ctypes.CFUNCTYPE(sint, ptr, p(self.XErrorEvent))

        @error_cb
        def remember_x_error(_display, event):
            self.x_error = (event.contents.request_code, event.contents.error_code)
            return 0

        self.error_cb = remember_x_error  # keep the ctypes callback alive
        self.x_error = None
        bind(x, 'XSetErrorHandler', ptr, error_cb)(self.error_cb)
        sync = bind(x, 'XSync', sint, ptr, sint)
        # Redirect before GTK creates its window, so translucent pixels are
        # retained even over a 24-bit root. No external WM/compositor needed.
        bind(composite, 'XCompositeRedirectSubwindows', None, ptr, xid, sint)(self.dpy, self.root, 0)
        sync(self.dpy, 0)
        if self.x_error:
            raise RuntimeError(f'could not redirect private windows: {self.x_error}')
        self.window = None
        self.blank = Image.new('RGBA', CANVAS)

    def window_geometry(self, window):
        root, x, y = self.Xid(), self.Int(), self.Int()
        w, h, border, depth = (self.UInt() for _ in range(4))
        if not self.geometry(self.dpy, window, root, x, y, w, h, border, depth):
            raise RuntimeError('XGetGeometry failed')
        return x.value + border.value, y.value + border.value, w.value, h.value, depth.value

    def locate(self):
        root, parent, children, count = self.Xid(), self.Xid(), ctypes.POINTER(self.Xid)(), self.UInt()
        if not self.query(self.dpy, self.root, root, parent, children, count):
            raise RuntimeError('XQueryTree failed')
        try:
            matches = []
            candidates = []
            for window in children[:count.value]:
                geo = self.window_geometry(window)
                candidates.append((window, geo))
                _, _, w, h, depth = geo
                if w > 150 and h > 150 and depth == 32:
                    matches.append(window)
            if len(matches) != 1:
                raise RuntimeError(f'expected one Tauri ARGB window, found {matches}; candidates={candidates}')
            self.window = matches[0]
        finally:
            self.free(children)

    def grab(self):
        from PIL import Image
        # Prevent a GTK remap between querying geometry and reading pixels.
        self.lock(self.dpy)
        try:
            if self.window is None:
                self.locate()
            ox, oy, w, h, depth = self.window_geometry(self.window)
            if depth != 32:
                raise RuntimeError('Tauri window is not 32-bit ARGB')
            im = self.get_image(self.dpy, self.window, 0, 0, w, h, 0xFFFFFFFFFFFFFFFF, 2)
            if not im:
                # BadMatch from X_GetImage means GTK was unmapped when the
                # server lock was acquired. Keep the timestamp; retry as blank.
                if self.x_error == (73, 8):
                    self.x_error = None
                    return self.blank
                raise RuntimeError(f'Tauri window XGetImage failed: {self.x_error}')
            try:
                c = im.contents
                if c.bits_per_pixel != 32 or c.byte_order != 0:
                    raise RuntimeError('expected little-endian 32-bpp pixels')
                raw = ctypes.string_at(c.data, c.bytes_per_line * c.height)
                size, stride = (c.width, c.height), c.bytes_per_line
            finally:
                self.destroy_image(im)
        finally:
            self.unlock(self.dpy)
            self.flush(self.dpy)
        # Pillow calls premultiplied RGBA 'RGBa'. Unpremultiply before saving
        # so parity.py can put both renderers over the same flat background.
        frame = Image.frombytes('RGBA', size, raw, 'raw', 'BGRA', stride, 1)
        frame = Image.merge('RGBa', frame.split()).convert('RGBA')
        canvas = self.blank.copy()
        canvas.paste(frame, (ox, oy))
        return canvas


def save_png(frame, path):
    frame.save(path, 'PNG', compress_level=3)


def valid_morph_frame(frame):
    # The canvas border itself is synthetic; look just inside the GTK
    # window. A real shell (including its shadow) cannot reach both edges.
    left, _, right, _ = frame.getbbox() or (0, 0, 0, 0)
    return 0 < right - left < 1180


def diff_bbox(frame, ref):
    """Painted bounds of a window grab (or change between two window grabs)."""
    from PIL import ImageChops
    delta = ImageChops.difference(frame, ref)
    box = delta.point(lambda value: 0 if value <= 3 else value).getbbox(alpha_only=False)
    return None if box is None else [box[0], box[1], box[2] - box[0], box[3] - box[1]]


# ------------------------------------------------------------------------------- process-tree stats
def children_map():
    kids = {}
    for p in glob.glob('/proc/[0-9]*/stat'):
        try:
            f = open(p).read().rsplit(')', 1)
            fields = f[1].split()
            kids.setdefault(int(fields[1]), []).append((int(p.split('/')[2]), f[0].split('(', 1)[1], int(fields[11]) + int(fields[12])))
        except (OSError, IndexError, ValueError):
            pass
    return kids


def tree(root_pid):
    """[(pid, comm, cpu_ticks)] for root_pid and every descendant (host pids)."""
    kids, out, todo = children_map(), [], [root_pid]
    seen = set()
    while todo:
        pid = todo.pop()
        if pid in seen:
            continue
        seen.add(pid)
        for kid in kids.get(pid, []):
            todo.append(kid[0])
    # include the root itself
    for pid in seen:
        try:
            f = open(f'/proc/{pid}/stat').read().rsplit(')', 1)
            fields = f[1].split()
            out.append((pid, f[0].split('(', 1)[1], int(fields[11]) + int(fields[12])))
        except (OSError, IndexError, ValueError):
            pass
    return out


def mem_of(pid):
    rss = pss = None
    try:
        for line in open(f'/proc/{pid}/smaps_rollup'):
            if line.startswith('Rss:'):
                rss = int(line.split()[1])
            elif line.startswith('Pss:'):
                pss = int(line.split()[1])
    except OSError:
        try:
            for line in open(f'/proc/{pid}/status'):
                if line.startswith('VmRSS:'):
                    rss = int(line.split()[1])
        except OSError:
            pass
    return rss, pss


def tree_memory(root_pid):
    rows = []
    for pid, comm, _ in sorted(tree(root_pid)):
        rss, pss = mem_of(pid)
        rows.append({'pid': pid, 'comm': comm, 'rss_kb': rss, 'pss_kb': pss})
    known = [r['pss_kb'] for r in rows if r['pss_kb'] is not None]
    return {'processes': len(rows), 'rss_kb': sum(r['rss_kb'] or 0 for r in rows),
            'pss_kb': sum(known) if known else None, 'pss_complete': len(known) == len(rows), 'by_process': rows}


def tree_ticks(root_pid):
    return sum(t for _, _, t in tree(root_pid))


# ------------------------------------------------------------------------------------------- fixtures
def write_fixture(root, plan):
    """Sentinel config the island is started with. Nothing is read from the real user config."""
    fx = root / 'fixture'
    fx.mkdir()
    seed(fx, fx, plan)
    return fx


def clean_env():
    return {'PATH': '/usr/bin:/bin', 'LANG': 'C.UTF-8', 'LC_ALL': 'C.UTF-8'}


def findmnt_doc():
    r = subprocess.run(['findmnt', '-n', '-o', 'TARGET,SOURCE,FSTYPE', '/run/user/1000/doc'], capture_output=True, text=True)
    return r.stdout.strip()


# ---------------------------------------------------------------------------------- skin of the page
FREEZE_CLOCK_JS = """(()=>{if(window.__p9aClock)return true;const R=Date,base=new R(2026,10,25,12,43,0).getTime(),t0=performance.now();
class F extends R{constructor(...a){if(a.length)super(...a);else super(base+performance.now()-t0)}static now(){return base+performance.now()-t0}}
window.Date=F;window.__p9aClock=true;return true})()"""

SETTLE_JS = ("(()=>{const i=document.querySelector('.island');const r=i&&i.getBoundingClientRect();"
             "return i?{x:r.x,y:r.y,w:r.width,h:r.height,mode:i.dataset&&i.dataset.mode||null}:null})()")


def esc(s):
    return json.dumps(s)


# ===================================================================================== state runner
class Runner:
    def __init__(self, g, args, plan, out):
        self.g, self.args, self.plan, self.out = g, args, plan, out
        self.ev, self.dispatch, self.app, self.base = g['ev'], g['dispatch'], g['app'], g['base']
        self.grab = g['P9A_GRABBER']
        self.meta, self.frames_log = {}, {}
        self.reference = None
        self.fixture_ms = plan.get('fixtureMs', int(time.time() * 1000))
        self.fixture_rev = 1000000

    # -- primitives -------------------------------------------------------------------------------
    def settle(self, floor=0.9, tries=10, step=0.15):
        """Wait `floor`, then until two grabs 150 ms apart are identical (bounded). -> (frame, settled)"""
        time.sleep(floor)
        prev = self.grab.grab()
        for _ in range(tries):
            time.sleep(step)
            cur = self.grab.grab()
            if cur == prev:
                return cur, True
            prev = cur
        return prev, False

    def click(self, sel, i=0):
        return self.ev('(()=>{const b=document.querySelectorAll(%s)[%d];if(!b)return false;b.click();return true})()' % (esc(sel), i))

    def rect(self, sel):
        """Screen-space [x,y,w,h] of the first match (page coords + the window's screen offset)."""
        r = self.ev('(()=>{const e=document.querySelector(%s);if(!e)return null;const r=e.getBoundingClientRect();'
                    'return [r.x,r.y,r.width,r.height]})()' % esc(sel))
        if not r:
            return None
        ox, oy = self.origin
        return [round(r[0] + ox), round(r[1] + oy), round(r[2]), round(r[3])]

    def reset_to_pill(self):
        self.dispatch({'type': 'collapse'})
        return self.settle(1.0)

    def shell_state(self):
        return self.ev('(()=>{const d=document.querySelector(".island")?.dataset;return d?[d.state,d.view]:null})()')

    def open_view(self, view):
        # pin is a toggle, not an ensure-open command. A repeated pin used to
        # start a withdrawal just before selecting the next state.
        state = self.shell_state()
        if not state or state[0] != 'large':
            self.dispatch({'type': 'pin'})
        self.dispatch({'type': 'selectView', 'view': view})

    def assert_open(self, view):
        state = self.shell_state()
        if state != ['large', view]:
            raise RuntimeError(f'expected open {view!r}, observed {state!r}')

    def record(self, sid, frame, settled, bbox, **extra):
        save = self.out / f'{sid}.png'
        save_png(frame, save)
        m = {'bbox': bbox, 'settled': settled, 'png': save.name}
        m.update({k: v for k, v in extra.items() if v is not None})
        self.meta[sid] = m

    def fail(self, sid, why):
        self.meta[sid] = {'error': why}
        log('FAILED', sid, why)

    # -- the whole run ------------------------------------------------------------------------------
    def run(self):
        out, args = self.out, self.args
        # Use the same epoch as the synthetic data and QML instead of a fixed unrelated date.
        self.verify_isolation()
        if any(s['id'] not in ('settings', 'layout-editor', 'schemes') for s in self.plan['states']):
            self.inject()
        frame, _ = self.settle(1.5)
        self.reference = self.grab.blank
        self.idle_frame = frame
        if args.probe:
            self.open_view(args.probe_view)
            frame, _ = self.settle(1.5)
            save_png(frame, out / 'probe.png')
            print('PROBE', json.dumps(self.ev(args.probe)), 'bbox', diff_bbox(frame, self.reference), flush=True)
            return
        self.origin = self.grab.window_geometry(self.grab.window)[:2]
        measurements = {'scheme': self.plan['scheme'], 'xvfb': f'{CANVAS[0]}x{CANVAS[1]}', 'host': 'Xvfb software rendering'}
        states = self.plan.get('states', [])
        wanted = [s for s in states if not args.only or s['id'] in args.only]
        ids = [s['id'] for s in wanted]
        if len(set(ids)) != len(ids):
            raise SystemExit('plan has duplicate state ids')
        for sid in ids + [f'{d}-{ms:03d}' for d in ('open', 'close') for ms in NOMINAL_MS]:   # no stale PNG may masquerade as this run
            (out / f'{sid}.png').unlink(missing_ok=True)

        def one(st):
            sid = st['id']
            try:
                handler = getattr(self, 'state_' + re.sub(r'\W', '_', sid), None) or self.state_generic
                handler(st)
            except Exception as e:  # one broken state must not hide the others, and must not be mislabelled
                (out / f'{sid}.png').unlink(missing_ok=True)
                self.fail(sid, f'{type(e).__name__}: {e}')
        for st in wanted:
            if st['id'] != 'error':
                one(st)
        measurements.update(self.measure())          # before `error`: that state leaves the page on its fallback card
        for st in wanted:
            if st['id'] == 'error':
                one(st)
        (out / 'meta.json').write_text(json.dumps(self.meta, indent=1, sort_keys=True))
        (out / 'measurements.json').write_text(json.dumps(measurements, indent=1))
        bad = [k for k, v in self.meta.items() if 'error' in v]
        log('captured', len(self.meta) - len(bad), 'states;', 'errors:', bad or 'none', '->', out)

    def verify_isolation(self):
        """Fail closed: the app must be on OUR data dir and OUR settings, never the user's."""
        invoke = "window.__TAURI_INTERNALS__.invoke"
        settings = self.ev(f"{invoke}('settings_get')")
        layout = self.ev(f"{invoke}('layout_get')")
        self.isolation = verify(settings, layout, self.plan)
        (self.out / 'fixture-readback.json').write_text(json.dumps(self.isolation, indent=2))

    # -- generic states ---------------------------------------------------------------------------------
    def view_bbox(self, frame, ref=None):
        """Bounding box of everything the island painted on top of the blank canvas."""
        return diff_bbox(frame, ref or self.reference)

    def inject(self):
        self.fixture_rev += 100
        js = tauri_inject_js(self.fixture_ms, self.fixture_rev)
        # The test-control eval waits for a Promise. Do not return before events are delivered.
        self.ev(js)
        result = self.ev('''new Promise((resolve,reject)=>{
            const check=()=>{const s=window.__parityInjected;if(s?.done)resolve(s);else setTimeout(check,20)};
            setTimeout(()=>reject(new Error('fixture injection timeout')),4000);check();
        })''')
        if not result or not result['shim'] or result['errors']:
            raise RuntimeError(f'fixture injection failed: {result!r}')

    def state_generic(self, st):
        sid, view = st['id'], st.get('view') or st['id']
        if view not in VIEWS:
            return self.fail(sid, f'no capture recipe for state `{sid}` (view `{view}`)')
        self.open_view(view)
        frame, settled = self.settle(1.4)
        self.assert_open(view)
        painted = self.view_bbox(frame)
        panel = self.island_rect()
        if not painted or not panel or painted[2] < panel[2] * .8 or painted[3] < panel[3] * .8:
            return self.fail(sid, f'partial X11 paint: visible={painted}, DOM panel={panel}')
        self.record(sid, frame, settled, panel, union_bbox=painted, view=view,
                    content=self.ev('document.querySelector(".island")?.innerText.slice(0,2500)'))

    def state_pill(self, st):
        frame, settled = self.reset_to_pill()
        self.record(st['id'], frame, settled, self.view_bbox(frame), mode='still')

    # -- helpers for recipes -----------------------------------------------------------------------------
    def island_rect(self):
        r = self.ev(SETTLE_JS)
        return None if not r else [round(r['x'] + self.origin[0]), round(r['y'] + self.origin[1]), round(r['w']), round(r['h'])]

    def key(self, key, ctrl=False):
        return self.ev('(()=>{const o={key:%s,ctrlKey:%s,bubbles:true,cancelable:true};window.dispatchEvent(new KeyboardEvent("keydown",o));return true})()' % (esc(key), 'true' if ctrl else 'false'))

    def click_text(self, sel, text):
        return self.ev('(()=>{const b=[...document.querySelectorAll(%s)].find(e=>e.textContent.trim()===%s);if(!b)return false;b.click();return true})()'
                       % (esc(sel), esc(text)))

    def scroll_into_view(self, sel):
        return self.ev('(()=>{const e=document.querySelector(%s);if(!e)return false;e.scrollIntoView({block:"center"});return true})()' % esc(sel))

    def shot(self, sid, floor=1.4, bbox=None, **extra):
        frame, settled = self.settle(floor)
        if 'view' in extra:
            self.assert_open(extra['view'])
        self.record(sid, frame, settled, bbox or self.island_rect(), union_bbox=self.view_bbox(frame), **extra)

    def state_settings(self, st):
        self.open_view('settings')
        self.shot(st['id'], view='settings', section='general')

    def settings_section(self, st, section, target, label):
        self.open_view('settings')
        self.settle(1.0)
        if not self.click_text('.settings-rail button, [role=tab], nav button', label):
            raise RuntimeError(f'settings rail has no `{label}` entry')
        self.settle(0.6)
        if not self.scroll_into_view(target):
            raise RuntimeError(f'`{target}` not found in settings/{section}')
        self.shot(st['id'], view='settings', section=section, target=target, target_bbox=self.rect(target))

    def state_schemes(self, st):
        self.settings_section(st, 'appearance', '[data-setting-id=scheme]', 'Appearance')

    def state_layout_editor(self, st):
        self.settings_section(st, 'appearance', '[data-testid=layout-editor]', 'Appearance')

    def state_voice(self, st):
        # Only the audited scratch WebKit UI sees this response. No helper or
        # audio service is necessary, and no live voice settings are read.
        self.reset_to_pill()
        self.ev('window.__parityPull.voice_panel=' + esc(voice_panel_fixture()))
        try:
            self.open_view('terminal')
            self.settle(1.0)
            box = self.rect('[data-testid=voice-controls]')
            if box is None:
                return self.fail(st['id'], 'voice panel fixture not rendered')
            self.shot(st['id'], view='terminal', target_bbox=box)
        finally:
            self.ev('delete window.__parityPull.voice_panel')
            self.reset_to_pill()

    def state_terminal(self, st):
        self.open_view('terminal')
        self.shot(st['id'], floor=1.6, view='terminal')

    def state_processes(self, st):
        self.open_view('monitor')
        self.settle(0.8)
        if not self.click_text('[role=tab]', 'Processes'):
            raise RuntimeError('monitor has no Processes tab')
        self.shot(st['id'], view='monitor', tab='processes')

    def state_monitor(self, st):
        self.open_view('monitor')
        self.settle(0.8)
        self.click_text('[role=tab]', 'Overview')
        self.shot(st['id'], view='monitor', tab='overview')

    def state_ai(self, st):
        self.open_view('ai')
        self.settle(.8)
        if not self.click_text('[role=tab]', 'Usage'):
            return self.fail(st['id'], 'AI Usage tab missing')
        self.shot(st['id'], view='ai', tab='usage')

    def state_claude_code(self, st):
        self.open_view('ai')
        self.settle(.8)
        if not self.click_text('[role=tab]', 'Live'):
            return self.fail(st['id'], 'AI Live tab missing')
        self.shot(st['id'], view='ai', tab='live')

    def state_palette(self, st):
        self.open_view('terminal')
        self.settle(1.0)
        self.key('k', ctrl=True)
        frame, settled = self.settle(0.8)
        box = self.rect('.command-palette')
        if box is None:
            dbg = self.ev('JSON.stringify({shade:!!document.querySelector(".command-palette-shade"),state:document.querySelector(".island")?.dataset.state,view:document.querySelector(".island")?.dataset.view,nav:document.documentElement.dataset.navVia})')
            return self.fail(st['id'], f'Ctrl+K did not open .command-palette ({dbg})')
        self.record(st['id'], frame, settled, box, island_bbox=self.island_rect(), view='terminal')
        self.key('Escape')
        self.settle(0.5)

    def state_side_buttons(self, st):
        self.open_view('launcher')
        frame, settled = self.settle(1.2)
        rects = self.ev('(()=>[...document.querySelectorAll("[data-testid^=side-]")].map(e=>{const r=e.getBoundingClientRect();return [e.dataset.testid,r.x,r.y,r.width,r.height]}))()') or []
        if not rects:
            return self.fail(st['id'], 'no side buttons rendered')
        x0, y0 = min(r[1] for r in rects), min(r[2] for r in rects)
        x1, y1 = max(r[1] + r[3] for r in rects), max(r[2] + r[4] for r in rects)
        self.record(st['id'], frame, settled, [round(x0), round(y0), round(x1 - x0), round(y1 - y0)],
                    buttons={r[0]: [round(r[1]), round(r[2]), round(r[3]), round(r[4])] for r in rects})

    def state_topline(self, st):
        self.open_view('launcher')
        frame, settled = self.settle(1.2)
        self.assert_open('launcher')
        box = self.rect('.topline')
        if box is None:
            return self.fail(st['id'], '.topline not found')
        self.record(st['id'], frame, settled, box, clock=self.rect('[data-testid=clock]'))

    def state_hover(self, st):
        self.reset_to_pill()
        self.dispatch({'type': 'pointerEnter'})
        frame, settled = self.settle(1.2)
        mode = self.ev('document.querySelector(".island")?.dataset.state')
        if mode != 'hover':
            return self.fail(st['id'], f'pointerEnter produced island state `{mode}`, not `hover` (no hover preview without content)')
        self.record(st['id'], frame, settled, self.island_rect(), mode=mode)
        self.dispatch({'type': 'pointerLeave'})

    def state_error(self, st):
        self.open_view('launcher')
        self.settle(1.2)
        # Reject only the click's navigation IPC inside the scratch webview.
        # The production Topline handler feeds this failure into the real red notice.
        if not self.ev('''(()=>{
            const fetch = window.fetch;
            const home = document.querySelector('[data-testid="topline-home"]');
            if (!home) return false;
            window.fetch = (url, opts) => String(url).endsWith('/island_dispatch')
              ? Promise.resolve(new Response(JSON.stringify('Fixture: Could not read the local snapshot'),
                  {headers:{'Content-Type':'application/json','Tauri-Response':'error'}}))
              : fetch.call(window, url, opts);
            home.click();
            setTimeout(() => { window.fetch = fetch }, 500);
            return true;
        })()'''):
            return self.fail(st['id'], 'could not inject isolated navigation failure')
        self.settle(0.8)
        if not self.ev('document.querySelector(".island-error")?.textContent.includes("local snapshot")'):
            return self.fail(st['id'], 'in-island red error notice not rendered')
        self.shot(st['id'], floor=0.25, view='launcher', notice='error')

    # -- morph: open/close frames at nominal times --------------------------------------------------------
    def morph_frames(self, direction):
        """Sample X11 at nominal offsets from the webview's morph start, not IPC dispatch."""
        if direction == 'open':
            self.open_view('terminal')
            self.settle(1.2)
            start, _ = self.reset_to_pill()
            expected = 'still'
        else:
            # In the isolated X11 reference, reopening immediately after the
            # preceding morph can leave only the terminal cursor painted.
            self.reset_to_pill()
            self.open_view('terminal')
            start, _ = self.settle(1.2)
            expected = 'large'
        panel, painted = self.island_rect(), self.view_bbox(start)
        state = self.shell_state()
        if (not state or state[0] != expected or not panel or not painted
                or painted[2] < panel[2] * .8 or painted[3] < panel[3] * .8):
            raise RuntimeError(f'{direction} morph: invalid start pose: state={state}, panel={panel}, painted={painted}')
        intent = {'type': 'pin' if direction == 'open' else 'collapse'}
        # Resolve the epoch from the mutation itself in the same eval that
        # dispatches the action. Waiting for IPC completion first can miss
        # several frames (especially when X11 is changing its input region).
        epoch = self.ev('''new Promise((resolve,reject)=>{
            const root=document.querySelector('.island');
            window.__ft=[];
            const observer=new MutationObserver(()=>{
                if(root.dataset.morphing!=='true')return;
                observer.disconnect();
                clearTimeout(timeout);
                let last=performance.now();
                resolve(performance.timeOrigin+last);
                const frame=t=>{window.__ft.push(t-last);last=t;if(window.__ft.length<400)requestAnimationFrame(frame)};
                requestAnimationFrame(frame);
            });
            observer.observe(root,{attributes:true,attributeFilter:['data-morphing']});
            const timeout=setTimeout(()=>{observer.disconnect();reject(new Error('no observed morph start'))},1500);
            window.__TAURI_INTERNALS__.invoke('island_dispatch',{intent:%s}).catch(reject);
        })''' % esc(intent))
        # The zero sample is the verified start pose. By the time the observer's
        # acknowledgement makes it back across IPC the first animation frame
        # might already be on screen.
        out = {0: (start, 0.0)}
        t0 = time.perf_counter() - (time.time() - epoch / 1000)
        for ms in NOMINAL_MS[1:]:
            delay = t0 + ms / 1000 - time.perf_counter()
            if delay > 0:
                time.sleep(delay)  # one timed frame deadline, not polling
            grab_start = time.perf_counter()
            fr = self.grab.grab()
            sample_time = (grab_start + time.perf_counter()) / 2
            # Focus hand-back can leave the full GTK backing tile opaque black.
            # If it does, take the first valid paint within 65 ms of the
            # deadline and preserve its true timestamp. Do not substitute an
            # endpoint or silently compare an opaque tile.
            while not valid_morph_frame(fr) and time.perf_counter() < t0 + (ms + 65) / 1000:
                grab_start = time.perf_counter()
                fr = self.grab.grab()
                sample_time = (grab_start + time.perf_counter()) / 2
            out[ms] = (fr, round((sample_time - t0) * 1000, 1))
        ft = self.ev('window.__ft') or []
        return out, ft

    def state_morph(self, st):
        sid = st['id']
        info, all_ft = {}, []
        for direction in ('open', 'close'):
            frames, ft = self.morph_frames(direction)
            all_ft += ft
            for ms, (fr, actual) in frames.items():
                name = f'{direction}-{ms:03d}'
                save_png(fr, self.out / f'{name}.png')
                valid = valid_morph_frame(fr)
                info[name] = {'nominal_ms': ms, 'actual_ms': actual, 'bbox': diff_bbox(fr, self.reference) if valid else None,
                              'png': f'{name}.png', 'blank': not valid}
            self.settle(0.5)
        self.meta[sid] = {'frames': sorted(info), 'bbox': info['open-600']['bbox'], 'note': 'open-/close- PNGs; timing = grab time since observed webview morph start'}
        self.meta.update({k: {'bbox': v['bbox'], 'png': v['png'], 'nominal_ms': v['nominal_ms'], 'actual_ms': v['actual_ms'],
                              'morph': True, **({'blank': True} if v.get('blank') else {})} for k, v in info.items()})
        self.morph_ft = ft_stats(all_ft)

    def measure(self):
        """Whole-process-tree samples (including WebKit children), excluding the display server."""
        res: dict[str, object] = {'isolation': self.isolation}
        if self.plan.get('measure', True) and self.args.idle_seconds > 0:
            root = self.app.pid
            hz = os.sysconf('SC_CLK_TCK')
            idle = {}
            for state in ('closed', 'open'):
                if state == 'closed':
                    self.reset_to_pill()
                else:
                    self.open_view('terminal')
                    self.settle(1.5)
                    self.assert_open('terminal')
                mem = tree_memory(root)
                t0, c0 = time.perf_counter(), tree_ticks(root)
                time.sleep(self.args.idle_seconds)  # bounded measurement interval
                c1, t1 = tree_ticks(root), time.perf_counter()
                idle[state] = {**mem, 'seconds': round(t1 - t0, 2), 'cpu_seconds': round((c1 - c0) / hz, 3),
                               'percent_of_one_core': round(100 * (c1 - c0) / hz / (t1 - t0), 2)}
            res['idle'] = idle
        if hasattr(self, 'morph_ft'):
            res['frame_times_ms'] = self.morph_ft
        return res


def ft_stats(ft):
    if not ft:
        return None
    ft = sorted(ft)
    q = lambda p: round(ft[min(len(ft) - 1, int(p * len(ft)))], 2)
    return {'frames': len(ft), 'median': q(.5), 'p95': q(.95), 'max': round(ft[-1], 2),
            'note': 'requestAnimationFrame deltas in the page during open+close morph on Xvfb software rendering'}


# ================================================================================================ main
def load_plan(path):
    plan = json.loads(Path(path).read_text())
    assert plan.get('scheme') in ('skin', 'catppuccin-latte'), f"unsupported scheme {plan.get('scheme')!r}"
    plan.setdefault('width', 760)
    plan.setdefault('height', 640)
    assert isinstance(plan.get('states'), list) and plan['states'], 'plan needs a non-empty states list'
    return plan


def patch_once(src, old, new, what):
    n = src.count(old)
    if n != 1:
        raise SystemExit(f'island-shots.py changed: anchor for {what} matched {n} times (need exactly 1); refusing to run')
    return src.replace(old, new)


def start_helpers(root):
    """Private Xvfb + private session bus. -> (procs, display, bus_address)"""
    procs = []
    r, w = os.pipe()
    xvfb = subprocess.Popen(['Xvfb', '-ac', '-displayfd', str(w), '-screen', '0', f'{CANVAS[0]}x{CANVAS[1]}x24', '-nolisten', 'tcp',
                             '-noreset'], pass_fds=[w], stdout=subprocess.DEVNULL, stderr=open(root / 'xvfb.log', 'w'), start_new_session=True)
    os.close(w)
    procs.append(xvfb)
    ready, _, _ = select.select([r], [], [], 20)
    if not ready:
        raise SystemExit('Xvfb did not report a display within 20 s')
    display = ':' + os.read(r, 32).decode().strip()
    os.close(r)
    conf = root / 'bus.conf'
    sock = root / 'bus'
    conf.write_text('<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" '
                    '"http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd"><busconfig><type>session</type>'
                    f'<listen>unix:path={sock}</listen><auth>EXTERNAL</auth>'
                    '<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/>'
                    '<allow own="*"/></policy></busconfig>')
    r, w = os.pipe()
    bus = subprocess.Popen(['dbus-daemon', '--config-file', str(conf), '--nofork', '--print-address=' + str(w)],
                           pass_fds=[w], stdout=subprocess.DEVNULL, stderr=open(root / 'dbus.log', 'w'), start_new_session=True)
    os.close(w)
    procs.append(bus)
    ready, _, _ = select.select([r], [], [], 20)
    if not ready:
        raise SystemExit('dbus-daemon did not report an address within 20 s')
    address = os.read(r, 512).decode().strip()
    os.close(r)
    return procs, display, address


def wrap_prefix(root, binary, display):
    x = f'/tmp/.X11-unix/X{display[1:]}'
    argv = ['bwrap', '--die-with-parent', '--unshare-pid', '--unshare-ipc', '--unshare-uts', '--unshare-cgroup-try',
            '--unshare-net', '--ro-bind', '/', '/', '--proc', '/proc', '--dev', '/dev', '--tmpfs', '/home', '--tmpfs', '/run',
            '--tmpfs', '/tmp', '--tmpfs', '/sys', '--ro-bind', str(binary), str(binary), '--bind', str(root), str(root),
            '--ro-bind', x, x, '--chdir', str(root), '--']
    # The app resolves repo_root() from its own executable path and runs helper scripts from <root>/island (palette.py ...).
    for anc in Path(binary).resolve().parents:
        if (anc / 'island' / 'palette.py').is_file() and (anc / 'island-tauri' / 'run.sh').is_file():
            argv[argv.index('--chdir'):argv.index('--chdir')] = [
                '--ro-bind', str(anc / 'island'), str(anc / 'island'),
                '--ro-bind', str(anc / 'island-tauri/run.sh'), str(anc / 'island-tauri/run.sh')]
            break
    else:
        raise SystemExit(f'cannot find <repo>/island + island-tauri/run.sh above {binary}; the app would have no helper scripts')
    return argv


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--bin', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--plan', required=True)
    ap.add_argument('--scratch', default=str(DEFAULT_SCRATCH))
    ap.add_argument('--island-shots', default=str(SKILL))
    ap.add_argument('--only', default='', help='comma list of state ids (debugging)')
    ap.add_argument('--idle-seconds', type=float, default=5.0)
    ap.add_argument('--no-freeze-clock', action='store_true')
    ap.add_argument('--keep-root', action='store_true')
    ap.add_argument('--probe', default='', help='JS expression evaluated after opening --probe-view; prints the result')
    ap.add_argument('--probe-view', default='terminal')
    args = ap.parse_args()
    args.only = {s for s in args.only.split(',') if s}
    binary, out = Path(args.bin), Path(args.out)
    if not binary.is_absolute() or not os.access(binary, os.X_OK):
        raise SystemExit(f'--bin must be an absolute executable path: {binary}')
    if not out.is_absolute():
        raise SystemExit('--out must be absolute')
    for tool in ('Xvfb', 'dbus-daemon', 'findmnt', 'bwrap'):
        if not shutil.which(tool):
            raise SystemExit(f'missing tool: {tool}')
    plan = load_plan(args.plan)
    skill = Path(args.island_shots)
    src = skill.read_text()
    out.mkdir(parents=True, exist_ok=True)

    scratch = Path(args.scratch)
    scratch.mkdir(parents=True, exist_ok=True)
    root = Path(tempfile.mkdtemp(prefix='r-', dir=scratch))
    root.chmod(0o700)
    doc_before = findmnt_doc()
    saved_env = dict(os.environ)
    os.environ.clear()                       # env -i equivalent for this process and everything it spawns
    os.environ.update(clean_env())
    helpers = []
    try:
        fixture = write_fixture(root, plan)
        xr = root / 'xr'
        xr.mkdir(mode=0o700)
        (xr / 'SENTINEL').write_text('private parity runtime dir\n')
        helpers, display, bus = start_helpers(root)
        os.environ['DISPLAY'] = display      # the private one; `import` / Xlib in this process use it
        isolation_env = {
            'DISPLAY': display, 'DBUS_SESSION_BUS_ADDRESS': bus,
            'DBUS_SYSTEM_BUS_ADDRESS': f'unix:path={root}/no-system-bus',
            'XDG_RUNTIME_DIR': str(xr), 'XDG_SESSION_TYPE': 'x11',
            'PULSE_SERVER': f'unix:{root}/invalid-pulse', 'PULSE_RUNTIME_PATH': str(xr / 'invalid-pulse-dir'),
            'PIPEWIRE_REMOTE': f'{root}/invalid-pipewire', 'PIPEWIRE_RUNTIME_DIR': str(xr),
            'ALSA_CONFIG_PATH': '/dev/null', 'GSETTINGS_BACKEND': 'memory', 'GTK_A11Y': 'none',
            'LIBGL_ALWAYS_SOFTWARE': '1', 'WEBKIT_DISABLE_DMABUF_RENDERER': '1',
            'P9A_FIXTURE': str(fixture), 'P9A_ROOT': str(root),
        }
        # WebKit cannot nest its bwrap. The outer mandatory bwrap is the sandbox.
        isolation_env['WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS'] = '1'
        prefix = wrap_prefix(root, binary, display)

        # ---- anchored patches to the skill's lifecycle -----------------------------------------------
        live_fixture = re.search(r"(?m)^LIVE = Path\.home\(\).*\nif not \(LIVE / 'settings\.json'\)\.exists\(\):\n    LIVE = Path\([^\n]+\)\n", src)
        if not live_fixture:
            raise SystemExit('island-shots.py LIVE fixture anchor changed; refusing to run')
        src = patch_once(src, live_fixture[0],
                         "LIVE = Path(P9A_ISOLATION_ENV['P9A_FIXTURE'])  # parity-tauri: generated sentinel fixture, never the user's config\n", 'LIVE fixture')
        src = patch_once(src, "tempfile.TemporaryDirectory(prefix='monolith-shots-', dir=os.environ.get('TMPDIR'))",
                         "P9A_TMP(prefix='s-', dir=P9A_ISOLATION_ENV['P9A_ROOT'])", 'short temp dir')
        src = patch_once(src, "base = Path(d); env = os.environ.copy()", "base = Path(d); env = dict(P9A_BASE_ENV)", 'scrubbed env')
        src = patch_once(src, "settings.update(clickSounds=False, displayBackend='x11')",
                         "settings.update(clickSounds=False, displayBackend='x11'); assert settings.get('terminalScrollback') == %d, 'fixture settings missing'" % SENTINEL_SCROLLBACK, 'sentinel assert')
        src = patch_once(src, "env.pop('WAYLAND_DISPLAY', None)",
                         "env.pop('WAYLAND_DISPLAY', None); env.update(P9A_ISOLATION_ENV); assert not any(k in env for k in ('WAYLAND_DISPLAY','SSH_AUTH_SOCK','XDG_SESSION_ID'))", 'isolation env')
        src = patch_once(src, "app = subprocess.Popen([str(BIN), '--test-instance',",
                         "app = subprocess.Popen(P9A_PREFIX + [str(BIN), '--test-instance',", 'launch wrapper')
        src = patch_once(src, "subprocess.run(['import', '-window', 'root', str(OUT / '00-idle.png')], check=True)\n        if MODE == 'anim':",
                         "P9A_RUN(globals()); raise SystemExit(0)\n        if MODE == 'anim':", 'parity mode hook')

        sys.argv = [str(skill), str(binary), str(out), 'parity-tauri']
        scope = {'__name__': '__main__', '__file__': str(skill), 'P9A_BASE_ENV': clean_env(), 'P9A_ISOLATION_ENV': isolation_env,
                 'P9A_PREFIX': prefix}

        def run_states(g):
            runner = Runner(g, args, plan, out)
            runner.meta_isolation = {'sandbox': 'bwrap' if prefix else 'none (--no-bwrap)', 'display': display}
            try:
                runner.run()
            finally:
                runner.finish_isolation = True

        scope['P9A_RUN'] = run_states

        class P9A_TMP:      # like TemporaryDirectory, but removal is left to our own root cleanup so --keep-root keeps app.log
            def __init__(self, prefix, dir):
                self.path = tempfile.mkdtemp(prefix=prefix, dir=dir)

            def __enter__(self):
                return self.path

            def __exit__(self, *a):
                return False
        scope['P9A_TMP'] = P9A_TMP
        scope['P9A_GRABBER'] = Grabber()  # redirect before the island maps
        try:
            exec(compile(src, str(skill), 'exec'), scope)
        except SystemExit as e:
            if e.code not in (0, None):
                raise
    finally:
        for p in reversed(helpers):
            try:
                os.killpg(p.pid, signal.SIGTERM)
                p.wait(8)
            except (ProcessLookupError, subprocess.TimeoutExpired):
                try:
                    os.killpg(p.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
        doc_after = findmnt_doc()
        os.environ.clear()
        os.environ.update(saved_env)
        if not args.keep_root:
            shutil.rmtree(root, ignore_errors=True)
        log('findmnt /run/user/1000/doc unchanged:', doc_before == doc_after, '|', doc_after or '(not mounted)')


if __name__ == '__main__':
    main()
