#!/bin/bash
set -eu
ROOT=${SWTOR_ON_MAC_ROOT:-}
BTM_LINE='not allowed by BTM so terminating its subordinates'
btm_stop() {
  local i=0
  [ -n "${BTM_QPID:-}" ] || return 0
  kill "$BTM_QPID" 2>/dev/null || true
  while kill -0 "$BTM_QPID" 2>/dev/null && [ "$i" -lt 5 ]; do sleep 0.2; i=$((i + 1)); done
  kill -KILL "$BTM_QPID" 2>/dev/null || true
  wait "$BTM_QPID" 2>/dev/null || true
  BTM_QPID=""
}
BTM_PREDICATE="process == \"loginwindow\" AND eventMessage CONTAINS \"$BTM_LINE\" AND eventMessage CONTAINS \"Old Republic Launcher\""
cmd_btm_check() {
  local window=${1:-24h} limit=${SWTOR_ON_MAC_BTM_TIMEOUT:-60} st=0 t0=$SECONDS
  case "$window" in [1-9]*[smhd]) ;; *) echo "@error btm-check: the window is a number and s, m, h or d (24h)"; exit 2 ;; esac
  case "${window%?}" in *[!0-9]*) echo "@error btm-check: the window is a number and s, m, h or d (24h)"; exit 2 ;; esac
  case "$limit" in ''|*[!0-9]*) limit=60 ;; esac
  if [ -z "${SWTOR_ON_MAC_BTM_LOG:-}" ] && [ -n "$ROOT" ]; then
    echo "@error btm-check: macOS's log is not read in a sandbox (SWTOR_ON_MAC_BTM_LOG)"; exit 2
  fi
  # the query, a child of this script ($! is the query itself), ended with it in any case
  BTM_OUT=$(mktemp "${TMPDIR:-/tmp}/som-btm.XXXXXX") BTM_QPID=""
  trap 'btm_stop; rm -f "$BTM_OUT"' EXIT
  trap 'exit 2' TERM INT HUP
  if [ -n "${SWTOR_ON_MAC_BTM_LOG:-}" ]; then
    cat "$SWTOR_ON_MAC_BTM_LOG" </dev/null >"$BTM_OUT" 2>/dev/null &
  else
    # (/usr/bin/log, never zsh's log builtin)
    /usr/bin/log show --last "$window" --style compact --info --predicate "$BTM_PREDICATE" </dev/null >"$BTM_OUT" 2>/dev/null &
  fi
  BTM_QPID=$!
  while kill -0 "$BTM_QPID" 2>/dev/null; do
    if [ $((SECONDS - t0)) -ge "$limit" ]; then
      btm_stop
      echo "@error btm-check: the log query ran out of time ($limit s)"; exit 2
    fi
    sleep 0.2
  done
  wait "$BTM_QPID" || st=$?
  BTM_QPID=""
  [ "$st" = 0 ] || { echo "@error btm-check: the log could not be read (status $st)"; exit 2; }
  # (the same test again, loginwindow by the process column: a fixture holds other lines too;
  # without an app=… id, one per minute)
  LC_ALL=C awk -v line="$BTM_LINE" '
    /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] / && $4 ~ /^loginwindow\[/ && index($0, line) && /Old Republic Launcher/ {
      id = match($0, / app=[^ ]+/) ? substr($0, RSTART + 1, RLENGTH - 1) : $1 " " substr($2, 1, 5)
      if (!(id in t)) order[++n] = id
      t[id] = $1 " " substr($2, 1, 8)
    }
    END { for (i = 1; i <= n; i++) print t[order[i]]; exit !n }' "$BTM_OUT" || exit 1
}
case "${1:-}" in
  btm-check) [ "$#" -le 2 ] || exit 2; cmd_btm_check "${2:-}" ;;
  *) echo "Open SWTOR on Mac and choose Upgrade to 0.3.0 to migrate this installation." >&2; exit 2 ;;
esac
