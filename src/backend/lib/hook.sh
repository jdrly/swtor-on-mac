# shellcheck shell=bash
PRELOADERS="wine-preloader wine64-preloader"
wrapper=$BACKEND/wrapper-arm64.sh

legacy_wrapper() {
  [ -f "$1" ] && [ -x "$1" ] && grep -qF SWTOR_ON_MAC_WRAPPER "$1" &&
    grep -qxF "CONF=\"$SOM/env\"" "$1"
}

stock() { [ -f "$1" ] && [ -x "$1" ] && [[ $(file -b "$1") = Mach-O* ]]; }
changing() { proto_notice changing; die "The launcher is updating"; }

hook_state() {
  local b live saved stamp hash expected state=ok
  if [ ! -d "$APP" ]; then
    echo no_official
    return 0
  fi
  for b in $PRELOADERS; do
    live=$BIN/$b saved=$REAL/$b stamp=$SOM/$b.arm64.sha256
    if [ ! -f "$live" ] || [ -L "$live" ] || [ ! -s "$live" ]; then
      state=missing
      continue
    fi
    if stock "$live"; then
      state=missing
      continue
    fi
    if ! grep -qxF '# SWTOR_ON_MAC_ARM64_WRAPPER' "$live"; then
      echo foreign
      return 0
    fi
    if [ ! -x "$live" ] || [ ! -f "$stamp" ] || [ -L "$stamp" ] || ! stock "$saved"; then
      state=missing
      continue
    fi
    hash=$("${SHA[@]}" <"$saved") || { state=missing; continue; }
    expected=$(cat "$stamp") || { state=missing; continue; }
    if [ "${hash%% *}" != "$expected" ]; then
      state=missing
    fi
  done
  echo "$state"
}

check_route() {
  local b settle=20 newest exe changed=0
  [ -d "$APP" ] || die "Official app missing"
  exe=$(plutil -extract CFBundleExecutable raw -o - "$APP/Contents/Info.plist") || changing
  case "$exe" in ''|*/*) changing ;; esac
  [ -f "$APP/Contents/MacOS/$exe" ] && [ -x "$APP/Contents/MacOS/$exe" ] || changing
  safe_path "$BIN"
  safe_path "$REAL"
  stock "$BIN/wine64" || changing
  for b in $PRELOADERS; do
    safe_path "$BIN/$b"
    safe_path "$REAL/$b"
    [ -s "$BIN/$b" ] && [ -f "$BIN/$b" ] || changing
    cmp -s "$wrapper" "$BIN/$b" || legacy_wrapper "$BIN/$b" || changed=1
  done
  [ "$changed" = 1 ] || return 0
  if [ -n "$ROOT" ]; then settle=${SWTOR_ON_MAC_SETTLE:-20}; fi
  if [ "$settle" != 0 ]; then
    if [ "$(uname -s)" = Darwin ]; then
      newest=$(find "$BIN" -maxdepth 1 -exec stat -f %m {} + | sort -n | tail -1) || changing
    else
      newest=$(find "$BIN" -maxdepth 1 -exec stat -c %Y {} + | sort -n | tail -1) || changing
    fi
    case "$newest" in ''|*[!0-9]*) changing ;; esac
    [ $(( $(date +%s) - newest )) -ge "$settle" ] || changing
  fi
}

update_hook() {
  local mode=$1 b live saved stamp hash expected was_stock target
  check_route
  ensure_dir "$REAL"
  for b in $PRELOADERS; do
    live=$BIN/$b saved=$REAL/$b stamp=$SOM/$b.arm64.sha256
    safe_path "$stamp"
    target=$wrapper
    if [ "$mode" = rollback ]; then
      target=$LEGACY/$b
      safe_path "$target"
      legacy_wrapper "$target" || die "Previous wrapper missing"
    fi
    was_stock=0
    if stock "$live"; then
      was_stock=1
      [ "$mode" != migrate ] || changing
      if [ "$mode" != uninstall ]; then
        cp -p "$live" "$WORK/stock"
        cmp -s "$live" "$WORK/stock" || changing
        replace "$saved" "$WORK/stock"
      fi
    else
      grep -qxF '# SWTOR_ON_MAC_ARM64_WRAPPER' "$live" ||
        { [ "$mode" = migrate ] && legacy_wrapper "$live"; } ||
        { [ "$mode" = rollback ] && cmp -s "$live" "$target"; } || die "Unknown launcher hook"
      stock "$saved" || die "Missing original preloader"
      hash=$("${SHA[@]}" <"$saved")
      expected=""
      if [ -f "$stamp" ]; then expected=$(cat "$stamp"); fi
      if { [ "$mode" = migrate ] || [ "$mode" = rollback ]; } && [ "${hash%% *}" != "$expected" ]; then
        safe_path "$SOM/install-manifest.json"
        expected=$(plutil -extract "original_preloaders_sha256.$b" raw -o - "$SOM/install-manifest.json") || expected=""
      fi
      [ "${hash%% *}" = "$expected" ] || die "Original preloader changed"
    fi
    if [ "$mode" = uninstall ]; then
      if [ "$was_stock" = 0 ]; then
        cp -p "$saved" "$WORK/original"
        cmp -s "$saved" "$WORK/original" || die "Cannot restore preloader"
        replace "$live" "$WORK/original"
      fi
      replace "$saved"
      replace "$stamp"
      continue
    fi
    if [ "$was_stock" = 1 ] || [ "$mode" = migrate ]; then
      hash=$("${SHA[@]}" <"$saved")
      echo "${hash%% *}" >"$WORK/hash"
      replace "$stamp" "$WORK/hash"
    fi
    if [ -x "$live" ] && cmp -s "$target" "$live"; then continue; fi
    install -m 755 "$target" "$WORK/wrapper"
    replace "$live" "$WORK/wrapper"
    cmp -s "$live" "$target" && [ -x "$live" ] || die "Launcher hook verification failed"
    if [ "$mode" = migrate ] && [ -n "$ROOT" ] && [ "${SWTOR_ON_MAC_TEST_FAULT:-}" = hook ]; then
      die "Injected hook failure"
    fi
  done
  if [ "$mode" = uninstall ]; then
    for b in hold-launcher setsid-exec; do
      if [ -f "$REAL/$b" ]; then replace "$REAL/$b"; fi
    done
    if [ -z "$(ls -A "$REAL")" ]; then replace "$REAL"; fi
  fi
}
