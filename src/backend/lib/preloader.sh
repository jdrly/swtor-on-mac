#!/bin/bash
# SWTOR_ON_MAC_ARM64_WRAPPER
real="${0%/*}/../bin-real/${0##*/}"
som="$HOME/Library/Application Support/SWTOR on Mac"
cache="$HOME/Library/Caches/SWTOR on Mac/arm64"
if [ -n "${SWTOR_WRAPPED:-}" ] || [ ! -x "$som/engine-arm64/bin/wine" ] ||
   [ ! -f "$som/env-arm64" ] || [ ! -d "$som/prefix-arm64/drive_c" ] ||
   [ "$(cat "$som/generation" 2>/dev/null)" != arm64 ]; then
  exec "$real" "$@"
fi
shift
game=0
for arg in "$@"; do
  case "$arg" in swtor.exe|swtor_RC2.exe|*/swtor.exe|*/swtor_RC2.exe|*\\swtor.exe|*\\swtor_RC2.exe) game=1 ;; esac
done
while IFS='=' read -r key value; do
  case "$key" in
    WINE_MAC_APP_BUNDLE|WINE_MAC_APP_ICON)
      [ "$game" = 1 ] && [ -e "$som/$value" ] || continue
      value=$som/$value ;;
    WINE_MAC_APP_NAME|WINE_MAC_APP_BUNDLE_ID) [ "$game" = 1 ] || continue ;;
    D9MT_AIR_CACHE|D9MT_PSO_ARCHIVE_DIR) value=$cache/$value ;;
    FEX_HARDWARE_TSO|D9MT_FPS_CAP|MTL_HUD_ENABLED|SWTOR_RENDERER|SWTOR_METALFX|SWTOR_RETINA|\
    SWTOR_NATIVE_FULLSCREEN|SWTOR_FPS_LIMIT_BATTERY|SWTOR_GAME_MODE|SWTOR_PHYSICAL_KEYBOARD|\
    SWTOR_MOUSE_LOOK_SPEED|SWTOR_DEBUG_LOGGING) ;;
    *) exit 1 ;;
  esac
  export "$key=$value"
done <"$som/env-arm64" || exit 1
unset WINELOADER WINELOADERNOEXEC WINEPRELOADRESERVE WINEPRELOADERDUMMYVAR WINESERVERSOCKET WINEDLLPATH
export SWTOR_WRAPPED=1 WINEPREFIX="$som/prefix-arm64"
exec "$som/engine-arm64/bin/wine" "$@"
