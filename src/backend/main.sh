#!/bin/bash
set -euo pipefail
export LC_ALL=C
unset WINE_MAC_STEAM_OVERLAY
for key in "${!SWTOR_OVERLAY@}" "${!D9MT_OVERLAY@}"; do unset "$key"; done
umask 077
echo '@protocol 1'
BACKEND="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=src/backend/lib/protocol.sh
. "$BACKEND/lib/protocol.sh"
# shellcheck source=src/backend/lib/paths.sh
. "$BACKEND/lib/paths.sh"
# shellcheck source=src/backend/lib/transaction.sh
. "$BACKEND/lib/transaction.sh"
# shellcheck source=src/backend/lib/lock.sh
. "$BACKEND/lib/lock.sh"
# shellcheck source=src/backend/lib/settings.sh
. "$BACKEND/lib/settings.sh"
# shellcheck source=src/backend/lib/components.sh
. "$BACKEND/lib/components.sh"
# shellcheck source=src/backend/lib/identity.sh
. "$BACKEND/lib/identity.sh"
# shellcheck source=src/backend/lib/hook.sh
. "$BACKEND/lib/hook.sh"
# shellcheck source=src/backend/lib/migrate.sh
. "$BACKEND/lib/migrate.sh"
# shellcheck source=src/backend/lib/lifecycle.sh
. "$BACKEND/lib/lifecycle.sh"
# shellcheck source=src/backend/lib/prewarm.sh
. "$BACKEND/lib/prewarm.sh"
# shellcheck source=src/backend/lib/fit_window.sh
. "$BACKEND/lib/fit_window.sh"
# shellcheck source=src/backend/lib/play.sh
. "$BACKEND/lib/play.sh"

trap finish EXIT
trap 'exit 1' HUP TERM INT
# Filesystem errors can contain account names and untrusted line breaks.
exec 2>/dev/null
command=${1:-}
case "$command" in
  fit-window) ;;
  prepare-play) [ "$#" = 1 ] || { [ "$#" = 2 ] && [ "$2" = --skip-prewarm ]; } || die "Unexpected argument" ;;
  settings-set) [ "$#" = 3 ] || die "Expected a key and value" ;;
  status|settings-get|settings-reset|install|repair|reset-prefix|migrate|rollback|uninstall)
    [ "$#" = 1 ] || die "Unexpected argument" ;;
  *) die "Unknown command $command" ;;
esac
case "$command" in
  status|settings-get) ;;
  *)
    if [ -n "${SWTOR_ON_MAC_DRY_RUN:-}" ]; then proto_notice dry-run; proto_done; exit 0; fi
    acquire ;;
esac
generation
case "$command" in
  status)
    proto_kv generation "$active"
    if [ -d "$APP" ]; then proto_kv official_app "$APP"; else proto_kv official_app missing; fi
    if legacy_present; then proto_kv legacy 1; else proto_kv legacy 0; fi
    if [ "$active" = arm64 ]; then
      if engine_sync_ok; then proto_kv engine_sync ok; else proto_kv engine_sync needs_update; fi
      proto_kv hook_state "$(hook_state)"
    fi
    if settings_valid; then proto_kv settings_state ok; else proto_kv settings_state invalid; fi ;;
  settings-get)
    if [ -e "$SETTINGS" ] || [ -L "$SETTINGS" ] || [ "$active" = arm64 ]; then settings_load; fi
    for key in $base_keys $overlay_keys cursor_size; do proto_kv "$key" "${!key}"; done ;;
  settings-set)
    if [ -e "$SETTINGS" ] || [ -L "$SETTINGS" ] || [ "$active" = arm64 ]; then settings_load; fi
    set_value "$2" "$3" || die "Invalid setting $2"
    settings_write ;;
  settings-reset)
    settings_reset ;;
  *)
    check_session
    case "$command" in
      install|migrate|repair) install_backend "$command" ;;
      fit-window) require_arm64; settings_load; shift; fit_window "$@" || true ;;
      prepare-play) prepare_play "${2:-}" ;;
      reset-prefix)
        check_floor
        require_arm64
        verify_prefix
        components_match || die "Repair the engine"
        settings_load
        reset_prewarm
        new_prefix reset
        install_d3d9
        sync_mac_driver ;;
      rollback) rollback ;;
      uninstall) uninstall ;;
    esac ;;
esac
committed=1
case "$command" in install|migrate|repair|rollback|uninstall) register_identity ;; esac
if [ "$command" = prepare-play ]; then proto_ready broadsword-mac "$APP"; fi
proto_done
