# shellcheck shell=bash
busy() { proto_notice busy; die "Another operation is in progress"; }

acquire() {
  local pid
  safe_path "$LOCK"
  safe_path "$SOM/.lock"
  mkdir -p "$SOM"
  # Defer cancellation between mkdir and recording ownership for the EXIT trap.
  local cancelled=0
  trap 'cancelled=1' HUP TERM INT
  # Serialize stale-owner checks so a second reaper never removes a new owner's lock.
  if ! mkdir "$LOCK" 2>/dev/null; then
    mkdir "$LOCK.reap" 2>/dev/null || busy
    reaping=1
    [ -f "$LOCK/pid" ] && [ ! -L "$LOCK/pid" ] || busy
    pid=$(cat "$LOCK/pid") || busy
    case "$pid" in ''|0*|*[!0-9]*) busy ;; esac
    if kill -0 "$pid" 2>/dev/null; then busy; fi
    if [ "$SOM/.lock/backend-pid" -ef "$LOCK/pid" ]; then
      rm "$SOM/.lock/backend-pid"
      rmdir "$SOM/.lock"
    fi
    rm "$LOCK/pid"
    rmdir "$LOCK"
    mkdir "$LOCK" 2>/dev/null || busy
  fi
  locked=1
  echo "$$" >"$LOCK/pid"
  if [ "$reaping" = 1 ]; then rmdir "$LOCK.reap"; reaping=0; fi
  # The 0.1 installer also takes .lock before changing the preloaders.
  mkdir "$SOM/.lock" 2>/dev/null || busy
  legacy_locked=1
  ln "$LOCK/pid" "$SOM/.lock/backend-pid"
  # shellcheck disable=SC2034 # Shared transaction directory.
  WORK=$(mktemp -d "$SOM/.stage.XXXXXX")
  trap 'exit 1' HUP TERM INT
  [ "$cancelled" = 0 ] || exit 1
}

release() {
  if [ "$legacy_locked" = 1 ]; then rm -f "$SOM/.lock/backend-pid"; rmdir "$SOM/.lock"; fi
  if [ "$locked" = 1 ]; then rm -f "$LOCK/pid"; rmdir "$LOCK"; fi
  if [ "$reaping" = 1 ]; then rmdir "$LOCK.reap"; fi
}
