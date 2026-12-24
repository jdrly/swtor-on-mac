# shellcheck shell=bash
legacy_present() {
  [ -x "$SOM/engine/bin/wine" ] && [ -d "$SOM/prefix/drive_c/users" ] && [ -s "$SOM/env" ]
}

copy_users() {
  local users=$1/drive_c/users src dst rel match="*/AppData/Local/SWTOR/swtor/settings"
  safe_path "$users"
  [ "$2" != reset ] || match="*/AppData/Local/SWTOR"
  # Stay within the prefix. Wine can link Documents to the real home folder.
  find "$users" -type d \( -path "$match" -o -name Screenshots -o -name CombatLogs \) \
    -prune -print0 >"$WORK/dirs"
  while IFS= read -r -d '' src; do
    rel=${src#"$users/"}
    dst=$WORK/prefix/drive_c/users/$rel
    inventory "$src" "$2" >"$WORK/before" || die "Cannot read player data"
    mkdir -p "${dst%/*}"
    cp -RP "$src" "$dst"
    if [ "$2" = migrate ]; then
      find "$dst" -name ContextError.ini -type f -exec rm {} +
    fi
    inventory "$dst" >"$WORK/after" && cmp -s "$WORK/before" "$WORK/after" ||
      die "Player data verification failed"
  done <"$WORK/dirs"
}

new_prefix() {
  proto_step prefix active "Preparing a fresh prefix"
  mkdir -p "$WORK/prefix/drive_c/users"
  case "$1" in
    migrate) copy_users "$SOM/prefix" migrate ;;
    reset) copy_users "$PREFIX" reset ;;
  esac
  if [ -z "$ROOT" ] || [ -z "${SWTOR_ON_MAC_COMPONENT_SOURCE:-}" ]; then
    WINEPREFIX="$WORK/prefix" WINEDEBUG=-all FEX_HARDWARE_TSO=1 \
      "$RUNTIME/bin/wine" wineboot -i >/dev/null 2>&1 || die "Cannot initialize the prefix"
    WINEPREFIX="$WORK/prefix" "$RUNTIME/bin/wineserver" -w >/dev/null 2>&1 || die "Wine did not finish"
    [ -s "$WORK/prefix/system.reg" ] || die "Incomplete prefix"
  fi
  echo arm64 >"$WORK/prefix/.generation"
  replace "$PREFIX" "$WORK/prefix"
  proto_step prefix "done" "Prefix ready"
}

verify_prefix() {
  safe_path "$PREFIX/drive_c/users"
  safe_path "$PREFIX/.generation"
  [ -d "$PREFIX/drive_c/users" ] && [ -f "$PREFIX/.generation" ] &&
    [ "$(cat "$PREFIX/.generation")" = arm64 ] || die "Invalid ARM64 prefix"
  if [ -z "$ROOT" ] || [ -z "${SWTOR_ON_MAC_COMPONENT_SOURCE:-}" ]; then
    [ -s "$PREFIX/system.reg" ] || die "Incomplete prefix"
  fi
}

save_legacy() {
  local b
  legacy_present || die "Previous installation is incomplete"
  [ ! -e "$LEGACY" ] || die "Previous backup already exists"
  mkdir "$WORK/legacy"
  safe_path "$IDENTITY"
  if [ -d "$IDENTITY" ]; then cp -RP "$IDENTITY" "$WORK/legacy/identity"; fi
  if [ "$1" = migrate ]; then
    for b in $PRELOADERS; do
      safe_path "$BIN/$b"
      legacy_wrapper "$BIN/$b" || die "Restore the previous launcher hook before migrating"
      cp -p "$BIN/$b" "$WORK/legacy/$b"
    done
  fi
  replace "$LEGACY" "$WORK/legacy"
}

restore_identity() {
  safe_path "$LEGACY/identity"
  replace "$IDENTITY"
  if [ -d "$LEGACY/identity" ]; then
    cp -RP "$LEGACY/identity" "$WORK/previous"
    replace "$IDENTITY" "$WORK/previous"
  fi
  replace "$LEGACY"
}

rollback() {
  legacy_present && [ -f "$LEGACY/wine-preloader" ] || die "No previous installation to restore"
  update_hook rollback
  restore_identity
  activate legacy
}
