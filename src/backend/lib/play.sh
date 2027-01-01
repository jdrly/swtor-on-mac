# shellcheck shell=bash
check_floor() {
  local version="" pattern='^[0-9]{1,3}(\.[0-9]+){0,2}$'
  if [ -n "$ROOT" ]; then version=${SWTOR_ON_MAC_TEST_MACOS_VERSION:-}; fi
  if [ -z "$version" ]; then version=$(sw_vers -productVersion 2>/dev/null || true); fi
  [[ $version =~ $pattern ]] && [ "${version%%.*}" -ge 27 ] || die "macOS 27 or later is required"
}

prepare_play() {
  local synced=0
  check_floor
  require_arm64
  proto_step verify active "Checking the installation"
  if ! components_match; then
    can_sync_bundled || die "Repair the engine"
    proto_step verify active "Updating components"
    stage_components sync
    synced=1
  fi
  verify_prefix
  safe_path "$PREFIX/drive_c/windows/system32/d3d9.dll"
  if [ "$synced" = 1 ] || ! cmp -s "$ENGINE/d3d9.dll" "$PREFIX/drive_c/windows/system32/d3d9.dll"; then
    install_d3d9
  fi
  if [ "$synced" = 1 ]; then
    components_match || die "Repair the engine"
  fi
  cmp -s "$ENGINE/d3d9.dll" "$PREFIX/drive_c/windows/system32/d3d9.dll" || die "Repair DirectX 9"
  settings_load
  verify_identity
  import_state play
  write_env
  update_hook play
  sync_mac_driver
  fit_window || true
  proto_step verify "done" "Installation verified"
  if [ "${1:-}" != --skip-prewarm ]; then prewarm || true; fi
}
