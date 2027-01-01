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
unset D9MT_STATE_CACHE_SEED FEX_BLOCKMAP_DIR WINE_HEAT_PROF WINE_HEAT_PROF_RAW
unset WINE_HEAT_EXE WINE_HEAT_PROF_GAME
for key in "${!SWTOR_OVERLAY@}" "${!D9MT_OVERLAY@}"; do unset "$key"; done
if [ -n "${SWTOR_WRAPPED:-}" ] || [ ! -x "$runtime/bin/wine" ] || [ ! -x "$hold" ] ||
   [ ! -f "$som/env-arm64" ] || [ ! -d "$som/prefix-arm64/drive_c" ] ||
   [ "$(cat "$som/generation" 2>/dev/null)" != arm64 ]; then
  exec "${0%/*}/../bin-real/${0##*/}" "$@"
fi
# The preloader gets the path of Broadsword's loader before the command.
shift
unset WINELOADER WINELOADERNOEXEC WINEPRELOADRESERVE WINEPRELOADERDUMMYVAR WINESERVERSOCKET WINEDLLPATH
unset WINEDLLOVERRIDES WINE_COMPATDB WINE_COMPATDB_FILE WINE_MAC_APP_NAME WINE_MAC_APP_BUNDLE WINE_MAC_APP_BUNDLE_ID WINE_MAC_APP_ICON
unset WINE_MAC_STEAM_OVERLAY SWTOR_ATTEMPT_ID WINE_MACDRV_MOUSE_SCALE WINE_PROF_SERVICE WINE_COMPATDB_APP_PID
unset MTL_HUD_ENABLED SWTOR_GAME_MODE SWTOR_NATIVE_FULLSCREEN SWTOR_APP_VERSION SWTOR_METALFX SWTOR_FPS_LIMIT_BATTERY
for key in "${!WINE_HEAT_@}" "${!FEX_@}" "${!D9MT_@}" "${!MULLION_@}" "${!DXMT_@}" "${!DXVK_@}"; do
  unset "$key"
done
export SWTOR_WRAPPED=1 WINEPREFIX="$som/prefix-arm64" SWTOR_ENGINE="$runtime"
export FEX_HARDWARE_TSO=1 FEX_APP_DATA_LOCATION="$cache/fex" WINEDEBUG=-all
export SWTOR_VSYNC=1
overlay="" renderer=dx9 game_mode=1 hud=0 fps=0 mouse_speed=1 debug_logging=0
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in
    FEX_HARDWARE_TSO=1) ;;
    SWTOR_RENDERER=dx9|SWTOR_RENDERER=dx12) renderer=${line#*=} ;;
    SWTOR_FPS_LIMIT=0|SWTOR_FPS_LIMIT=30|SWTOR_FPS_LIMIT=40|SWTOR_FPS_LIMIT=60|SWTOR_FPS_LIMIT=120) fps=${line#*=} ;;
    SWTOR_FPS_LIMIT=45) fps=40 ;;
    SWTOR_OVERLAY=*)
      format='^([a-z]+,){0,6}[a-z]+:[a-z-]+:-?[0-9]{1,4},-?[0-9]{1,4}$'
      [ -z "$overlay" ] || exit 1
      overlay=${line#*=}
      [[ $overlay =~ $format ]] || exit 1 ;;
    SWTOR_VSYNC=[01]) SWTOR_VSYNC=${line#*=} ;;
    SWTOR_MOUSE_LOOK_SPEED=0.5|SWTOR_MOUSE_LOOK_SPEED=1|SWTOR_MOUSE_LOOK_SPEED=1.5|SWTOR_MOUSE_LOOK_SPEED=2) mouse_speed=${line#*=} ;;
    SWTOR_DEBUG_LOGGING=[01]) debug_logging=${line#*=} ;;
    SWTOR_APP_VERSION=*[!0-9A-Za-z.+-]*) exit 1 ;;
    SWTOR_APP_VERSION=?*) export "${line?}" ;;
    MTL_HUD_ENABLED=[01]) hud=${line#*=} ;;
    SWTOR_GAME_MODE=[01]) game_mode=${line#*=} ;;
    SWTOR_METALFX=off|SWTOR_METALFX=quality|SWTOR_METALFX=balanced|SWTOR_METALFX=performance|\
    SWTOR_METALFX=[01]|SWTOR_NATIVE_FULLSCREEN=[01]|SWTOR_FPS_LIMIT_BATTERY=[01]) export "${line?}" ;;
    *) exit 1 ;;
  esac
done <"$som/env-arm64"

# I keep monitor geometry consistent and prevent rundll32 from installing Mono.
export WINE_COMPATDB='exe=*;emulate_modeset=false
exe=rundll32.exe;dll_overrides=mscoree='
holdlog=/dev/null serverlog=/dev/null
if [ ! -L "$logs" ] && mkdir -p "$logs" 2>/dev/null && [ -w "$logs" ]; then
  if [ ! -L "$logs/hold.log" ] && { : >>"$logs/hold.log"; } 2>/dev/null; then holdlog=$logs/hold.log; fi
  if [ ! -L "$logs/wineserver.log" ]; then serverlog=$logs/wineserver.log; fi
fi
status=0
"$hold" --start-session "$serverlog" </dev/null >/dev/null 2>>"$holdlog" || status=$?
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
game=${program##*[/\\]}
if [ "$game" != swtor.exe ] && [ "$game" != swtor_RC2.exe ]; then
  export WINEDLLOVERRIDES=d3d9=b
  exec "$runtime/bin/wine" "$@"
fi
export FEX_HARDWARETSOSYSCALLS=keep
export FEX_FOLDCFGDISPATCH=1
export FEX_TRUSTREADONLYDATA=1 FEX_SCALARUPPER=1 FEX_NATIVELEAFCALLS=1
export WINE_HEAT_WAKE=eventcount
export FEX_X87REDUCEDPRECISION=1 FEX_INITIALCODEBUFFERMB=128 FEX_DYNAMICL1CACHE=0
export FEX_HOSTFEATURES=enableapflg WINE_HEAT_APFLG=1
export FEX_RETURNLOOKUPOUTOFLINE=1 FEX_GUESTADDRESSLITERALS=1 FEX_EXITFPCRCHECK=afp
export FEX_FOLDBRANCHPASTMARKERS=1 FEX_SKIPRETURNSITESUSPENDCHECK=1 FEX_ABIFLAGS=both
export FEX_LOOKUPCACHEUNMARKFIRST=1 FEX_EXITDOORBELLFROMFRAME=1
export FEX_INLINECALLS_SMALL=16 FEX_INLINECALLS_FALLTHROUGH=1 FEX_INLINERETELIDE=1
export FEX_MEMCPYTAIL=1 FEX_BITTESTFOLD=1 FEX_COPYPROP=1 FEX_TIGHT_CAS=1
export FEX_INDIRECTCALLCACHE=1 FEX_SUSPENDWITHOUTPOLL=1

heat_logs_safe() (
  shopt -s nocaseglob
  local file
  [ ! -L "$logs" ] && [ -d "$logs" ] && [ -r "$logs" ] && [ -w "$logs" ] && [ -x "$logs" ] || return 1
  # Wine opens these files directly, even when start.exe gives the game a different PID.
  for file in "$logs"/heat-*.log.tmp "$logs"/heat-requests-*.log; do
    [ ! -L "$file" ] && { [ ! -e "$file" ] || [ -f "$file" ]; } || return 1
  done
)
if [ "$debug_logging" = 1 ] && heat_logs_safe; then
  export WINE_HEAT_COUNT=1 WINE_HEAT_LOG="$logs"
fi
if [ "${SWTOR_NATIVE_FULLSCREEN:-0}" = 1 ]; then export WINEDEBUG=-all,warn+nativefs; fi
path=${program//\\//}
case "$path" in
  [A-Za-z]:*) path="$WINEPREFIX/dosdevices/$(printf '%s' "${path%%:*}" | tr 'A-Z' 'a-z'):${path#?:}" ;;
esac
if [ "$game" = swtor.exe ] && [ "$renderer" = dx12 ] && [ -f "${path%swtor.exe}swtor_RC2.exe" ]; then
  game=swtor_RC2.exe
  args=("$@")
  args[index]=${program%swtor.exe}$game
  set -- "${args[@]}"
fi

if [ "$fps" != 0 ] && [ "${SWTOR_FPS_LIMIT_BATTERY:-0}" = 1 ]; then
  case "$(pmset -g ps 2>/dev/null)" in *"Battery Power"*) ;; *) fps=0 ;; esac
fi
if [ "$game" = swtor_RC2.exe ] && [ "$renderer" = dx12 ] && [ "$fps" = 0 ] && [ "$SWTOR_VSYNC" = 1 ]; then
  fps=$(osascript -l JavaScript -e 'ObjC.import("AppKit")' \
    -e '$.NSScreen.screens.firstObject.maximumFramesPerSecond' 2>/dev/null) || fps=60
  if ! [[ $fps =~ ^[1-9][0-9]{1,2}$ ]] || [ "$fps" -lt 60 ]; then fps=60
  elif [ "$fps" -gt 240 ]; then fps=240
  fi
fi
# I keep DXGI enabled on DirectX 9 for the video memory query that sets the texture budget.
# I override Mach9's native-first D3DX rule for both clients.
# The DirectX 9 client never reads raw input, so I leave Wine's GameController mouse off for it.
WINE_COMPATDB+='
exe=swtor.exe;gcmouse=false;dll_overrides=d3dx9_43=b;dll_overrides=d3d9=n,b;env=WINE_HEAT_EXE=swtor.exe;env=MULLION_USE_DEFAULT_METAL_CACHE=1
exe=swtor_RC2.exe;dxgi=dxmt;dll_overrides=d3dx9_43=b;dll_overrides=d3d9=b;dll_overrides=d3d12,d3d12core,dxgi,winemetal=b;env=WINE_HEAT_EXE=swtor_RC2.exe'
case "$game" in
  swtor.exe)
    export WINEDLLOVERRIDES="d3d9=n,b" D9MT_FPS_CAP="$fps"
    export DXVK_CONFIG="d3d9.presentInterval=$SWTOR_VSYNC;d3d9.allowOutOfRangeVsDefs=True"
    if [ -n "$overlay" ]; then
      IFS=: read -r D9MT_OVERLAY D9MT_OVERLAY_POS D9MT_OVERLAY_OFFSET <<<"$overlay"
      export SWTOR_OVERLAY="$overlay" D9MT_OVERLAY D9MT_OVERLAY_POS D9MT_OVERLAY_OFFSET
    fi
    case "${SWTOR_METALFX:-off}" in
      quality) export D9MT_SCENE_SCALE=0.75 ;;
      balanced|1) export D9MT_SCENE_SCALE=0.67 ;;
      performance) export D9MT_SCENE_SCALE=0.50 ;;
    esac
    if [ "$debug_logging" = 1 ]; then
      WINEDEBUG+=,warn+rawmouse
      export DXVK_LOG_LEVEL=info D9MT_PROFILE=1
      if [ -f "$som/diag-blockmap" ] && "$engine/blockmap.sh" prepare 2>/dev/null; then
        export FEX_BLOCKMAP_DIR="$logs/blockmap" WINE_HEAT_LOG="$logs/blockmap"
        export WINE_HEAT_COUNT=1 WINE_HEAT_PROF=1 WINE_HEAT_PROF_RAW=1
        export WINE_HEAT_EXE=swtor.exe WINE_HEAT_PROF_GAME=GameThread
      fi
    fi
    export D9MT_AIR_CACHE="$cache/d9mt/air-cache.sqlite3" D9MT_PSO_ARCHIVE_DIR="$cache/d9mt/pso"
    export D9MT_STATE_CACHE="$cache/d9mt/state" D9MT_STATE_CACHE_MAX=2048
    seed=$engine/d9mt/swtor-seed-common.d9mtstate
    if [ ! -L "$engine/d9mt" ] && [ ! -L "$seed" ] && [ -f "$seed" ]; then
      export D9MT_STATE_CACHE_SEED="$seed"
    fi ;;
  swtor_RC2.exe)
    export WINEDLLOVERRIDES="d3d9=b;d3d12,d3d12core,dxgi,winemetal=b"
    # I isolate these shards because Mullion removes older versions from its cache.
    shaders=$cache/mullion/swtor_RC2.exe
    seed=$engine/mullion/swtor-dx12-seed.bin
    case "$seed" in
      [!/]*|*[[:cntrl:]]*|*'"'*|*\\*|*/../*|*/./*) exit 1 ;;
    esac
    for p in "$HOME/Library" "$HOME/Library/Application Support" "$som" "$engine" "$engine/mullion" "$seed" \
        "$HOME/Library/Caches" "${cache%/*}" "$cache" "$cache/mullion" "$shaders"; do
      [ ! -L "$p" ] || exit 1
    done
    mkdir -p "$shaders"
    export MULLION_SHADER_CACHE_PATH="$shaders" MULLION_USE_DEFAULT_METAL_CACHE=1
    if [ "$debug_logging" = 1 ]; then export MULLION_LOG_LEVEL=debug; fi
    config=$cache/mullion/session.conf
    [ ! -L "$config" ] && [ ! -d "$config" ] || exit 1
    options=()
    if [ "$fps" != 0 ]; then options+=("d3d12.preferredMaxFrameRate = $fps"); fi
    if [ -e "$seed" ]; then
      [ -f "$seed" ] && [ -s "$seed" ] || exit 1
      # Mullion stops at the first unquoted space in Application Support.
      options+=("d3d12.pipelineList = \"Z:$seed\"")
    fi
    if [ "${#options[@]}" = 0 ]; then
      rm -f "$config"
    else
      tmp=$(mktemp "$config.XXXXXX")
      trap 'rm -f "$tmp"' EXIT
      printf '%s\n' "${options[@]}" >"$tmp"
      mv -f "$tmp" "$config"
      trap - EXIT
      export MULLION_CONFIG_FILE="Z:$config"
    fi ;;
esac
export WINE_MACDRV_MOUSE_SCALE="$mouse_speed" MTL_HUD_ENABLED="$hud"
export WINE_MAC_APP_NAME="Star Wars - The Old Republic"
bundle="$som/gamemode/$WINE_MAC_APP_NAME.app"
if [ "$game_mode" = 1 ]; then
  export WINE_MAC_APP_BUNDLE="$bundle" WINE_MAC_APP_BUNDLE_ID=cz.jandrly.swtoronmac.swtor
fi
if [ -f "$bundle/Contents/Resources/app.icns" ]; then
  export WINE_MAC_APP_ICON="$bundle/Contents/Resources/app.icns"
fi
dir=${path%/*}
if [ "$dir" = "$path" ]; then dir=.; fi
# I also pass the ID as an argument because hold-launcher clears it from the environment.
attempt=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
export SWTOR_ATTEMPT_ID="$attempt"
exec "$hold" --run-game "$holdlog" "$game" "$engine/launch-game.sh" "$game" "$dir" "$fps" "$attempt" "$@"
