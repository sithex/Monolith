import json
import os
from pathlib import Path
import subprocess
import sys
import time

root, imports = map(Path, sys.argv[1:])
with subprocess.Popen(['/usr/lib/qt6/bin/qml', '-I', imports, root / 'tests/lyrics-cpu.qml'],
                      stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as app:
    def take():
        stat = Path(f'/proc/{app.pid}/stat').read_text().rsplit(') ', 1)[1].split()
        return time.monotonic(), int(stat[11]) + int(stat[12])

    try:
        assert app.stdout is not None
        result, start = {}, {}
        for line in app.stdout:
            text = line.decode().strip()
            if 'P14M_CPU_BEGIN ' in text:
                start[text.rsplit(' ', 1)[1]] = take()
            elif 'P14M_CPU_END ' in text:
                key = text.rsplit(' ', 1)[1]
                now, ticks = take()
                then, start_ticks = start[key]
                result[key] = (ticks - start_ticks) / os.sysconf('SC_CLK_TCK') / (now - then) * 100
            else:
                print(text, file=sys.stderr)
        assert app.wait() == 0 and set(result) == {'scrolling', 'hidden'}, result
        print(json.dumps(result))
    finally:
        if app.poll() is None:
            app.terminate()
