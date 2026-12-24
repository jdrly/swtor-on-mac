#!/bin/bash
# SWTOR_ON_MAC_ARM64_WRAPPER
set -eu
umask 077
som="$HOME/Library/Application Support/SWTOR on Mac"
cache="$HOME/Library/Caches/SWTOR on Mac/arm64"
logs="$HOME/Library/Logs/SWTOR on Mac"
engine=$som/engine-arm64
runtime=$engine/wine.app/Contents/SharedSupport/wine
hold=$engine/hold-launcher
if [ -n "${SWTOR_WRAPPED:-}" ] || [ ! -x "$runtime/bin/wine" ] || [ ! -x "$hold" ] ||
   [ ! -f "$som/env-arm64" ] || [ ! -d "$som/prefix-arm64/drive_c" ] ||
   [ "$(cat "$som/generation" 2>/dev/null)" != arm64 ]; then
  exec "${0%/*}/../bin-real/${0##*/}" "$@"
fi
# The preloader gets the path of Broadsword's loader before the command.
shift
unset WINELOADER WINELOADERNOEXEC WINEPRELOADRESERVE WINEPRELOADERDUMMYVAR WINESERVERSOCKET WINEDLLPATH
unset WINEDLLOVERRIDES WINE_COMPATDB WINE_COMPATDB_FILE WINE_MAC_APP_NAME WINE_MAC_APP_BUNDLE WINE_MAC_APP_BUNDLE_ID WINE_MAC_APP_ICON
unset SWTOR_ATTEMPT_ID WINE_MACDRV_MOUSE_SCALE DXVK_LOG_LEVEL D9MT_PROFILE
unset D9MT_AIR_CACHE D9MT_PSO_ARCHIVE_DIR D9MT_FPS_CAP DXMT_CACHE_DIR
export SWTOR_WRAPPED=1 WINEPREFIX="$som/prefix-arm64" SWTOR_ENGINE="$runtime"
export FEX_HARDWARE_TSO=1 FEX_APP_DATA_LOCATION="$cache/fex" WINEDEBUG=-all
renderer=dx9 fps=0 mouse_speed=1 debug_logging=0
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in
    FEX_HARDWARE_TSO=1) ;;
    SWTOR_RENDERER=dx9|SWTOR_RENDERER=dx12) renderer=${line#*=} ;;
    SWTOR_FPS_LIMIT=0|SWTOR_FPS_LIMIT=30|SWTOR_FPS_LIMIT=40|SWTOR_FPS_LIMIT=45|SWTOR_FPS_LIMIT=60) fps=${line#*=} ;;
    SWTOR_MOUSE_LOOK_SPEED=0.5|SWTOR_MOUSE_LOOK_SPEED=1|SWTOR_MOUSE_LOOK_SPEED=1.5|SWTOR_MOUSE_LOOK_SPEED=2) mouse_speed=${line#*=} ;;
    SWTOR_DEBUG_LOGGING=[01]) debug_logging=${line#*=} ;;
    MTL_HUD_ENABLED=[01]|SWTOR_METALFX=[01]|SWTOR_RETINA=[01]|SWTOR_NATIVE_FULLSCREEN=[01]|\
    SWTOR_FPS_LIMIT_BATTERY=[01]|SWTOR_GAME_MODE=[01]|SWTOR_PHYSICAL_KEYBOARD=[01]) export "${line?}" ;;
    *) exit 1 ;;
  esac
done <"$som/env-arm64"

mkdir -p "$logs"
status=0
"$hold" --start-session "$logs/wineserver.log" </dev/null >/dev/null 2>>"$logs/hold.log" || status=$?
case $status in 0|3) ;; *) exit 1 ;; esac

# Only the executable selects the renderer. Later arguments can contain account data.
program=${1:-} index=0
case "${program##*[/\\]}" in
  start|start.exe)
    case "${2:-}" in
      /exec|/unix) index=2; program=${3:-} ;;
      *) index=1; program=${2:-} ;;
    esac ;;
esac
if [ "${program##*[/\\]}" = swtor.exe ] && [ "$renderer" = dx12 ]; then
  candidate=${program%swtor.exe}swtor_RC2.exe
  path=$candidate
  case "$path" in
    [A-Za-z]:*) path="$WINEPREFIX/dosdevices/$(printf '%s' "${path%%:*}" | tr 'A-Z' 'a-z'):${path#?:}" ;;
  esac
  if [ -f "${path//\\//}" ]; then
    program=$candidate
    args=("$@")
    args[index]=$program
    set -- "${args[@]}"
  fi
fi
game=${program##*[/\\]}
case "$game" in
  swtor.exe)
    if [ "$fps" != 0 ] && [ "${SWTOR_FPS_LIMIT_BATTERY:-0}" = 1 ]; then
      case "$(pmset -g ps 2>/dev/null)" in *"Battery Power"*) ;; *) fps=0 ;; esac
    fi
    export WINEDLLOVERRIDES="d3d9=n,b" D9MT_FPS_CAP="$fps"
    if [ "$debug_logging" = 1 ]; then export DXVK_LOG_LEVEL=info D9MT_PROFILE=1; fi
    export D9MT_AIR_CACHE="$cache/d9mt/air-cache.sqlite3" D9MT_PSO_ARCHIVE_DIR="$cache/d9mt/pso" ;;
  swtor_RC2.exe)
    export WINE_COMPATDB="exe=swtor_RC2.exe;dxgi=dxmt"
    export WINEDLLOVERRIDES="d3d9=b;d3d12,d3d12core,dxgi,winemetal=b" DXMT_CACHE_DIR="$cache/mullion" ;;
  *) export WINEDLLOVERRIDES=d3d9=b; exec "$runtime/bin/wine" "$@" ;;
esac
export WINE_MACDRV_MOUSE_SCALE="$mouse_speed"
export WINE_MAC_APP_NAME="Star Wars - The Old Republic"
export WINE_MAC_APP_BUNDLE="$som/gamemode/$WINE_MAC_APP_NAME.app" WINE_MAC_APP_BUNDLE_ID=cz.jandrly.swtoronmac.swtor
if [ -f "$WINE_MAC_APP_BUNDLE/Contents/Resources/app.icns" ]; then
  export WINE_MAC_APP_ICON="$WINE_MAC_APP_BUNDLE/Contents/Resources/app.icns"
fi
exec "$hold" --run-game "$logs/hold.log" "$game" "$runtime/bin/wine" "$@"
