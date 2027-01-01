# shellcheck shell=bash
FX_GAME_JIT=(
  FEX_HARDWARETSOSYSCALLS=keep FEX_FOLDCFGDISPATCH=1
  FEX_TRUSTREADONLYDATA=1 FEX_SCALARUPPER=1 FEX_NATIVELEAFCALLS=1
  FEX_X87REDUCEDPRECISION=1 FEX_INITIALCODEBUFFERMB=128 FEX_DYNAMICL1CACHE=0
  FEX_HOSTFEATURES=enableapflg WINE_HEAT_APFLG=1
  FEX_RETURNLOOKUPOUTOFLINE=1 FEX_GUESTADDRESSLITERALS=1 FEX_EXITFPCRCHECK=afp
  FEX_FOLDBRANCHPASTMARKERS=1 FEX_SKIPRETURNSITESUSPENDCHECK=1 FEX_ABIFLAGS=both
  FEX_LOOKUPCACHEUNMARKFIRST=1 FEX_EXITDOORBELLFROMFRAME=1
  FEX_INLINECALLS_SMALL=16 FEX_INLINECALLS_FALLTHROUGH=1 FEX_INLINERETELIDE=1
  FEX_MEMCPYTAIL=1 FEX_BITTESTFOLD=1 FEX_COPYPROP=1 FEX_TIGHT_CAS=1
  FEX_INDIRECTCALLCACHE=1 FEX_SUSPENDWITHOUTPOLL=1
)

fx_game_rules() {
  printf '%s\n' 'exe=*;emulate_modeset=false' 'exe=rundll32.exe;dll_overrides=mscoree=' \
    'exe=swtor.exe;gcmouse=false;dll_overrides=d3dx9_43=b;dll_overrides=d3d9=n,b;env=WINE_HEAT_EXE=swtor.exe;env=MULLION_USE_DEFAULT_METAL_CACHE=1' \
    'exe=swtor_RC2.exe;dxgi=dxmt;dll_overrides=d3dx9_43=b;dll_overrides=d3d9=b;dll_overrides=d3d12,d3d12core,dxgi,winemetal=b;env=WINE_HEAT_EXE=swtor_RC2.exe'
}

fx_hold() {
  cat >"$1" <<'STUB'
#!/bin/bash
case "$1" in
  --lock-backend)
    exec 3<&0 </dev/null
    exec python3 -I -c '
import fcntl
try:
    fcntl.flock(3, fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError:
    raise SystemExit(1)' ;;
  --start-session)
    unset FEX_HARDWARE_TSO FEX_APP_DATA_LOCATION
    [ "$WINE_COMPATDB" = 'exe=*;emulate_modeset=false
exe=rundll32.exe;dll_overrides=mscoree=' ] &&
    [ -z "${!D9MT_*}${SWTOR_OVERLAY+x}${DXVK_CONFIG+x}" ] &&
    [ -z "${WINE_COMPATDB_FILE+x}${!FEX_*}${!WINE_HEAT_*}" ] &&
    [ -z "${WINE_MAC_APP_NAME:-}${MTL_HUD_ENABLED+x}${SWTOR_GAME_MODE+x}${WINEDLLOVERRIDES:-}${WINE_MAC_STEAM_OVERLAY+x}" ] && [ "$WINEDEBUG" = -all ] ;;
  --run-game)
    shift 3
    [ "$SWTOR_ATTEMPT_ID" = "$5" ] || exit 1
    unset SWTOR_ATTEMPT_ID
    case "${SWTOR_ON_MAC_TEST_FAULT:-}" in
      WINE_MAC_STEAM_OVERLAY) export WINE_MAC_STEAM_OVERLAY=1 ;;
      missing-*) unset "${SWTOR_ON_MAC_TEST_FAULT#missing-}" ;;
      blockmap)
        export FEX_BLOCKMAP_DIR="$HOME/Library/Logs/SWTOR on Mac/blockmap"
        export WINE_HEAT_EXE=swtor.exe WINE_HEAT_PROF_GAME=GameThread
        export WINE_HEAT_LOG="$FEX_BLOCKMAP_DIR" WINE_HEAT_COUNT=1 WINE_HEAT_PROF=1 WINE_HEAT_PROF_RAW=1 ;;
      FEX_DISKCACHE) export FEX_DISKCACHE=1 ;;
      FEX_*|WINE_HEAT_APFLG|WINE_HEAT_LOG|WINE_HEAT_EXE|WINE_HEAT_PROF_GAME) export "$SWTOR_ON_MAC_TEST_FAULT=wrong" ;;
      WINE_HEAT_WAKE) unset WINE_HEAT_WAKE ;;
      WINE_COMPATDB_FILE) export WINE_COMPATDB_FILE=old ;;
      modeset) export WINE_COMPATDB="${WINE_COMPATDB/false/true}" ;;
      duplicate) export WINE_COMPATDB='exe=*;emulate_modeset=false
exe=rundll32.exe;dll_overrides=mscoree=
'"$WINE_COMPATDB" ;;
      mono) export WINE_COMPATDB="${WINE_COMPATDB/mscoree=/mscoree=b}" ;;
      mullion) export WINE_COMPATDB="${WINE_COMPATDB/dxgi=dxmt/dxgi=dxmt-mullion}" ;;
      gcmouse) export WINE_COMPATDB="${WINE_COMPATDB/;gcmouse=false/}" ;;
      heat) export WINE_COMPATDB="${WINE_COMPATDB%;env=*}" ;;
      d9mt) export D9MT_PROFILE=1 ;;
      overlay) export D9MT_OVERLAY=fps ;;
      DXVK_CONFIG) export DXVK_CONFIG="d3d9.presentInterval=$SWTOR_VSYNC" ;;
      D9MT_OVERLAY) unset D9MT_OVERLAY_OFFSET ;;
      D9MT_STATE_CACHE) export D9MT_STATE_CACHE=/other ;;
      D9MT_STATE_CACHE_SEED) export D9MT_STATE_CACHE_SEED=/other ;;
      no-seed) unset D9MT_STATE_CACHE_SEED ;;
      traverse-list)
        config=${MULLION_CONFIG_FILE#Z:}
        sed 's|/mullion/|/mullion/../mullion/|' "$config" >"$config.bad"
        mv "$config.bad" "$config" ;;
      linked-list)
        seed="$HOME/Library/Application Support/SWTOR on Mac/engine-arm64/mullion/swtor-dx12-seed.bin"
        mv "$seed" "$seed.original"
        ln -s "$seed.original" "$seed" ;;
      extra-cap) printf '\n' >>"${MULLION_CONFIG_FILE#Z:}" ;;
      MULLION_SHADER_CACHE_PATH|MULLION_USE_DEFAULT_METAL_CACHE) unset "$SWTOR_ON_MAC_TEST_FAULT" ;;
    esac
    export HELD=1
    exec "$@" ;;
  *) exit 1 ;;
esac
STUB
  chmod +x "$1"
}

fx_wrapper_arm64() {
  local d=$2 exe speed debug wrapper=$1/backend/wrapper-arm64.sh
  local som="$d/Library/Application Support/SWTOR on Mac" logs="$d/Library/Logs/SWTOR on Mac"
  local engine="$som/engine-arm64" cache="$d/Library/Caches/SWTOR on Mac/arm64"
  local bin="$engine/wine.app/Contents/SharedSupport/wine/bin"
  mkdir -p "$d/bin" "$d/bin-real"
  cp "$wrapper" "$d/bin/wine-preloader"
  printf '%s\n' '#!/bin/bash' '[ -z "${WINE_HEAT_EXE+x}${WINE_HEAT_PROF_GAME+x}" ]' >"$d/bin-real/wine-preloader"
  chmod +x "$d/bin-real/wine-preloader"
  check "fallback clears inherited sampler targets" env HOME="$d" WINE_HEAT_EXE=old WINE_HEAT_PROF_GAME=old \
    "$BASH" "$d/bin/wine-preloader" wine64 swtor.exe
  mkdir -p "$bin" "$som/prefix-arm64/drive_c" "$som/gamemode/Star Wars - The Old Republic.app"
  fx_hold "$engine/hold-launcher"
  cp "$1/backend/blockmap.sh" "$engine/"
  {
    check "hold-launcher locks the backend directory" "$engine/hold-launcher" --lock-backend <&9
    local rc=0
    "$engine/hold-launcher" --lock-backend <"$som" 2>"$d/lock.err" || rc=$?
    check "a second open cannot take the lock while fd 9 is open" test "$rc" = 1
    check "lock contention is silent" test ! -s "$d/lock.err"
  } 9<"$som"
  printf '%s\n' '#!/bin/bash' 'shift 4; exec "$SWTOR_ENGINE/bin/wine" "$@"' >"$engine/launch-game.sh"
  chmod +x "$engine/launch-game.sh"
  cat >"$bin/wine" <<'STUB'
#!/bin/bash
exec >"$HOME/out"
echo "${WINE_MAC_APP_BUNDLE:-}:${WINE_MAC_APP_BUNDLE_ID:-}:${WINE_MAC_APP_ICON:-}:${MTL_HUD_ENABLED:-}" >"$HOME/identity"
echo "${WINE_MAC_STEAM_OVERLAY+x}:$WINEDEBUG" >"$HOME/debug"
[ -z "${DXMT_CACHE_DIR+x}${WINE_COMPATDB_FILE+x}" ] || exit 1
printf '%s\n' "$WINE_COMPATDB" >"$HOME/rules"
[ -z "${WINE_HEAT_EXE+x}${WINE_HEAT_PROF_GAME+x}${WINE_HEAT_PROF+x}${WINE_HEAT_PROF_RAW+x}${FEX_BLOCKMAP_DIR+x}" ] || exit 1
echo "${WINE_HEAT_WAKE-unset}:${WINE_HEAT_COUNT-unset}:${WINE_HEAT_LOG-unset}" >"$HOME/heat"
for key in "${!FEX_@}" "${!WINE_HEAT_APFLG@}"; do
  case "$key" in FEX_HARDWARE_TSO|FEX_APP_DATA_LOCATION) continue ;; esac
  printf '%s=%s\n' "$key" "${!key}"
done | LC_ALL=C sort >"$HOME/jit"
case "$1:$2" in start.exe:/exec|start:/unix) echo started; shift 2 ;; esac
[ "$2" = "--session=SecretCanary" ] || exit 1
echo "${WINE_MACDRV_MOUSE_SCALE:-}:${DXVK_LOG_LEVEL:-}:${D9MT_PROFILE:-}" >"$HOME/driver"
printf '%s\n' "$1" "$FEX_HARDWARE_TSO" "$FEX_APP_DATA_LOCATION" "${HELD:-no}" \
  "${WINE_MAC_APP_NAME:-}" "${WINE_MAC_APP_BUNDLE:-}" "${WINE_MAC_APP_BUNDLE_ID:-}" \
  "${WINEDLLOVERRIDES:-}" "${D9MT_AIR_CACHE:-}" "${MULLION_SHADER_CACHE_PATH:-}"
STUB
  chmod +x "$bin/wine"
  echo arm64 >"$som/generation"
  printf '%s\n' SWTOR_RENDERER=dx9 SWTOR_NATIVE_FULLSCREEN=1 SWTOR_DEBUG_LOGGING=0 >"$som/env-arm64"
  fx_game_rules >"$d/game-rules"
  echo 'exe=*;emulate_modeset=false
exe=rundll32.exe;dll_overrides=mscoree=' >"$d/session-rule"
  local pair
  local -a inherited=(FEX_DISKCACHE=1 FEX_BLOCKMAP_DIR=old WINE_HEAT_PROF_RAW=1 WINE_HEAT_PROF_GAME=old)
  for pair in "${FX_GAME_JIT[@]}"; do inherited+=("${pair%%=*}=old"); done
  printf '%s\n' "${FX_GAME_JIT[@]}" | LC_ALL=C sort >"$d/expected-jit"
  touch "$som/diag-blockmap"
  for exe in reg.exe launcher.exe rundll32.exe d9mt-prewarm.exe swtor.exe swtor_RC2.exe; do
    WINE_COMPATDB=old WINE_COMPATDB_FILE=old \
      WINE_HEAT_WAKE=skip WINE_HEAT_COUNT=detail WINE_HEAT_LOG=old WINE_HEAT_EXE=old WINE_HEAT_PROF=1 \
      HOME=$d WINE_MAC_STEAM_OVERLAY=1 WINEDLLOVERRIDES=old WINE_MAC_APP_NAME=old DXVK_LOG_LEVEL=old D9MT_PROFILE=1 \
      env "${inherited[@]}" "$BASH" "$wrapper" wine64 "C:\\$exe" --session=SecretCanary swtor.exe >"$d/stdout"
    debug=-all,warn+nativefs
    if [ "$exe" != swtor.exe ] && [ "$exe" != swtor_RC2.exe ]; then
      debug=-all
      check "helper inherits only the session rules" cmp "$d/session-rule" "$d/rules"
      check "helper clears inherited heat settings" grep -Fxq unset:unset:unset "$d/heat"
      check "$exe clears inherited game JIT settings" cmp /dev/null "$d/jit"
    else
      check "$exe gets the session and both game rules" cmp "$d/game-rules" "$d/rules"
      check "$exe requests eventcount without counters" grep -Fxq eventcount:unset:unset "$d/heat"
      check "$exe gets only the expected game JIT settings" cmp "$d/expected-jit" "$d/jit"
    fi
    check "$exe clears the Steam overlay" grep -q '^:' "$d/debug"
    check "$exe fullscreen diagnostics" grep -q ":$debug$" "$d/debug"
    check "private trace" test ! -s "$d/stdout"
    check "$exe clears inherited debug controls" grep -q '::$' "$d/driver"
    {
      printf '%s\n' "C:\\$exe" 1 "$cache/fex"
      if [ "$exe" != swtor.exe ] && [ "$exe" != swtor_RC2.exe ]; then
        printf '%s\n' no "" "" "" d3d9=b "" ""
      else
        printf '%s\n' 1 "Star Wars - The Old Republic" "$som/gamemode/Star Wars - The Old Republic.app" cz.jandrly.swtoronmac.swtor
        if [ "$exe" = swtor.exe ]; then printf '%s\n' d3d9=n,b "$cache/d9mt/air-cache.sqlite3" ""
        else printf '%s\n' 'd3d9=b;d3d12,d3d12core,dxgi,winemetal=b' "" "$cache/mullion/swtor_RC2.exe"; fi
      fi
    } >"$d/expected"
    check "$exe overrides, identity and caches" cmp "$d/expected" "$d/out"
  done
  check "Debug Logging off skips blockmap setup" test ! -e "$logs/blockmap"
  rm "$som/diag-blockmap"
  local bundle="$som/gamemode/Star Wars - The Old Republic.app" mode
  mkdir -p "$bundle/Contents/Resources"
  touch "$bundle/Contents/Resources/app.icns"
  for mode in 0 1; do
    printf '%s\n' "SWTOR_GAME_MODE=$mode" MTL_HUD_ENABLED=1 >"$som/env-arm64"
    HOME=$d "$BASH" "$wrapper" wine64 swtor.exe --session=SecretCanary
    check "DX9 without diagnostics" grep -Fxq ':-all' "$d/debug"
    if [ "$mode" = 0 ]; then
      check "Game Mode off keeps the Cmd+Tab icon" grep -Fxq "::$bundle/Contents/Resources/app.icns:1" "$d/identity"
    else
      check "Game Mode on registers the game and keeps the icon" grep -Fxq "$bundle:cz.jandrly.swtoronmac.swtor:$bundle/Contents/Resources/app.icns:1" "$d/identity"
    fi
  done
  HOME=$d MTL_HUD_ENABLED=1 "$BASH" "$wrapper" wine64 reg.exe --session=SecretCanary
  check "helpers get no HUD" grep -Fxq ":::" "$d/identity"
  for speed in 0.5 1 1.5 2; do
    printf '%s\n' "SWTOR_MOUSE_LOOK_SPEED=$speed" SWTOR_DEBUG_LOGGING=1 >"$som/env-arm64"
    for exe in swtor.exe swtor_RC2.exe reg.exe; do
      HOME=$d WINE_MACDRV_MOUSE_SCALE=old "$BASH" "$wrapper" wine64 "$exe" --session=SecretCanary >/dev/null
      if [ "$exe" = reg.exe ]; then
        check "helper ignores Debug Logging for heat" grep -Fxq unset:unset:unset "$d/heat"
      else
        check "$exe counts wakes in the logs folder" grep -Fxq "eventcount:1:$logs" "$d/heat"
      fi
      case "$exe" in
        swtor.exe) check "DX9 scale $speed and profiling" grep -Fxq "$speed:info:1" "$d/driver" ;;
        swtor_RC2.exe) check "DX12 scale $speed without profiling" grep -Fxq "$speed::" "$d/driver" ;;
        reg.exe) check "helper ignores scale $speed and debug" grep -Fxq "::" "$d/driver" ;;
      esac
      debug=-all
      if [ "$exe" = swtor.exe ]; then debug=-all,warn+rawmouse; fi
      check "$exe Debug Logging channels" grep -Fxq ":$debug" "$d/debug"
    done
  done
  echo SWTOR_NATIVE_FULLSCREEN=1 >>"$som/env-arm64"
  HOME=$d "$BASH" "$wrapper" wine64 swtor.exe --session=SecretCanary
  check "DX9 keeps fullscreen diagnostics" grep -Fxq ':-all,warn+nativefs,warn+rawmouse' "$d/debug"
  local file
  for file in heat-123.log.tmp heat-requests-123.log HeAt-123.LOG.Tmp HEAT-Requests-123.Log; do
    ln -s "$d/missing" "$logs/$file"
    HOME=$d "$BASH" "$wrapper" wine64 swtor.exe --session=SecretCanary
    check "linked $file disables counters" grep -Fxq eventcount:unset:unset "$d/heat"
    rm "$logs/$file"
  done
  local marker=$som/diag-blockmap map=$logs/blockmap
  ln -s "$som/env-arm64" "$marker"
  HOME=$d "$BASH" "$wrapper" wine64 swtor.exe --session=SecretCanary
  check "linked opt-in ignored" test ! -e "$map"
  rm "$marker"
  touch "$marker"
  for exe in reg.exe swtor_RC2.exe; do
    HOME=$d "$BASH" "$wrapper" wine64 "$exe" --session=SecretCanary
    check "$exe skips blockmap setup" test ! -e "$map"
  done
  mkdir -m 700 "$d/other"
  ln -s "$d/other" "$map"
  HOME=$d "$BASH" "$wrapper" wine64 swtor.exe --session=SecretCanary
  check "linked blockmap keeps ordinary counters" grep -Fxq "eventcount:1:$logs" "$d/heat"
  rm "$map"
  touch "$map"
  HOME=$d "$BASH" "$wrapper" wine64 swtor.exe --session=SecretCanary
  check "failed blockmap setup preserves play" test -f "$map"
  rm "$map"
  mkdir -m 755 "$map"
  HOME=$d "$BASH" "$wrapper" wine64 swtor.exe --session=SecretCanary
  check "public folder left alone" test "$(stat -f %Lp "$map")" = 755
  chmod 700 "$map"
  for file in heat-123.log.tmp heat-requests-123.log heat-raw-123.bin fex-blockmap-123.bin; do
    ln -s "$d/missing" "$map/$file"
    HOME=$d "$BASH" "$wrapper" wine64 swtor.exe --session=SecretCanary
    check "linked $file keeps ordinary counters" grep -Fxq "eventcount:1:$logs" "$d/heat"
    rm "$map/$file"
  done
  mv "$logs" "$d/logs"
  ln -s "$d/logs" "$logs"
  HOME=$d "$BASH" "$wrapper" wine64 swtor.exe --session=SecretCanary
  check "linked logs folder disables counters" grep -Fxq eventcount:unset:unset "$d/heat"
  rm "$logs"
  mv "$d/logs" "$logs"
  printf '%s\n' SWTOR_RENDERER=dx12 SWTOR_NATIVE_FULLSCREEN=0 SWTOR_DEBUG_LOGGING=1 >"$som/env-arm64"
  local PATH="$d/bin:$PATH" rate
  printf '%s\n' '#!/bin/sh' 'if [ "$RATE" = fail ]; then echo 165; exit 1; fi' 'echo "$RATE"' >"$d/bin/osascript"
  chmod +x "$d/bin/osascript"
  touch "$d/swtor_RC2.exe"
  for rate in 30:60 144:144 360:240 invalid:60 fail:60; do
    HOME=$d RATE=${rate%:*} "$BASH" "$wrapper" wine64 "$d/swtor.exe" --session=SecretCanary
    echo "d3d12.preferredMaxFrameRate = ${rate#*:}" >"$d/cap"
    check "DX12 display rate ${rate%:*}" cmp "$d/cap" "$cache/mullion/session.conf"
  done
  HOME=$d SWTOR_NATIVE_FULLSCREEN=1 "$BASH" "$wrapper" wine64 "$d/swtor.exe" --session=SecretCanary
  check "nativefs stays off with fullscreen disabled" grep -Fxq ':-all' "$d/debug"
  check "the sibling client starts with dx12 selected" grep -Fxq "$d/swtor_RC2.exe" "$d/out"
  { echo started; cat "$d/out"; } >"$d/expected"
  local form
  for form in start.exe:/exec start:/unix; do
    HOME=$d "$BASH" "$wrapper" wine64 "${form%:*}" "${form#*:}" "$d/swtor.exe" --session=SecretCanary
    check "$form gets the same rules" cmp "$d/game-rules" "$d/rules"
    check "$form preserves game JIT settings" cmp "$d/expected-jit" "$d/jit"
    check "$form preserves the same DX12 launch" cmp "$d/expected" "$d/out"
  done
  local seed=$engine/mullion/swtor-dx12-seed.bin
  mkdir "$engine/mullion"
  ln -s "$d/cap" "$seed"
  if HOME=$d "$BASH" "$wrapper" wine64 swtor_RC2.exe --session=SecretCanary; then bad "linked seed accepted"
  else ok "linked seed refused"; fi
  rm "$seed"
  echo fixture >"$seed"
  mv "$engine/mullion" "$d/other/mullion"
  ln -s "$d/other/mullion" "$engine/mullion"
  if HOME=$d "$BASH" "$wrapper" wine64 swtor_RC2.exe --session=SecretCanary; then bad "linked seed folder accepted"
  else ok "linked seed folder refused"; fi
  rm "$engine/mullion"
  mv "$d/other/mullion" "$engine/"
  local home
  for home in "$d/other/.." "$d/quote\"" "$d/control"$'\n'; do
    if [ "$home" != "$d/other/.." ]; then ln -s "$d" "$home"; fi
    if HOME=$home "$BASH" "$wrapper" wine64 swtor_RC2.exe --session=SecretCanary; then bad "unsafe pipeline path accepted"
    else ok "unsafe pipeline path refused"; fi
  done
  rmdir "$cache/mullion/swtor_RC2.exe"
  ln -s "$d" "$cache/mullion/swtor_RC2.exe"
  if HOME=$d "$wrapper" wine64 swtor_RC2.exe --session=SecretCanary; then bad "linked shader cache accepted"
  else ok "linked shader cache refused"; fi
  echo "MTL_HUD_ENABLED=\$(touch '$d/executed')" >>"$som/env-arm64"
  rm "$cache/mullion/swtor_RC2.exe"
  if HOME=$d "$wrapper" wine64 swtor.exe --session=SecretCanary >"$logs/rejected" 2>&1 || [ -e "$d/executed" ]; then
    bad "env data executed or accepted"
  else ok "invalid env refused as data"; fi
  if grep -rqF SecretCanary "$logs"; then bad "account argument logged"; else ok "no account argument logged"; fi
}

fx_objc_classes() {
  local d=$1 checker=scripts/check-objc-collisions.py
  python3 -I - "$d" <<'PY'
from pathlib import Path
from struct import pack
import sys

for name in ("CacheReader", "MullionCacheReader"):
    strings = b"\0"
    symbols = b""
    for kind, symbol in [(0x0f, name), (0x01, "Imported"), (0xee, "Debug")]:
        symbols += pack("<IBBHQ", len(strings), kind, 1, 0, 0)
        strings += b"_OBJC_CLASS_$_" + symbol.encode() + b"\0"
    header = pack("<8I", 0xfeedfacf, 0x0100000c, 0, 6, 1, 24, 0, 0)
    command = pack("<6I", 2, 24, 56, 3, 56 + len(symbols), len(strings))
    (Path(sys.argv[1]) / name).write_bytes(header + command + symbols + strings)
header = pack("<8I", 0xfeedfacf, 0x0100000c, 0, 6, 1, 152, 0, 0)
segment = pack("<II16s4Q4I", 25, 152, b"__DATA", 0, 276, 0, 276, 3, 3, 1, 0)
section = pack("<16s16sQQ8I", b"__objc_classlist", b"__DATA", 184, 8, 184, 3, 0, 0, 0, 0, 0, 0)
records = pack("<Q32xQ24xQ", (1 << 52) | 192, 232, 264)
(Path(sys.argv[1]) / "stripped").write_bytes(header + segment + section + records + b"CacheReader\0")
PY
  if python3 -I "$checker" "$d/stripped" "$d/CacheReader" 2>"$d/error"; then
    bad "accepted colliding Objective-C classes"
  else check "class collision named" grep -q 'collision: .*CacheReader' "$d/error"; fi
  check "distinct classes with shared imports and debug symbols" python3 -I "$checker" "$d/CacheReader" "$d/MullionCacheReader"
}

fx_local_mach9() {
  local d=$1 src=$1/source app="$1/SWTOR on Mac.app" sub hash expected
  local resources="$app/Contents/Resources" payload="$app/Contents/Resources/components-arm64"
  local -x SWTOR_ON_MAC_COMPONENTS_DIR=$src SWTOR_ON_MAC_DX12_SEED="" SWTOR_ON_MAC_STANDIN=0 SWTOR_ON_MAC_VERSION=0.3.0-dev.1
  mkdir -p "$d"
  "$BASH" scripts/stage-components.sh --standin "$src"
  rm "$src/STANDIN"
  fx_objc_classes "$d"
  cp "$d/CacheReader" "$src/d9mt/aarch64-unix/d9mtmetal.so"
  cp "$d/MullionCacheReader" "$src/mullion/aarch64-unix/winemetal.so"
  echo eventcount >>"$src/wine/ntdll/ntdll.so"
  mkdir -p "$d/wine/wine.app"
  echo fixture >"$d/wine/wine.app/version"
  tar -cJf "$d/next.tar.xz" -C "$d" wine/wine.app
  hash=$(som_sha256_file "$d/next.tar.xz")
  mkdir -p "$d/cache/downloads/$hash"
  mv "$d/next.tar.xz" "$d/cache/downloads/$hash/"
  sed -e 's/^mach9_version=.*/mach9_version=v0.9.0/' -e 's|^mach9_url=.*|mach9_url=https://github.com/fixture/next.tar.xz|' \
    -e "s/^mach9_sha256=.*/mach9_sha256=$hash/" prebuilt.lock >"$src/VERSION"
  expected="engine: Mach9 v0.9.0 (next.tar.xz, sha256 $hash)"
  for sub in wine/ntdll wine/macdrv wine/d3dx9 wine/kernel32 fex; do
    echo "$expected" >"$src/$sub/VERSION"
  done
  echo "engine: Mach9 v0.8.1 (next.tar.xz, sha256 $hash)" >"$src/wine/ntdll/VERSION"
  if "$BASH" scripts/stage-components.sh --bundle "$d/mixed" 2>"$d/error"; then
    bad "accepted local Mach9 mismatch"
  else check "local Mach9 mismatch commits nothing" eval '[ ! -e "$d/mixed" ] && grep -q "wine/ntdll.*Mach9" "$d/error"'; fi
  echo "$expected" >"$src/wine/ntdll/VERSION"
  echo mach9_version=v0.9.0 >>"$src/VERSION"
  if "$BASH" scripts/stage-components.sh --bundle "$d/invalid" 2>"$d/error"; then
    bad "accepted duplicate local pin"
  else check "local lock parsed strictly" grep -q 'duplicate pin' "$d/error"; fi
  sed '$d' "$src/VERSION" >"$d/valid"
  mv "$d/valid" "$src/VERSION"
  ./build.sh --stage-only "$app"
  check "local Mach9 VERSION preserved" cmp -s "$src/VERSION" "$payload/VERSION"
  check "Install fetches the same Mach9" cmp -s "$src/VERSION" "$resources/prebuilt.lock"
  check "build records the local lock digest" grep -Fxq "components $(som_sha256_file "$src/VERSION")" "$resources/VERSIONS"
  if cmp -s "$src/VERSION" "$resources/prebuilt.lock"; then
    SWTOR_ON_MAC_CACHE_DIR="$d/cache" "$BASH" "$resources/scripts/stage-components.sh" --mach9 "$d/install"
    SWTOR_ON_MAC_CACHE_DIR="$d/cache" "$BASH" scripts/stage-components.sh --mach9 "$payload/VERSION" "$d/eval"
    check "Install and eval unpack the same local Mach9" diff -r "$d/install/wine" "$d/eval/wine"
  fi
  if "$BASH" scripts/stage-components.sh --verify-release "$payload" 2>"$d/error"; then
    bad "accepted LOCAL release"
  else ok "LOCAL excluded from releases"; fi
  rm "$payload/fex/VERSION"
  if "$BASH" scripts/stage-components.sh --after-signing "$payload" 2>"$d/error"; then
    bad "accepted LOCAL without FEX engine"
  else check "LOCAL rechecked after signing" grep -q 'fex.*Mach9' "$d/error"; fi
  cp "$src/fex/VERSION" "$payload/fex/"
  if [ "$(uname -s)" = Darwin ]; then return 0; fi
  if [ ! -x scripts/eval-built-app.sh ]; then bad "missing built-app eval"; return; fi

  local runtime=$d/mock/wine.app/Contents/SharedSupport/wine bin output=$d/output
  local -a smoke=("$BASH" scripts/eval-built-app.sh --mach9-dir "$d/mock" "$app")
  bin=$runtime/bin
  mkdir -p "$bin" "$runtime/lib/wine/"{,dxgi/dxmt/}aarch64-{windows,unix} "$app/Contents/MacOS"
  echo launcher >"$app/Contents/MacOS/SWTORonMac"
  chmod +x "$app/Contents/MacOS/SWTORonMac"
  printf '%s\n' '#!/bin/bash' '[ "$1" = -k ] || exit 1' >"$bin/wineserver"
  printf 'echo "$WINEPREFIX" >>%q\n' "$d/stopped" >>"$bin/wineserver"
  printf '%s\n' '#!/bin/bash' 'echo "wine client error:0: version mismatch 997/1001." >&2' 'exit 1' >"$bin/wine64"
  chmod +x "$bin/wine64" "$bin/wineserver"
  cp -R "$app" "$d/before"
  if "${smoke[@]}" >"$output" 2>&1; then bad "accepted protocol mismatch"
  else check "eval names version mismatch" grep -q 'version mismatch 997/1001' "$output"; fi
  printf '%s\n' '#!/bin/bash' 'exit 9' >"$bin/wine64"
  if "${smoke[@]}" >"$output" 2>&1; then bad "accepted exit 9"
  else check "eval rejects silent nonzero exit" grep -q 'exit 9' "$output"; fi
  printf '%s\n' '#!/bin/bash' 'echo "dyld: Library not loaded" >&2' >"$bin/wine64"
  if "${smoke[@]}" >"$output" 2>&1; then bad "accepted loader error with exit 0"
  else check "eval catches dyld on success" grep -q dyld "$output"; fi
  cat >"$bin/wine64" <<'STUB'
#!/bin/bash
set -eu
[ "$*" = "cmd /c exit 0" ] && [ "$WINEPREFIX" = "$HOME/prefix" ] || exit 1
lib=${0%/bin/wine64}/lib/wine
grep -q eventcount "$lib/aarch64-unix/ntdll.so"
grep -Fq wine/kernel32/kernel32.dll "$lib/aarch64-windows/kernel32.dll"
cmp "$lib/aarch64-windows/libarm64ecfex.dll" "$lib/aarch64-windows/xtajit64.dll"
test -s "$lib/dxgi/dxmt/aarch64-unix/winemetal.so"
test -s "$lib/aarch64-unix/d9mtmetal.so"
STUB
  WINEPREFIX="$d/foreign" check "eval passes isolated handshake" "${smoke[@]}"
  check "eval stops each server and removes prefix" eval '[ "$(wc -l <"$d/stopped")" -eq 4 ] && [ ! -e "$(tail -1 "$d/stopped")" ]'
  check "eval leaves app unchanged" diff -r "$d/before" "$app"
  echo stale >"$payload/wine/macdrv/VERSION"
  if "${smoke[@]}" >"$output" 2>&1; then bad "eval accepted stale engine"
  else check "eval rejects stale engine" grep -q 'macdrv.*Mach9' "$output"; fi
  cp "$src/wine/macdrv/VERSION" "$payload/wine/macdrv/"
  echo stale >>"$payload/MANIFEST"
  if "$BASH" scripts/eval-built-app.sh --skip-wine "$app" >"$output" 2>&1; then bad "eval repaired stale manifest"
  else check "static eval rejects stale manifest" grep -q 'manifest mismatch' "$output"; fi
}

fx_prebuilt_lock() {
  local -x SWTOR_ON_MAC_KIT_DIR="" SWTOR_ON_MAC_COMPONENTS_DIR="" SWTOR_ON_MAC_DX12_SEED="" RELEASE_DIR=release
  local d=$1 src=$1/staged flags rc kind archive hash path
  local components="$d/dist/SWTOR on Mac.app/Contents/Resources/components-arm64"
  mkdir -p "$d/scripts" "$components"
  fx_objc_classes "$d"
  cp scripts/check-objc-collisions.py scripts/{stage-components,release,cache-env}.sh "$d/scripts/"
  cp prebuilt.lock "$d/"
  check "d9mt ARM64 release by commit" grep -Exq 'd9mt_url=https://github\.com/jdrly/d9mt/releases/download/arm64-builds/d9mt-arm64-[0-9a-f]{40}\.tar\.xz' prebuilt.lock
  check "d9mt archive checksum" grep -Exq 'd9mt_sha256=[0-9a-f]{64}' prebuilt.lock
  check "kernel32 ARM64 release by commit" grep -Exq 'kernel32_url=https://github\.com/jdrly/wine/releases/download/arm64-builds/kernel32-arm64-[0-9a-f]{40}\.tar\.xz' prebuilt.lock
  check "kernel32 archive checksum" grep -Exq 'kernel32_sha256=[0-9a-f]{64}' prebuilt.lock
  "$d/scripts/stage-components.sh" --standin "$src"
  check "marked offline payload" test -s "$src/STANDIN"
  check "independent Metal bridges" test ! "$src/d9mt/aarch64-unix/d9mtmetal.so" -ef "$src/mullion/aarch64-unix/winemetal.so"
  rc=0
  SWTOR_ON_MAC_COMPONENTS_DIR="$src" "$d/scripts/release.sh" --no-release >"$d/error" 2>&1 || rc=$?
  check "release refuses component override" eval '[ "$rc" = 1 ] && grep -q SWTOR_ON_MAC_COMPONENTS_DIR "$d/error"'
  for flags in "--dev --no-relase" "--dev --no-release extra" "--no-release --dev" "--dev --dev"; do
    rc=0
    # shellcheck disable=SC2086
    SWTOR_ON_MAC_STANDIN=1 "$BASH" "$d/scripts/release.sh" $flags >"$d/error" 2>&1 || rc=$?
    check "release refuses $flags before packaging" test "$rc" = 2
  done
  touch "$components/STANDIN"
  rc=0
  SWTOR_ON_MAC_STANDIN=0 "$d/scripts/release.sh" --no-release >"$d/error" 2>&1 || rc=$?
  check "release refuses a staged stand-in" eval '[ "$rc" = 1 ] && grep -q STANDIN "$d/error"'
  local prerelease
  for prerelease in 0.3.0-dev.1 1.0.0-rc.1; do
    echo "<plist version=\"1.0\"><dict><key>CFBundleShortVersionString</key><string>$prerelease</string></dict></plist>" >"$d/dist/SWTOR on Mac.app/Contents/Info.plist"
    rc=0
    SWTOR_ON_MAC_KIT_DIR="$src" "$BASH" "$d/scripts/release.sh" --sign-only >"$d/error" 2>&1 || rc=$?
    check "$prerelease sign-only permits overrides but refuses stand-ins" eval '[ "$rc" = 1 ] && grep -q STANDIN "$d/error"'
  done
  rm "$components/STANDIN"
  rc=0
  SWTOR_ON_MAC_STANDIN=0 RELEASE_NOTES="$d/missing" "$BASH" "$d/scripts/release.sh" --dev --no-release >"$d/error" 2>&1 || rc=$?
  check "the RC reaches the pre-release notes check" eval '[ "$rc" = 1 ] && grep -q "Missing release notes" "$d/error"'
  echo 'APP_VERSION=${SWTOR_ON_MAC_VERSION:-9.8.7}' >"$d/build.sh"
  rc=0
  SWTOR_ON_MAC_STANDIN=0 "$d/scripts/release.sh" >"$d/error" 2>&1 || rc=$?
  check "draft checks the prepared candidate independently of dist" eval '[ "$rc" = 1 ] && grep -q "release/9.8.7/" "$d/error"'
  sed '/^d3dx9_/s/=.*/=/' prebuilt.lock >"$d/prebuilt.lock"
  if "$d/scripts/stage-components.sh" --verify-release "$src" 2>"$d/error"; then
    bad "release accepted incomplete pins"
  else check "release requires all driver pins" grep -q "missing d3dx9 URL or SHA-256" "$d/error"; fi
  sed '/^kernel32_/s/=.*/=/' prebuilt.lock >"$d/prebuilt.lock"
  if "$d/scripts/stage-components.sh" --verify-release "$src" 2>"$d/error"; then
    bad "release accepted incomplete kernel32 pin"
  else check "release requires kernel32 pin" grep -q "missing kernel32 URL or SHA-256" "$d/error"; fi
  echo "x[\$(touch '$d/injected')]=1" >>"$d/prebuilt.lock"
  rc=0
  "$d/scripts/stage-components.sh" --standin "$d/bad" 2>"$d/error" || rc=$?
  check "lock never evaluated" eval '[ "$rc" = 1 ] && [ ! -e "$d/injected" ]'
  local engine_hash sub version=v0.8.1
  echo "mach9_version=$version" >"$d/prebuilt.lock"
  mkdir -p "$d/wine/wine.app"
  echo mock >"$d/wine/wine.app/loader"
  for kind in mach9 ntdll macdrv fex d3dx9 kernel32 d9mt mullion; do
    case "$kind" in
      mach9) path=$d ;;
      fex|d9mt|mullion) path=$src/$kind ;;
      *) path=$src/wine/$kind ;;
    esac
    case "$kind" in
      ntdll|macdrv|fex|d3dx9|kernel32)
        echo "engine: Mach9 $version (mach9.tar.xz, sha256 $engine_hash)" >"$path/VERSION" ;;
    esac
    archive=$kind.tar.xz
    case "$kind" in
      mach9) tar -cJf "$d/$archive" -C "$path" wine/wine.app ;;
      d9mt) tar -cJf "$d/$archive" -C "$path" aarch64-windows/d3d9.dll aarch64-windows/d9mtmetal.dll \
        aarch64-unix/d9mtmetal.so VERSION LICENSE LICENSES THIRD_PARTY_NOTICES.md bridge/LICENSE bridge/COPYING.LIB ;;
      *) tar -cJf "$d/$archive" -C "$path" . ;;
    esac
    hash=$(som_sha256_file "$d/$archive")
    if [ "$kind" = mach9 ]; then engine_hash=$hash; fi
    mkdir -p "$d/cache/downloads/$hash"
    mv "$d/$archive" "$d/cache/downloads/$hash/"
    printf '%s_url=https://github.com/fixture/%s\n%s_sha256=%s\n' "$kind" "$archive" "$kind" "$hash" >>"$d/prebuilt.lock"
  done
  SWTOR_ON_MAC_CACHE_DIR="$d/cache" "$d/scripts/stage-components.sh" "$d/verified"
  check "verified archives unpacked together" test -s "$d/verified/wine/wine.app/loader"
  check "d9mt binaries, version, licenses and notices preserved" diff -r "$src/d9mt" "$d/verified/d9mt"
  mkdir -p "$d/src/d9mt"
  echo fixture >"$d/src/d9mt/swtor-seed-common.d9mtstate"
  local dx12_seed=mullion/swtor-dx12-seed.bin
  echo fixture12 >"$d/private seed"
  SWTOR_ON_MAC_CACHE_DIR="$d/cache" SWTOR_ON_MAC_DX12_SEED="$d/private seed" \
    "$d/scripts/stage-components.sh" --bundle "$d/seeded"
  local seed_hash
  seed_hash=$(som_sha256_file "$d/src/d9mt/swtor-seed-common.d9mtstate")
  check "bundle inventories my optional seed" grep -Fxq "$seed_hash  d9mt/swtor-seed-common.d9mtstate" "$d/seeded/MANIFEST"
  seed_hash=$(som_sha256_file "$d/private seed")
  check "bundle inventories the DX12 seed" grep -Fxq "$seed_hash  $dx12_seed" "$d/seeded/MANIFEST"
  cp "$d/stripped" "$d/seeded/d9mt/aarch64-unix/d9mtmetal.so"
  cp "$d/CacheReader" "$d/seeded/mullion/aarch64-unix/winemetal.so"
  "$d/scripts/stage-components.sh" --after-signing "$d/seeded"
  check "release verifies both seeds" "$d/scripts/stage-components.sh" --verify-release "$d/seeded" 2>"$d/error"
  echo changed >>"$d/seeded/$dx12_seed"
  if "$d/scripts/stage-components.sh" --verify-release "$d/seeded" 2>"$d/error"; then
    bad "accepted changed DX12 seed"
  else check "release detects changed DX12 seed" grep -q 'manifest mismatch' "$d/error"; fi
  cp "$d/stripped" "$d/verified/d9mt/aarch64-unix/d9mtmetal.so"
  cp "$d/CacheReader" "$d/verified/mullion/aarch64-unix/winemetal.so"
  if "$d/scripts/stage-components.sh" --verify-release "$d/verified" 2>"$d/error"; then
    bad "release accepted stale bridge digests"
  else check "release checks the manifest" grep -q 'manifest mismatch' "$d/error"; fi
  "$d/scripts/stage-components.sh" --after-signing "$d/verified"
  check "release allows the known collision" "$d/scripts/stage-components.sh" --verify-release "$d/verified" 2>"$d/error"
  check "release reports the collision" grep -q 'collision: CacheReader' "$d/error"
  # I change the engine pin from protocol 997 to 1001 before updating the replacements.
  local next_hash
  next_hash=$(som_sha256_file "$d/prebuilt.lock")
  mv "$d/prebuilt.lock" "$d/old-lock"
  sed "s/v0.8.1/v0.9.0/; s/$engine_hash/$next_hash/" "$d/old-lock" >"$d/prebuilt.lock"
  if SWTOR_ON_MAC_CACHE_DIR="$d/cache" "$d/scripts/stage-components.sh" --bundle "$d/mixed" 2>"$d/error"; then
    bad "staged protocol 997 ntdll with protocol 1001"
  else check "mixed engine refused before staging" eval '[ ! -e "$d/mixed" ] && grep -q "wine/ntdll.*Mach9" "$d/error"'; fi
  cp "$d/prebuilt.lock" "$d/verified/VERSION"
  echo "engine: Mach9 v0.8.1 (mach9.tar.xz, sha256 $next_hash)" >"$d/verified/wine/macdrv/VERSION"
  echo "engine: Mach9 v0.9.0 (mach9.tar.xz, sha256 $engine_hash)" >"$d/verified/fex/VERSION"
  for sub in wine/ntdll wine/macdrv wine/d3dx9 wine/kernel32 fex; do
    if "$d/scripts/stage-components.sh" --after-signing "$d/verified" 2>"$d/error"; then
      bad "accepted stale $sub"
    else check "stale $sub named" grep -q "$sub.*Mach9" "$d/error"; fi
    echo "engine: Mach9 v0.9.0 (mach9.tar.xz, sha256 $next_hash)" >"$d/verified/$sub/VERSION"
  done
  check "matched protocol 1001" "$d/scripts/stage-components.sh" --after-signing "$d/verified"
  mv "$d/old-lock" "$d/prebuilt.lock"
  echo damage >>"$d/cache/downloads/$hash/$archive"
  rc=0
  SWTOR_ON_MAC_CACHE_DIR="$d/cache" "$d/scripts/stage-components.sh" "$d/bad" 2>"$d/error" || rc=$?
  check "damaged cache never committed" eval '[ "$rc" = 1 ] && grep -q "SHA-256 mismatch" "$d/error" && [ ! -e "$d/bad" ]'
  if SWTOR_ON_MAC_COMPONENTS_DIR="$src" "$d/scripts/stage-components.sh" --bundle "$d/old" 2>"$d/error"; then
    bad "accepted local Wine without eventcount"
  else check "old Wine lacks eventcount" grep -q eventcount "$d/error"; fi
  echo ' eventcount' >>"$src/wine/ntdll/ntdll.so"
  echo 'commit: abcdef0123456789' >"$src/d9mt/VERSION"
  touch "$src/$dx12_seed"
  if SWTOR_ON_MAC_COMPONENTS_DIR="$src" "$d/scripts/stage-components.sh" --bundle "$d/empty" 2>"$d/error"; then
    bad "accepted empty DX12 seed"
  else check "local seed must be nonempty" grep -q 'invalid DX12 seed' "$d/error"; fi
  cp "$d/private seed" "$src/$dx12_seed"
  SWTOR_ON_MAC_COMPONENTS_DIR="$src" "$d/scripts/stage-components.sh" --bundle "$d/local"
  check "local DX12 seed hash" grep -Fxq "$seed_hash  $dx12_seed" "$d/local/MANIFEST"
  echo signature >>"$d/local/d9mt/aarch64-unix/d9mtmetal.so"
  "$d/scripts/stage-components.sh" --after-signing "$d/local"
  hash=$(som_sha256_file "$d/local/d9mt/aarch64-unix/d9mtmetal.so")
  check "signed bridge digest" grep -Fxq "$hash  d9mt/aarch64-unix/d9mtmetal.so" "$d/local/MANIFEST"
  check "local revision" grep -Fxq d9mt_revision=abcdef0123456789 "$d/local/MANIFEST"
  check "local wake support" grep -Fxq wine_eventcount=yes "$d/local/MANIFEST"
  check "no pin for missing metadata" grep -Fxq mullion_revision=unknown "$d/local/MANIFEST"
  rm "$src/mullion/aarch64-unix/winemetal.so"
  ln "$src/d9mt/aarch64-unix/d9mtmetal.so" "$src/mullion/aarch64-unix/winemetal.so"
  if SWTOR_ON_MAC_COMPONENTS_DIR="$src" "$d/scripts/stage-components.sh" "$d/bad" 2>"$d/error"; then
    bad "shared bridge accepted"
  else check "hard-linked bridge refused" grep -q "shared bridge" "$d/error"; fi
  rm "$src/mullion/aarch64-unix/winemetal.so"
  ln -s "$src/d9mt/aarch64-unix/d9mtmetal.so" "$src/mullion/aarch64-unix/winemetal.so"
  rc=0
  SWTOR_ON_MAC_COMPONENTS_DIR="$src" "$d/scripts/stage-components.sh" "$d/bad" 2>"$d/error" || rc=$?
  check "linked bridge refused" eval '[ "$rc" = 1 ] && [ ! -e "$d/bad" ]'
  fx_local_mach9 "$d/mach9"
}

fx_som_shim() {
  local shim=$1 d=$2 rc=0
  mkdir -p "$d"
  echo "2026-10-25 18:04:57.723 I loginwindow[123] Old Republic Launcher not allowed by BTM so terminating its subordinates" >"$d/log"
  SWTOR_ON_MAC_BTM_LOG=$d/log "$shim" btm-check 1h >"$d/out"
  check "legacy probe returns only the timestamp" grep -Fxq "2026-10-25 18:04:57" "$d/out"
  "$shim" install secret >"$d/out" 2>&1 || rc=$?
  check "legacy command refused without echoing args" eval '[ "$rc" = 2 ] && grep -q "Upgrade to 0.3.0" "$d/out" && ! grep -q secret "$d/out"'
}

fx_recipes() {
  local state="$d/home/Library/Caches/SWTOR on Mac/arm64/d9mt/state" name=swtor.exe.d9mtstate variant
  local -x USER=UserCanary PATH="$d/bin:$PATH" SWTOR_ON_MAC_ROOT=$d
  mkdir -p "$state"
  python3 -I - "$d" <<'PY'
from hashlib import sha1
from pathlib import Path
from struct import pack
import sys

def fnv(data):
    h = 14695981039346656037
    for b in data:
        h = (h ^ b) * 1099511628211 % (1 << 64)
    return pack('<Q', h)

def cache(clean, count=1):
    header = pack('<8sIIIIQI20s', b'D9MTSTC\0', 1, 64, 384, count if clean else count + 1,
                  0x5c03de80f775bb40, 0 if clean else 123, b'' if clean else b'HeaderCanary')
    entries = []
    for i in range(count if clean else count + 1):
        fields = (0, 0, 0, 0) if clean else (3, 100, 4 if i < count else 0, 1234567)
        head = pack('<4BIII', 1, 1, 1, *fields)
        state = bytearray(304)
        state[:8] = pack('<IHBB', 30, 0, 3, 0 if clean else 255)
        state[160:164] = pack('<HBB', 12, 1, 3)
        state[240:242] = bytes([1, 1])
        state[244:292] = pack('<I8B', 0, 0, 15, 1, 0, 0, 1, 0, 0) * 4
        state[293] = 4
        if not clean:
            state[8:16] = b'Unneeded'
        hashes = sha1(f"31-{2*i}".encode()).digest() + sha1(f"31-{2*i+1}".encode()).digest()
        body = head + hashes + state + (bytes(16) if clean else b'ReservedCanary!!')
        entries.append(body)
    if clean:
        entries.sort()
    return header + fnv(header) + b"".join(fnv(b) + b for b in entries)

root = Path(sys.argv[1])
raw = cache(False)
(root / 'valid').write_bytes(raw)
(root / 'large').write_bytes(cache(False, 512))
(root / 'large-clean').write_bytes(cache(True, 512))
(root / 'expected').write_bytes(cache(True))
(root / 'header').write_bytes(raw[:56] + bytes(8) + raw[64:])
(root / 'entry').write_bytes(raw[:-1] + b'?')
(root / 'truncated').write_bytes(raw[:-1])
for name, text in [('private', b'AccountCanary'), ('profile', b'UserCanary'), ('path', b'/Users/zx/'), ('token', b'--session=Secret')]:
    body = raw[72:88] + text.ljust(40, b'\0') + raw[128:448]
    (root / name).write_bytes(raw[:64] + fnv(body) + body + raw[448:])
PY
  cp "$d/valid" "$state/$name"
  for variant in "$state" "$logs"; do
    touch "$variant/$name".{journal,shaders,seedskip}
  done
  cp "$d/valid" "$logs/$name"
  zip=$("$BASH" "$r/collect-logs.sh" "$d" 2>"$d/errors")
  unzip -Z1 "$zip" >"$d/files"
  check "default zip excludes recipes and sidecars" eval '! grep -E "[.](d9mtstate|journal|shaders|seedskip)" "$d/files"'
  zip=$("$BASH" "$r/collect-logs.sh" --include-recipes "$d" 2>"$d/errors")
  unzip -p "$zip" "*/$name" >"$d/export"
  check "only learned recipes, no session, time or padding, both checks regenerated" cmp "$d/expected" "$d/export"
  check "cache unmodified" cmp "$d/valid" "$state/$name"
  unzip -Z1 "$zip" >"$d/files"
  check "opt-in excludes sidecars" eval '! grep -E "[.](journal|shaders|seedskip)" "$d/files"'
  cp "$d/large" "$state/$name"
  echo 'owner zx' >"$logs/owner.log"
  USER=zx
  zip=$("$BASH" "$r/collect-logs.sh" --include-recipes "$d" 2>"$d/errors")
  unzip -p "$zip" "*/$name" >"$d/export"
  check "512 learned recipes survive a short user name" cmp "$d/large-clean" "$d/export"
  for variant in zx ZX; do
    check "hash bytes include $variant as a word" env LC_ALL=C grep -awq "$variant" "$d/large-clean"
  done
  check "short user name still redacted in logs" eval 'unzip -p "$zip" "*/logs/owner.log" | piped "owner NAME"'
  for variant in missing linked header entry truncated private profile path token; do
    rm -f "$state/$name"
    case $variant in
      missing) ;;
      linked) ln -s "$d/valid" "$state/$name" ;;
      *) cp "$d/$variant" "$state/$name" ;;
    esac
    zip=$("$BASH" "$r/collect-logs.sh" --include-recipes "$d" 2>"$d/errors")
    unzip -Z1 "$zip" >"$d/files"
    check "$variant state skipped" eval '! grep -F .d9mtstate "$d/files"'
    check "$variant state explained" eval 'unzip -p "$zip" "*/system-info.txt" | piped "DX9 pipeline recipes: skipped"'
  done
}

fx_collect_logs_030() {
  local r=$1 d=$2 som="$2/home/Library/Application Support/SWTOR on Mac" zip pair file
  local gs="$som/prefix-arm64/drive_c/users/UserCanary/AppData/Local/SWTOR/swtor/settings"
  local logs="$d/home/Library/Logs/SWTOR on Mac"
  mkdir -p "$gs" "$logs" "$d/home/Library/Caches/SWTOR on Mac/arm64/d9mt" "$d/bin"
  local diag="$d/home/Library/Logs/DiagnosticReports"
  mkdir -p "$diag" "$som/prefix-arm64/drive_c/users/Public"
  echo '"procPath" : "/Users/UserCanary/Library/Application Support/SWTOR on Mac/engine-arm64/wine.app/Contents/MacOS/wine"' >"$diag/wine-arm64.ips"
  echo 'Star Wars - The Old Republic' >>"$diag/wine-arm64.ips"
  touch "$gs/AccountCanary_Account.ini"
  printf '%s\n' '[Renderer]' 'Width = 2560' '[Game]' 'secret = IniCanary' >"$gs/client_settings.ini"
  local other="$som/prefix-arm64/drive_c/users/Another/AppData/Local/SWTOR/swtor/settings"
  mkdir -p "$other"
  printf '%s\n' '[Renderer]' 'Width = 1280' >"$other/client_settings.ini"
  echo 'Path: /Users/USER/Library/Application Support/SWTOR on Mac/*/wine.app/Contents/MacOS/wine' >"$diag/wine-HostCanary.hang"
  echo shortened >>"$diag/wine-HostCanary.hang"
  echo 'Path: /Users/USER/Library/Application Support/GW2 on Mac/*/wine.app/Contents/MacOS/wine' >"$diag/wine-other.hang"
  echo OtherCanary >>"$diag/wine-other.hang"
  printf '#!/bin/sh\necho HostCanary\n' >"$d/bin/hostname"
  printf '#!/bin/sh\ncase "$1:$USER" in -un:zx) echo zx ;; -un:*) echo admin ;; *) exec /usr/bin/id "$@" ;; esac\n' >"$d/bin/id"
  chmod +x "$d/bin/hostname" "$d/bin/id"
  mkdir "$som/prefix-arm64/drive_c/users/core" "$som/prefix-arm64/drive_c/users/core-PrivateCanary"
  printf '%s\n' 'C:\prefix\drive_c\users\admin\Desktop' '/Volumes/Backup/Users/admin/Desktop' 'core score core-PrivateCanary' >"$logs/paths.log"
  mkdir -p "$som/engine-arm64/wine.app/Contents"
  echo '<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>org.fixture.wine</string></dict></plist>' >"$som/engine-arm64/wine.app/Contents/Info.plist"
  echo arm64 >"$som/generation"
  echo RegistryCanary >"$som/prefix-arm64/mac-driver.reg"
  printf '%s\n' renderer=dx9 vsync=0 fps_limit=120 token=SettingsCanary >"$som/settings-03.conf"
  printf '%s\n' cursor_size=1.5 cursor_size=CursorCanary >"$som/cursor-03.conf"
  printf '%s\n' FEX_HARDWARE_TSO=1 SWTOR_VSYNC=1 SWTOR_FPS_LIMIT=120 'command=swtor.exe --session=EnvCanary' >"$som/env-arm64"
  echo 'AccountCanary UserCanary --session=CliCanary name@example.com' >"$logs/wine.log"
  echo 'SWTOR on Mac heat: swtor.exe WINE_HEAT_WAKE=eventcount' >>"$logs/wine.log"
  printf '%s\n' wine_pid=12345 "verification=failed: components" >"$logs/launch-receipt.txt"
  printf '%s\n' 'heat pid 123 exe swtor.exe mode count seconds 1.0 threads 1' 'total release 100 wake_skipped 90 evc_wake 8 wake_none 2' 'thread 0001 name AccountCanary' >"$logs/heat-123.log"
  mkdir "$logs/blockmap"
  for file in heat-123.log heat-raw-123.bin fex-blockmap-123.bin; do
    echo BlockmapCanary >"$logs/blockmap/$file"
  done
  echo 'eyJLeakCanary' >"$logs/test.log"
  printf '#!/bin/sh\necho 2147483648\n' >"$d/bin/sysctl"
  chmod +x "$d/bin/sysctl"
  zip=$(USER=UserCanary PATH="$d/bin:$PATH" SWTOR_ON_MAC_ROOT=$d "$r/collect-logs.sh" "$d" 2>"$d/errors")
  unzip -p "$zip" >"$d/all"
  check "ARM64 account, profile, email, settings and arguments excluded" eval '! grep -Ei "Canary|name@example" "$d/all"'
  check "leak check drops an incomplete token" grep -q 'logs/test.log' "$d/all"
  check "Mach9 crash report preserves the title" grep -Fxq 'Star Wars - The Old Republic' "$d/all"
  check "failure before stale session" eval 'unzip -p "$zip" "*/session-report.txt" | sed -n 1p | piped "failed"'
  check "missing eventcount in Collect Logs" eval 'unzip -p "$zip" "*/session-report.txt" | piped "WARNING: WINE_HEAT_WAKE=eventcount"'
  check "Mach9 shortened report" grep -Fxq shortened "$d/all"
  unzip -Z1 "$zip" >"$d/names"
  check "Collect Logs excludes blockmap files" eval '! grep -E "/blockmap/|/(heat-raw|fex-blockmap)-" "$d/names"'
  check "crash entry hides the hostname" grep -q '/crash-reports/wine-NAME.hang$' "$d/names"
  check "Windows path" grep -Fxq 'C:\prefix\drive_c\users\USER\Desktop' "$d/all"
  check "volume path" grep -Fxq '/Volumes/Backup/Users/USER/Desktop' "$d/all"
  check "profile redaction preserves words" grep -Fxq 'NAME score NAME' "$d/all"
  check "ARM64 reads the staged Wine bundle identifier" grep -qF org.fixture.wine "$d/all"
  check "ARM64 ignores CrossOver cache" eval '! grep -q com.codeweavers.CrossOver.wineloader "$d/all"'
  check "ARM64 graphics" grep -Fxq 'Width = 2560' "$d/all"
  check "ARM64 cache sizes" grep -q 'ARM64 d9mt cache' "$d/all"
  check "Collect Logs keeps the wake counters" grep -Fxq 'total release 100 wake_skipped 90 evc_wake 8 wake_none 2' "$d/all"
  check "launch receipt in logs" grep -Fxq wine_pid=12345 "$d/all"
  fx_recipes
  rm "$gs/client_settings.ini" "$other/client_settings.ini"
  local old="$som/prefix/drive_c/users/crossover/AppData/Local/SWTOR/swtor/settings"
  mkdir -p "$old"
  printf '%s\n' '[Renderer]' 'Width = 9999' >"$old/client_settings.ini"
  zip=$(USER=UserCanary PATH="$d/bin:$PATH" SWTOR_ON_MAC_ROOT=$d "$r/collect-logs.sh" "$d" 2>"$d/errors")
  unzip -Z1 "$zip" >"$d/names"
  check "no stale graphics from the previous prefix" eval '! grep -q game-graphics-settings "$d/names"'
  echo legacy >"$som/generation"
  echo dx12=on >"$som/settings.conf"
  for pair in 26.3:9 26.4:12; do
    zip=$(SWTOR_ON_MAC_TEST_MACOS_VERSION=${pair%:*} PATH="$d/bin:$PATH" SWTOR_ON_MAC_ROOT=$d "$r/collect-logs.sh" "$d" 2>"$d/errors")
    unzip -p "$zip" "*/system-info.txt" >"$d/legacy"
    check "legacy settings on macOS ${pair%:*}" grep -q "Settings set chosen now .*: DirectX ${pair#*:}'s" "$d/legacy"
  done
  for pair in FEX_HARDWARE_TSO=1 SWTOR_VSYNC=1 SWTOR_FPS_LIMIT=120 renderer=dx9 vsync=0 fps_limit=120 cursor_size=1.5; do
    check "safe diagnostic setting $pair" grep -Fxq "$pair" "$d/all"
  done
}

fx_appcast_030() {
  local d=$1 signature=fixture pub=""
  mkdir -p "$d"
  if [ "$(uname -s)" = Darwin ]; then
    swift - >"$d/keys" <<'SWIFT'
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
print(key.publicKey.rawRepresentation.base64EncodedString())
print(try key.signature(for: Data("abc".utf8)).base64EncodedString())
SWIFT
    pub=$(head -1 "$d/keys")
    signature=$(tail -1 "$d/keys")
  fi
  fx_appcast_feed "$d/0.3.0" 0.3.0 "$signature" "$pub"
  fx_appcast_feed "$d/1.0.0" 1.0.0 "$signature" "$pub"
}

fx_appcast_feed() {
  local d=$1 v=$2 signature=$3 pub=$4 feed=$1/appcast.xml rc=0
  mkdir -p "$d"
  printf abc >"$d/SWTOR-on-Mac-$v.dmg"
  cat >"$d/current" <<XML
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>
<item>
<sparkle:version>$v</sparkle:version>
<sparkle:shortVersionString>$v</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
<enclosure url="https://example.org/SWTOR-on-Mac-$v.dmg" length="3" sparkle:edSignature="$signature"/>
</item>
</channel></rss>
XML
  awk -f scripts/insert-legacy-item.awk release-notes/appcast-legacy-0.1.xml "$d/current" >"$feed"
  check "the old wrapper sees 0.1.19" test "$(sed -n 's|.*<sparkle:shortVersionString>\([^<]*\).*|\1|p' "$feed" | head -1)" = 0.1.19
  check "two items with the new floor second" test "$(sed -n 's|.*<sparkle:minimumSystemVersion>\([^<]*\).*|\1|p' "$feed" | paste -sd, -)" = "26.0,27.0"
  local res="$d/SWTOR on Mac.app/Contents/Resources"
  mkdir -p "$res"
  printf '%s\n' "version=$v" "build=$v" channel=release >"$res/app.properties"
  echo 'source unknown' >"$res/VERSIONS"
  scripts/release-receipt.sh write "$d" "$d/current" >/dev/null
  check "the two-item $v feed passes receipt verification" scripts/release-receipt.sh verify "$d"
  if [ -n "$pub" ]; then
    check "only the $v DMG needs a local signature check" swift scripts/check-appcast.swift "$feed" "$d" "$pub" --allow-remote-legacy "$v"
    sed 's/>27.0</>26.0</' "$feed" >"$d/bad.xml"
    swift scripts/check-appcast.swift "$d/bad.xml" "$d" "$pub" --allow-remote-legacy "$v" >"$d/error" || rc=$?
    check "wrong macOS floor rejected" test "$rc" = 1
    sed 's|<enclosure url="https://example.org|<enclosure xmlns:sparkle="urn:other" url="https://example.org|' "$feed" >"$d/bad.xml"
    rc=0
    swift scripts/check-appcast.swift "$d/bad.xml" "$d" "$pub" --allow-remote-legacy "$v" >"$d/error" || rc=$?
    check "signature in another namespace rejected" test "$rc" = 1
    printf xyz >"$d/SWTOR-on-Mac-$v.dmg"
    rc=0
    swift scripts/check-appcast.swift "$feed" "$d" "$pub" --allow-remote-legacy "$v" >"$d/error" || rc=$?
    check "same-length replacement rejected" test "$rc" = 1
  fi
}
