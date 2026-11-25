# Invoked only by the private P5 gate through the saved terminalCommand.
# Keep the PID when entering bash so the gate observes the configured command.
set -eu
[[ $# == 1 && $1 == 'p5 configured argv' ]] || exit 23
printf 'P5_CUSTOM_ARGV_OK\n'
# A descendant in a separate process group, still in the PTY session.
set -m
/usr/bin/tail -f /dev/null &
printf 'P5_CHILD %s\n' "$!"
export PS1='island-test> '
exec /bin/bash --noprofile --norc -i
