# shellcheck shell=bash
generation() {
  safe_path "$GENERATION"
  active=none
  if [ -e "$GENERATION" ]; then
    [ -f "$GENERATION" ] || die "Invalid generation"
    active=$(cat "$GENERATION")
    case "$active" in arm64|legacy) ;; *) die "Invalid generation" ;; esac
  elif legacy_present && { legacy_wrapper "$BIN/wine-preloader" || legacy_wrapper "$BIN/wine64-preloader"; }; then
    active=legacy
  fi
}

require_arm64() { [ "$active" = arm64 ] || die "ARM64 installation is not active"; }

activate() {
  echo "$1" >"$WORK/generation"
  replace "$GENERATION" "$WORK/generation"
}

install_backend() {
  local mode=$1 dir
  check_floor
  if [ "$mode" = migrate ]; then
    [ "$active" = legacy ] || die "No previous installation to migrate"
    save_legacy "$mode"
  elif [ "$mode" = repair ]; then
    require_arm64
    verify_prefix
  elif [ "$active" = legacy ]; then
    die "Migrate the previous installation first"
  elif [ "$active" = none ] && legacy_present; then
    save_legacy "$mode"
  fi
  safe_path "$CACHE"
  stage_components
  proto_progress 0.5 "Preparing settings"
  if [ -e "$SETTINGS" ]; then
    settings_load
  elif [ "$mode" = repair ]; then
    die "Cannot read settings"
  else
    if [ "$mode" = migrate ]; then settings_import_legacy; fi
    settings_write
  fi
  if [ -e "$PREFIX" ]; then verify_prefix; else new_prefix "$mode"; fi
  install_d3d9
  mkdir -p "${CACHE%/*}"
  ensure_dir "$CACHE"
  for dir in d9mt mullion fex; do ensure_dir "$CACHE/$dir"; done
  if [ "$mode" = repair ]; then reset_prewarm; import_state repair; fi
  write_env
  stage_identity
  proto_step hook active "Checking the launcher hook"
  update_hook "$mode"
  sync_mac_driver
  activate arm64
  proto_step hook "done" "Launcher hook installed"
}

uninstall() {
  local item
  require_arm64
  reset_prewarm
  update_hook uninstall
  restore_identity
  for item in "$ENGINE" "$MANIFEST" "$SETTINGS" "$OVERLAY_SETTINGS" "$CURSOR_SETTINGS" "$ENV_FILE" "$GENERATION" "$STATE_IMPORT"; do
    replace "$item"
  done
}

check_session() {
  local processes process
  [ -z "$ROOT" ] || return 0
  processes=$("$BACKEND/../helpers/hold-launcher" --paths)
  while IFS= read -r process; do
    case "${process#* }" in
      "$APP/Contents/MacOS/mac_wine") continue ;;
      "$ENGINE/"*|"$SOM/engine/"*|"$WINE/"*|"$APP/"*|*/swtor.exe|*/swtor_RC2.exe)
        die "Close the launcher and game first" ;;
    esac
  done <<<"$processes"
}
