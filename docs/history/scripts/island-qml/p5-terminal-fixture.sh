# Invoked only by the private P5 gate through the saved terminalCommand.
if [[ $- == *i* ]]; then
    PS1='island-test> '
    p5_protocol="${BASH_SOURCE[0]%/*}/p5-terminal-protocol.py"
    p5() { /usr/bin/python3 "$p5_protocol"; }
    # Natural exit may reparent a detached session before the monitor sees it.
    # Keep that separate from the clean-shutdown test of a still-owned tree.
    trap 'if [[ -n ${P5_SESSION_CHILD:-} ]]; then kill -KILL "$P5_SESSION_CHILD" 2>/dev/null; wait "$P5_SESSION_CHILD" 2>/dev/null; fi' EXIT
    return
fi
set -eu
[[ $# == 1 && $1 == 'p5 configured argv' ]] || exit 23
printf 'P5_CUSTOM_ARGV_OK\n'
# Two direct descendants: a separate process group and a separate session.
set -m
/usr/bin/tail -f /dev/null &
printf 'P5_CHILD group %s %s\n' "$$" "$!"
set +m # A group leader cannot create a separate session.
/usr/bin/python3 -c 'import os, signal; os.setsid(); print(f"P5_CHILD session {os.getppid()} {os.getpid()}", flush=True); signal.pause()' &
export P5_SESSION_CHILD=$!
exec /bin/bash --noprofile --rcfile "$0" -i
