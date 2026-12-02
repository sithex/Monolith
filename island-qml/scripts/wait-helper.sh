#!/usr/bin/env bash
# Portable bounded wait helpers for private test/gate scripts (replaces personal hermes-wait).

monolith_wait() {
  local kind="$1"
  shift
  case "$kind" in
    file)
      local path="$1" timeout_s="${2:-15}" deadline=$((SECONDS + ${2:-15}))
      while [[ ! -e "$path" && ! -S "$path" ]]; do
        (( SECONDS >= deadline )) && return 124
        sleep 0.05
      done
      ;;
    log)
      local path="$1" regex="$2" timeout_s="${3:-15}" deadline=$((SECONDS + ${3:-15}))
      while ! { [[ -f "$path" ]] && grep -qE -- "$regex" "$path"; }; do
        (( SECONDS >= deadline )) && return 124
        sleep 0.05
      done
      ;;
    pid)
      local pid="$1" timeout_s="${2:-3600}" deadline=$((SECONDS + ${2:-3600}))
      while kill -0 "$pid" 2>/dev/null; do
        (( SECONDS >= deadline )) && return 124
        sleep 0.2
      done
      ;;
    cmd)
      local cmd="$1" interval_s="${2:-1}" timeout_s="${3:-30}" deadline=$((SECONDS + ${3:-30}))
      while ! bash -c "$cmd" >/dev/null 2>&1; do
        (( SECONDS >= deadline )) && return 124
        sleep "$interval_s"
      done
      ;;
    *)
      printf 'monolith_wait: unknown kind %s\n' "$kind" >&2
      return 2
      ;;
  esac
}
