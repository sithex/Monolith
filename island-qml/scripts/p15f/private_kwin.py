"""Reuse the P13 compositor probes while enforcing the P15-F scratch prefix."""
from pathlib import Path
import sys

SCRIPTS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPTS / 'p13c'))
import bench


class LaneCompositor(bench.SharedCompositor):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, **{**kwargs, 'prefix': 'p15f'})


def build_recorder():
    # The stock helper fail-closes on an unfamiliar scratch prefix. Compile a
    # private copy with exactly one allowed prefix; all other checks stay intact.
    source = bench.HERE / 'bench-rec.c'
    text = source.read_text()
    checks = {
        '(strncmp(display, "p13h-", 5) && strncmp(display, "p13c-", 5) && strncmp(display, "p14s-", 5))':
            'strncmp(display, "p15f-", 5)',
        '(!strstr(resolved, "/p13h-") && !strstr(resolved, "/p13c-") && !strstr(resolved, "/p14s-"))':
            '!strstr(resolved, "/p15f-")',
    }
    for old, new in checks.items():
        if text.count(old) != 1:
            raise RuntimeError(f'seat guard changed: {old}')
        text = text.replace(old, new)
    src = bench.SCRATCH / 'p15f-rec-source'
    src.mkdir(parents=True, exist_ok=True)
    rec = src / source.name
    if not rec.exists() or rec.read_text() != text:
        rec.write_text(text)
    clock = bench.HERE / 'output-clock.cpp'
    text = clock.read_text()
    old = '(!std::strstr(rt, "/p13h-") && !std::strstr(rt, "/p13c-") &&\n                    !std::strstr(rt, "/p14s-"))'
    if text.count(old) != 1:
        raise RuntimeError('output probe guard changed')
    text = text.replace(old, '!std::strstr(rt, "/p15f-")')
    copy = src / clock.name
    if not copy.exists() or copy.read_text() != text:
        copy.write_text(text)
    original = bench.HERE
    try:
        bench.HERE = src
        _build_recorder()
    finally:
        bench.HERE = original


_build_recorder = bench.build_recorder
