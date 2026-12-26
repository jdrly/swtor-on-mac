# shellcheck shell=bash
busy() { proto_notice busy; die "Another operation is in progress"; }

stale_empty() {
  [ -n "$(find "$1" -maxdepth 0 -mmin +1 -print)" ] || busy
}

recover_lock() {
  local pid=""
  safe_path "$LOCK/pid"
  if [ -e "$LOCK/pid" ]; then
    [ -f "$LOCK/pid" ] || busy
    pid=$(cat "$LOCK/pid") || busy
  fi
  case "$pid" in
    '') stale_empty "$LOCK"; if [ -e "$LOCK/pid" ]; then stale_empty "$LOCK/pid"; fi ;;
    0*|*[!0-9]*) busy ;;
    *) if kill -0 "$pid" 2>/dev/null; then busy; fi ;;
  esac
  if [ -d "$SOM/.lock" ]; then
    safe_path "$SOM/.lock/backend-pid"
    if [ "$SOM/.lock/backend-pid" -ef "$LOCK/pid" ]; then
      rm "$SOM/.lock/backend-pid"
    else
      # An empty .lock can also belong to a running 0.1 installer.
      [ -n "$pid" ] || busy
      stale_empty "$SOM/.lock"
      ps -axww -o command= | awk '/(^|[ \/])som[.]sh( |$)/ { live=1 } END { exit live }' || busy
    fi
    rmdir "$SOM/.lock" || busy
  fi
  rm -f "$LOCK/pid"
  rmdir "$LOCK" || busy
}

acquire() {
  safe_path "$LOCK"
  safe_path "$LOCK.reap"
  safe_path "$SOM/.lock"
  mkdir -p "$SOM"
  # I keep the directory descriptor until ownership is published. A crash releases
  # the kernel lock even if I was recovering a previous owner's incomplete lock.
  exec 9<"$SOM"
  if [ "$(uname -s)" = Darwin ]; then
    "$BACKEND/../helpers/hold-launcher" --lock-backend <&9 || busy
  else
    flock -n 9 || busy
  fi
  local cancelled=0
  trap 'cancelled=1' HUP TERM INT
  if [ -d "$LOCK.reap" ]; then
    stale_empty "$LOCK.reap"
    rmdir "$LOCK.reap" || busy
  fi
  if [ -d "$LOCK" ]; then recover_lock; fi
  mkdir "$LOCK" || busy
  locked=1
  echo "$$" >"$LOCK/pid"
  # The 0.1 installer also takes .lock before changing the preloaders.
  mkdir "$SOM/.lock" 2>/dev/null || busy
  legacy_locked=1
  ln "$LOCK/pid" "$SOM/.lock/backend-pid"
  exec 9<&-
  # shellcheck disable=SC2034 # Shared transaction directory.
  WORK=$(mktemp -d "$SOM/.stage.XXXXXX")
  trap 'exit 1' HUP TERM INT
  [ "$cancelled" = 0 ] || exit 1
}

release() {
  if [ "$legacy_locked" = 1 ]; then rm -f "$SOM/.lock/backend-pid"; rmdir "$SOM/.lock"; fi
  if [ "$locked" = 1 ]; then rm -f "$LOCK/pid"; rmdir "$LOCK"; fi
}
