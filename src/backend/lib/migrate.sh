# shellcheck shell=bash
legacy_present() {
  [ -x "$SOM/engine/bin/wine" ] && [ -d "$SOM/prefix/drive_c/users" ] && [ -s "$SOM/env" ]
}

copy_users() {
  local users=$1/drive_c/users src dst rel match="*/AppData/Local/SWTOR/swtor/settings"
  local win_user="" source="" profile first="" multiple=0
  safe_path "$users"
  [ "$2" != reset ] || match="*/AppData/Local/SWTOR"
  # Stay within the prefix. Wine can link Documents to the real home folder.
  find "$users" -type d \( -path "$match" -o -name Screenshots -o -name CombatLogs \) \
    -prune -print0 >"$WORK/dirs"
  if [ "$2" = migrate ]; then
    win_user=${USER:-$(id -un)}
    case "$win_user" in ""|*/*|.|..|Public) die "Invalid profile name" ;; esac
    # I keep the original paths if the native profile already has data or the choice is ambiguous.
    while IFS= read -r -d '' src; do
      rel=${src#"$users/"}
      profile=${rel%%/*}
      [ "$profile" != Public ] || continue
      if [ "$users/$profile" -ef "$users/$win_user" ]; then source=""; multiple=1; break; fi
      if [ -z "$first" ]; then first=$profile; fi
      if [ "$profile" != "$first" ]; then multiple=1; fi
      if [ "$rel" = crossover/AppData/Local/SWTOR/swtor/settings ]; then source=crossover; fi
    done <"$WORK/dirs"
    if [ "$multiple" = 0 ]; then source=$first; fi
  fi
  while IFS= read -r -d '' src; do
    rel=${src#"$users/"}
    if [ "${rel%%/*}" = "$source" ]; then rel=$win_user/${rel#*/}; fi
    dst=$WORK/prefix/drive_c/users/$rel
    [ ! -e "$dst" ] || die "Conflicting player data"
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
  local rc=0
  proto_step prefix active "Preparing a fresh prefix"
  mkdir -p "$WORK/prefix/drive_c/users"
  case "$1" in
    migrate) copy_users "$SOM/prefix" migrate ;;
    reset) copy_users "$PREFIX" reset ;;
  esac
  if [ -z "$ROOT" ] || [ -z "${SWTOR_ON_MAC_COMPONENT_SOURCE:-}" ]; then
    env -u WINE_COMPATDB_FILE WINE_COMPATDB='exe=*;emulate_modeset=false
exe=rundll32.exe;dll_overrides=mscoree=' \
      WINEPREFIX="$WORK/prefix" WINEDEBUG=-all FEX_HARDWARE_TSO=1 \
      "$RUNTIME/bin/wine" wineboot -i >/dev/null 2>&1 || rc=$?
    WINEPREFIX="$WORK/prefix" "$RUNTIME/bin/wineserver" -w >/dev/null 2>&1 || die "Wine did not finish"
    [ "$rc" = 0 ] || die "Cannot initialize the prefix"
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
    safe_path "$PREFIX/system.reg"
    [ -f "$PREFIX/system.reg" ] && [ -s "$PREFIX/system.reg" ] || die "Incomplete prefix"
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
    ensure_dir "$SOM/gamemode"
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

valid_state() {
  local dir=${1%/*} header size
  [ ! -L "${dir%/*}" ] && [ ! -L "$dir" ] && [ ! -L "$1" ] && [ -f "$1" ] || return 1
  # I include the trailing NUL in the D9MTSTC magic.
  [ "$(od -An -N8 -tx1 "$1" | tr -d '[:space:]')" = 44394d5453544300 ] || return 1
  header=$(od -An -j8 -N16 -tu4 "$1") && size=$(wc -c <"$1") || return 1
  # shellcheck disable=SC2086 # I split od's version, header size, record size and count.
  set -- $header
  [ "$#" = 4 ] && [ "$1:$2:$3" = 1:64:384 ] && [ "$4" -gt 0 ] && [ "$size" -eq $((64 + 384 * $4)) ]
}

import_state() {
  local dir=$CACHE/d9mt/state name=swtor.exe.d9mtstate darwin src
  safe_path "$STATE_IMPORT"
  if [ "$1" = play ] && [ -e "$STATE_IMPORT" ]; then return; fi
  safe_path "$dir/$name"
  safe_path "$dir/$name.journal"
  if [ ! -e "$dir/$name" ] && [ ! -e "$dir/$name.journal" ]; then
    if [ -n "$ROOT" ]; then darwin=${SWTOR_ON_MAC_TEST_DARWIN_CACHE:-$ROOT/darwin-cache}
    else darwin=$(getconf DARWIN_USER_CACHE_DIR) || darwin=""; fi
    for src in "$darwin" "$H/Library/Caches"; do
      [ -n "$src" ] || continue
      src=${src%/}/d9mt/state/$name
      valid_state "$src" || continue
      cp "$src" "$WORK/state" && valid_state "$WORK/state" && cmp -s "$src" "$WORK/state" ||
        die "Cannot copy pipeline state"
      mkdir -p "$dir"
      if [ ! -L "$src.journal" ] && [ -f "$src.journal" ]; then
        cp "$src.journal" "$WORK/journal" && cmp -s "$src.journal" "$WORK/journal" || die "Cannot copy pipeline journal"
        replace "$dir/$name.journal" "$WORK/journal"
      fi
      replace "$dir/$name" "$WORK/state"
      break
    done
  fi
  if [ ! -e "$STATE_IMPORT" ]; then
    echo 1 >"$WORK/state-import"
    replace "$STATE_IMPORT" "$WORK/state-import"
  fi
}
