# shellcheck shell=bash
check_floor() {
  local version="" pattern='^[0-9]{1,3}(\.[0-9]+){0,2}$'
  if [ -n "$ROOT" ]; then version=${SWTOR_ON_MAC_TEST_MACOS_VERSION:-}; fi
  if [ -z "$version" ]; then version=$(sw_vers -productVersion 2>/dev/null || true); fi
  [[ $version =~ $pattern ]] && [ "${version%%.*}" -ge 27 ] || die "macOS 27 or later is required"
}

prepare_play() {
  check_floor
  require_arm64
  proto_step verify active "Checking the installation"
  components_match "$ENGINE" "$MANIFEST" || die "Repair the engine"
  verify_prefix
  settings_load
  verify_identity
  write_env
  update_hook play
  proto_step verify "done" "Ready to play"
}
