# shellcheck shell=bash
PRELOADERS="wine-preloader wine64-preloader"
wrapper=$BACKEND/lib/preloader.sh

legacy_wrapper() {
  [ -f "$1" ] && [ -x "$1" ] && grep -qF SWTOR_ON_MAC_WRAPPER "$1" &&
    grep -qxF "CONF=\"$SOM/env\"" "$1"
}

stock() { [ -f "$1" ] && [ -x "$1" ] && [[ $(file -b "$1") = Mach-O* ]]; }
changing() { proto_notice changing; die "The launcher is updating"; }

check_route() {
  local b settle=20 newest exe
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
  done
  if [ -n "$ROOT" ]; then settle=${SWTOR_ON_MAC_SETTLE:-20}; fi
  if [ "$settle" != 0 ]; then
    if [ "$(uname -s)" = Darwin ]; then
      newest=$(find "$BIN" -maxdepth 1 -exec stat -f %m {} + | sort -n | tail -1)
    else
      newest=$(find "$BIN" -maxdepth 1 -exec stat -c %Y {} + | sort -n | tail -1)
    fi
    [ $(( $(date +%s) - newest )) -ge "$settle" ] || changing
  fi
}

update_hook() {
  local mode=$1 b live saved stamp hash expected was_stock
  check_route
  ensure_dir "$REAL"
  for b in $PRELOADERS; do
    live=$BIN/$b saved=$REAL/$b stamp=$SOM/$b.arm64.sha256
    safe_path "$stamp"
    was_stock=0
    if stock "$live"; then
      was_stock=1
      [ "$mode" != migrate ] || changing
      # A launcher update can replace just one of the two preloaders.
      if [ "$mode" != uninstall ]; then
        cp -p "$live" "$WORK/stock"
        cmp -s "$live" "$WORK/stock" || changing
        replace "$saved" "$WORK/stock"
      fi
    else
      if ! grep -qxF '# SWTOR_ON_MAC_ARM64_WRAPPER' "$live"; then
        [ "$mode" = migrate ] && legacy_wrapper "$live" || die "Unknown launcher hook"
      fi
      stock "$saved" || die "Missing original preloader"
      hash=$("${SHA[@]}" <"$saved")
      if [ "$mode" = migrate ]; then
        expected=$(plutil -extract "original_preloaders_sha256.$b" raw -o - "$SOM/install-manifest.json")
      else
        [ -f "$stamp" ] || die "Missing original preloader hash"
        expected=$(cat "$stamp")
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
    if [ "$mode" = rollback ]; then
      legacy_wrapper "$LEGACY/$b" || die "Previous wrapper missing"
      cp -p "$LEGACY/$b" "$WORK/wrapper"
    elif [ -x "$live" ] && cmp -s "$wrapper" "$live"; then
      continue
    else
      install -m 755 "$wrapper" "$WORK/wrapper"
    fi
    replace "$live" "$WORK/wrapper"
    if [ "$mode" != rollback ]; then
      cmp -s "$live" "$wrapper" && [ -x "$live" ] || die "Launcher hook verification failed"
    fi
    if [ "$mode" = migrate ] && [ -n "$ROOT" ] && [ "${SWTOR_ON_MAC_TEST_FAULT:-}" = hook ]; then
      die "Injected hook failure"
    fi
  done
  if [ "$mode" = uninstall ] && [ -z "$(ls -A "$REAL")" ]; then replace "$REAL"; fi
}
