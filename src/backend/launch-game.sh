#!/bin/bash
# hold-launcher forks before this check. exec keeps this PID for Wine.
set -euo pipefail
umask 077
game=$1 dir=$2 fps=$3 attempt=$4
shift 4
case "$game" in swtor.exe|swtor_RC2.exe) ;; *) exit 1 ;; esac
case "$fps" in
  0|30|40|60|120) ;;
  *)
    [ "$game" = swtor_RC2.exe ] && [ "${SWTOR_VSYNC:-}" = 1 ] &&
      [[ $fps =~ ^[1-9][0-9]{1,2}$ ]] && [ "$fps" -ge 60 ] && [ "$fps" -le 240 ] || exit 1 ;;
esac
case "$attempt" in *[!0-9a-f]*) exit 1 ;; esac
[ "${#attempt}" = 32 ] || exit 1
som="$HOME/Library/Application Support/SWTOR on Mac"
engine=$som/engine-arm64
system=$WINEPREFIX/drive_c/windows/system32
cache="$HOME/Library/Caches/SWTOR on Mac/arm64"
config=$cache/mullion/session.conf
logs="$HOME/Library/Logs/SWTOR on Mac"
if [ ! -L "$logs" ] && tmp=$(mktemp "$logs/.receipt.XXXXXX" 2>/dev/null); then
  trap 'rm -f "$tmp"' EXIT
else
  tmp=/dev/null
fi

publish() {
  [ "$tmp" != /dev/null ] || return 0
  printf 'verification=%s\n' "$1" >>"$tmp"
  mv -f "$tmp" "$logs/launch-receipt.txt"
  trap - EXIT
}
reject() { publish "failed: $1"; exit 1; }

safe_path() {
  local p=$1
  while [ -n "$p" ] && [ "$p" != "$HOME" ]; do
    [ ! -L "$p" ] || return 1
    p=${p%/*}
  done
}

printf 'wine_pid=%s\nexe=%s\nattempt=%s\n' "$$" "$game" "$attempt" >"$tmp"
[ "$(cat "$som/generation")" = arm64 ] || reject generation
echo generation=arm64 >>"$tmp"
[ "${FEX_HARDWARE_TSO:-}" = 1 ] || reject FEX_HARDWARE_TSO
[ -z "${FEX_DISKCACHE+x}" ] || reject FEX_DISKCACHE
jit=(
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
for pair in "${jit[@]}"; do
  key=${pair%%=*}
  [ "${!key-}" = "${pair#*=}" ] || reject "$key"
done
[ "${WINE_HEAT_WAKE:-}" = eventcount ] || reject WINE_HEAT_WAKE
if [ -n "${FEX_BLOCKMAP_DIR+x}${WINE_HEAT_PROF+x}${WINE_HEAT_PROF_RAW+x}${WINE_HEAT_EXE+x}${WINE_HEAT_PROF_GAME+x}" ]; then
  [ "$game" = swtor.exe ] && [ "${D9MT_PROFILE:-}" = 1 ] &&
    [ "${FEX_BLOCKMAP_DIR:-}" = "$logs/blockmap" ] && [ "${WINE_HEAT_LOG:-}" = "$logs/blockmap" ] &&
    [ "${WINE_HEAT_COUNT:-}" = 1 ] && [ "${WINE_HEAT_PROF:-}" = 1 ] && [ "${WINE_HEAT_PROF_RAW:-}" = 1 ] &&
    [ "${WINE_HEAT_EXE:-}" = swtor.exe ] && [ "${WINE_HEAT_PROF_GAME:-}" = GameThread ] &&
    [ ! -L "$som/env-arm64" ] && [ -f "$som/env-arm64" ] &&
    awk '/^SWTOR_DEBUG_LOGGING=/ { enabled = ($0 == "SWTOR_DEBUG_LOGGING=1") } END { exit !enabled }' "$som/env-arm64" 2>/dev/null &&
    "$engine/blockmap.sh" check 2>/dev/null || reject blockmap
elif [ "${WINE_HEAT_LOG-$logs}" != "$logs" ]; then
  reject WINE_HEAT_LOG
fi
[ -z "${WINE_COMPATDB_FILE+x}" ] || reject WINE_COMPATDB_FILE
[ "${WINE_COMPATDB:-}" = 'exe=*;emulate_modeset=false
exe=rundll32.exe;dll_overrides=mscoree=
exe=swtor.exe;gcmouse=false;dll_overrides=d3dx9_43=b;dll_overrides=d3d9=n,b;env=WINE_HEAT_EXE=swtor.exe;env=MULLION_USE_DEFAULT_METAL_CACHE=1
exe=swtor_RC2.exe;dxgi=dxmt;dll_overrides=d3dx9_43=b;dll_overrides=d3d9=b;dll_overrides=d3d12,d3d12core,dxgi,winemetal=b;env=WINE_HEAT_EXE=swtor_RC2.exe' ] || reject WINE_COMPATDB
[ -z "${WINE_MAC_STEAM_OVERLAY+x}" ] || reject WINE_MAC_STEAM_OVERLAY
[ -z "${DXVK_CONFIG_FILE+x}" ] || reject DXVK_CONFIG_FILE
config_summary='unset'
seed_present=0
if [ "$game" = swtor.exe ]; then
  [ "${WINEDLLOVERRIDES:-}" = d3d9=n,b ] || reject WINEDLLOVERRIDES
  [ "${D9MT_FPS_CAP:-}" = "$fps" ] || reject D9MT_FPS_CAP
  case "${SWTOR_VSYNC:-}" in 0|1) ;; *) reject DXVK_CONFIG ;; esac
  [ "${DXVK_CONFIG:-}" = "d3d9.presentInterval=$SWTOR_VSYNC;d3d9.allowOutOfRangeVsDefs=True" ] || reject DXVK_CONFIG
  echo "DXVK_CONFIG=$DXVK_CONFIG" >>"$tmp"
  if [ -n "${SWTOR_OVERLAY+x}${!D9MT_OVERLAY*}" ]; then
    [ "${SWTOR_OVERLAY:-}" = "${D9MT_OVERLAY:-}:${D9MT_OVERLAY_POS:-}:${D9MT_OVERLAY_OFFSET:-}" ] || reject D9MT_OVERLAY
    unset SWTOR_OVERLAY
    item='(fps|frametime|gpu|draws|cpu|switches|version)'
    lines="^$item(,$item){0,6}$"
    anchor='^(center|(top|center|bottom)-(left|right)|(top|bottom)-center)$'
    coordinate='(0|-?[1-9][0-9]{0,3})'
    offsets="^$coordinate,$coordinate$"
    [[ ${D9MT_OVERLAY:-} =~ $lines && ${D9MT_OVERLAY_POS:-} =~ $anchor &&
       ${D9MT_OVERLAY_OFFSET:-} =~ $offsets ]] || reject D9MT_OVERLAY
    rest=$D9MT_OVERLAY
    while [[ $rest = *,* ]]; do
      first=${rest%%,*}
      rest=${rest#*,}
      [[ ,$rest, != *",$first,"* ]] || reject D9MT_OVERLAY
    done
    x=${D9MT_OVERLAY_OFFSET%,*} y=${D9MT_OVERLAY_OFFSET#*,}
    (( x >= -4096 && x <= 4096 && y >= -4096 && y <= 4096 )) || reject D9MT_OVERLAY
    [ -z "${D9MT_OVERLAY_SCALE+x}" ] || reject D9MT_OVERLAY
    printf '%s\n' "D9MT_OVERLAY=$D9MT_OVERLAY" "D9MT_OVERLAY_POS=$D9MT_OVERLAY_POS" \
      "D9MT_OVERLAY_OFFSET=$D9MT_OVERLAY_OFFSET" >>"$tmp"
  fi
  case "${SWTOR_METALFX-off}" in
    off|0) scale=""; [ -z "${D9MT_SCENE_SCALE+x}" ] || reject D9MT_SCENE_SCALE ;;
    quality) scale=0.75 ;;
    balanced|1) scale=0.67 ;;
    performance) scale=0.50 ;;
    *) reject SWTOR_METALFX ;;
  esac
  [ "${D9MT_SCENE_SCALE:-}" = "$scale" ] || reject D9MT_SCENE_SCALE
  [ -z "${!MULLION_*}" ] || reject Mullion
  state=$cache/d9mt/state
  [ "${D9MT_STATE_CACHE:-}" = "$state" ] && [ "${D9MT_STATE_CACHE_MAX:-}" = 2048 ] || reject D9MT_STATE_CACHE
  seed=d9mt/swtor-seed-common.d9mtstate
  safe_path "$engine/$seed" || reject D9MT_STATE_CACHE_SEED
  if [ -e "$engine/$seed" ]; then
    [ "${D9MT_STATE_CACHE_SEED:-}" = "$engine/$seed" ] && [ -f "$engine/$seed" ] || reject D9MT_STATE_CACHE_SEED
    seed_present=1
  else
    [ -z "${D9MT_STATE_CACHE_SEED+x}" ] || reject D9MT_STATE_CACHE_SEED
  fi
  for p in "$HOME/Library/Caches" "${cache%/*}" "$cache" "$cache/d9mt" "$state" "$state"/swtor.exe.d9mtstate{,.journal}; do
    [ ! -L "$p" ] || reject D9MT_STATE_CACHE
  done
  echo state_cache=isolated >>"$tmp"
else
  [ "${WINEDLLOVERRIDES:-}" = 'd3d9=b;d3d12,d3d12core,dxgi,winemetal=b' ] || reject WINEDLLOVERRIDES
  [ -z "${DXVK_CONFIG+x}" ] || reject DXVK_CONFIG
  [ -z "${!D9MT_*}${SWTOR_OVERLAY+x}" ] || reject d9mt
  shaders=$cache/mullion/swtor_RC2.exe
  [ "${MULLION_SHADER_CACHE_PATH:-}" = "$shaders" ] && [ -z "${MULLION_SHADER_CACHE+x}${DXMT_CACHE_DIR+x}" ] &&
    [ -d "$shaders" ] && [ -w "$shaders" ] || reject MULLION_SHADER_CACHE_PATH
  for p in "$HOME/Library/Caches" "${cache%/*}" "$cache" "$cache/mullion" "$shaders"; do
    [ ! -L "$p" ] || reject MULLION_SHADER_CACHE_PATH
  done
  [ "${MULLION_USE_DEFAULT_METAL_CACHE:-}" = 1 ] || reject MULLION_USE_DEFAULT_METAL_CACHE
  echo mullion_cache=isolated >>"$tmp"
  [ -z "${MULLION_CONFIG+x}" ] || reject MULLION_CONFIG
  seed=mullion/swtor-dx12-seed.bin
  case "$engine/$seed" in
    [!/]*|*[[:cntrl:]]*|*'"'*|*\\*|*/../*|*/./*) reject dx12_pipeline_seed ;;
  esac
  safe_path "$engine/$seed" || reject dx12_pipeline_seed
  options=()
  if [ "$fps" != 0 ]; then
    config_summary="d3d12.preferredMaxFrameRate = $fps"
    options+=("$config_summary")
  fi
  if [ -e "$engine/$seed" ]; then
    [ -f "$engine/$seed" ] && [ -s "$engine/$seed" ] || reject dx12_pipeline_seed
    seed_present=1
    options+=("d3d12.pipelineList = \"Z:$engine/$seed\"")
    if [ "$fps" = 0 ]; then config_summary=d3d12.pipelineList; fi
  fi
  if [ "${#options[@]}" = 0 ]; then
    [ -z "${MULLION_CONFIG_FILE+x}" ] && [ ! -e "$config" ] && [ ! -L "$config" ] || reject MULLION_CONFIG_FILE
  else
    [ "${MULLION_CONFIG_FILE:-}" = "Z:$config" ] && [ -f "$config" ] && [ ! -L "$config" ] &&
      printf '%s\n' "${options[@]}" | cmp -s - "$config" || reject MULLION_CONFIG_FILE
  fi
fi
printf '%s\n' "WINE_COMPATDB=$WINE_COMPATDB" "WINEDLLOVERRIDES=$WINEDLLOVERRIDES" \
  "FEX_HARDWARE_TSO=$FEX_HARDWARE_TSO" "${jit[@]}" "WINE_HEAT_WAKE=$WINE_HEAT_WAKE" \
  "D9MT_FPS_CAP=${D9MT_FPS_CAP-unset}" \
  "D9MT_SCENE_SCALE=${D9MT_SCENE_SCALE-unset}" "MULLION_CONFIG_FILE=$config_summary" >>"$tmp"

# Wine may put a builtin or placeholder signature just after the DOS header.
check_d3dx() {
  local dll
  [ -d "$2" ] && [ -r "$2" ] && [ -x "$2" ] || reject "cannot check $1"
  for dll in "$2"/[dD]3[dD][xX]9_43.[dD][lL][lL]; do
    [ -e "$dll" ] || [ -L "$dll" ] || continue
    if [ "$1" = system32 ] && [ -f "$dll" ] && [ ! -L "$dll" ] &&
       [ "$(head -c 2 "$dll")" = MZ ] &&
       dd if="$dll" bs=1 skip=64 count=21 2>/dev/null | LC_ALL=C grep -aEq '^Wine (builtin|placeholder) DLL'; then
      continue
    fi
    reject "native d3dx9_43.dll in $1"
  done
  echo "$1.native_d3dx9_43=absent" >>"$tmp"
}
check_d3dx system32 "$system"
check_d3dx game "$dir"

# Hash fixed relative names in one pass. Never take paths from the manifest or log home paths.
check_files() (
  [ ! -L "$som/manifest-arm64.sha256" ] && [ -f "$som/manifest-arm64.sha256" ] || exit 1
  cd "$engine" || exit 1
  lib=wine.app/Contents/SharedSupport/wine/lib/wine
  dxmt=$lib/dxgi/dxmt
  files=(VERSION MANIFEST components.sha256 wine.app/Contents/SharedSupport/wine/bin/wineserver
    "$lib"/aarch64-unix/{ntdll,compatdb,winemac,libarm64ecfex,d9mtmetal}.so
    "$lib"/aarch64-windows/{d3dx9_43,kernel32,libarm64ecfex,xtajit64,d9mtmetal}.dll
    "$dxmt"/aarch64-unix/winemetal.so "$dxmt"/aarch64-windows/{d3d12,d3d12core,dxgi,winemetal,d3d11,d3d10core}.dll
    ../prefix-arm64/drive_c/windows/system32/d3d9.dll)
  if [ "$seed_present" = 1 ]; then files+=("$seed"); fi
  for file in "${files[@]}"; do
    [ -f "$file" ] && [ ! -L "$file" ] || { echo "missing or linked: $file"; exit 1; }
  done
  [ ! "$lib/aarch64-unix/d9mtmetal.so" -ef "$dxmt/aarch64-unix/winemetal.so" ] || exit 1
  if [ "$(uname -s)" = Darwin ]; then sha=(shasum -a 256); else sha=(sha256sum); fi
  "${sha[@]}" "${files[@]}" | awk -v count="${#files[@]}" -v seed="$seed" -v game="$game" '
    FILENAME == "components.sha256" {
      if ($2 == "./" seed) { payload = $1; payloadCount++ }
      if ($2 == "./fex/aarch64-windows/libwow64fex.dll" && length($1) == 64 && $1 ~ /^[a-f0-9]+$/) wow = $1
      next
    }
    FILENAME == "MANIFEST" {
      if ($2 == seed) { bundled = $1; bundledCount++; next }
      if (/^(ntdll|macdrv|d3dx9|kernel32|fex|d9mt|mullion)_revision=(unknown|[0-9a-f]+)$/ || /^wine_eventcount=(yes|no)$/) {
        split($0, meta, "=")
        if (++seen[meta[1]] > 1 || length(meta[2]) > 40) failed = 1
        fields++
        print; next
      }
      name = $2; sub(/^.*\//, "", name)
      staged[name] = $1
      next
    }
    FILENAME != "-" {
      if ($2 == "./" seed) installedCount++
      expected[$2] = $1; next
    }
    {
      print
      if ($2 == seed) actual = $1
      path = ($2 ~ /\/system32\/d3d9.dll$/ ? "./d3d9.dll" : "./" $2)
      name = $2; sub(/^.*\//, "", name)
      if (name == "xtajit64.dll") name = "libarm64ecfex.dll"
      if ($1 != expected[path] || ((name == "VERSION" || name ~ /\.(dll|so)$/) && name != "compatdb.so" && $1 != staged[name])) {
        print "mismatch: " $2; failed = 1
      }
    }
    END {
      present = (actual != "")
      label = (game == "swtor.exe" ? "state_cache_seed=" : "dx12_pipeline_seed=")
      if (failed || bundledCount+0 != present || installedCount+0 != present || payloadCount+0 != present ||
          actual != bundled || actual != payload) failed = 1
      else print label (present ? "bundled:" substr(actual, 1, 12) : "none")
      # I ship the WOW64 DLL in the payload but leave the Mach9 WOW64 runtime alone.
      if (!wow || wow != staged["libwow64fex.dll"]) failed = 1
      else print wow "  payload/libwow64fex.dll"
      exit failed || fields != 8 || FNR != count
    }
  ' "$som/manifest-arm64.sha256" components.sha256 MANIFEST -
)
check_files >>"$tmp" || reject components

rotate_heat() {
  local i suffix f target
  for i in 4 3 2 1 0; do
    suffix=.$i
    if [ "$i" = 0 ]; then suffix=""; fi
    for f in "$logs"/heat-*.log"$suffix"; do
      [[ ${f##*/} =~ ^heat-(requests-)?[0-9]+\.log(\.[1-4])?$ ]] || continue
      [ -f "$f" ] && [ ! -L "$f" ] || continue
      if [ "$i" = 4 ]; then
        rm -f "$f" || return 1
      else
        target=${f%"$suffix"}.$((i + 1))
        [ ! -e "$target" ] && [ ! -L "$target" ] && mv "$f" "$target" || return 1
      fi
    done
  done
}

open_log() {
  local i f fresh
  [ "$tmp" != /dev/null ] && [ ! -L "$logs" ] || return 1
  for f in "$logs/wine.log" "$logs"/wine.log.{1,2,3,4}; do
    [ ! -L "$f" ] && { [ ! -e "$f" ] || [ -f "$f" ]; } || return 1
  done
  rotate_heat || return 1
  if [ -f "$logs/wine.log" ]; then
    for i in 3 2 1; do
      [ ! -f "$logs/wine.log.$i" ] || mv -f "$logs/wine.log.$i" "$logs/wine.log.$((i + 1))" || return 1
    done
    mv -f "$logs/wine.log" "$logs/wine.log.1" || return 1
  fi
  # I open the private file before publishing it so I never reopen wine.log through a link.
  fresh=$(mktemp "$logs/.wine.XXXXXX") || return 1
  if exec 3>>"$fresh" && mv -f "$fresh" "$logs/wine.log"; then
    exec </dev/null >&3 2>&1 3>&-
  else
    rm -f "$fresh"
    exec 3>&-
    return 1
  fi
}

# I reuse the verified hashes and lock for the session report.
header() {
  awk -v app="${SWTOR_APP_VERSION:-unknown}" -v game="$game" -v attempt="$attempt" \
      -v started="$(date '+%Y-%m-%d %H:%M:%S')" '
    /^mach9_version=/ { sub(/^mach9_version=/, ""); mach9 = $0 }
    /^state_cache_seed=/ { seed = $0 }
    /_revision=|^wine_eventcount=/ || $2 ~ /\.(dll|so)$/ { components = components "SWTOR on Mac component: " $0 "\n" }
    /_revision=/ {
      split($0, key, "_")
      split($0, value, "=")
      pin[key[1]] = substr(value[2], 1, 7)
    }
    $2 ~ /\/d3d9\.dll$/ { d9 = substr($1, 1, 12) }
    $2 ~ /\/d9mtmetal\.so$/ { bridge = substr($1, 1, 12) }
    $2 ~ /\/d3d12\.dll$/ { d12 = substr($1, 1, 12) }
    $2 ~ /\/winemetal\.so$/ { metal = substr($1, 1, 12) }
    END {
      printf "SWTOR on Mac %s: engine arm64 mach9-%s, d9mt %s, started %s\n", app, mach9, pin["d9mt"], started
      print "SWTOR on Mac attempt: " attempt
      print "SWTOR on Mac native fullscreen: " (ENVIRON["SWTOR_NATIVE_FULLSCREEN"] == "1" ? "on" : "off")
      if (game == "swtor_RC2.exe") {
        print "SWTOR on Mac DirectX 12: swtor_RC2.exe, driver mullion (dxgi=dxmt), Mullion " pin["mullion"]
        print "SWTOR on Mac driver files: d3d12.dll " d12 ", winemetal.so " metal
      } else print "SWTOR on Mac d9mt files: d3d9.dll " d9 ", d9mtmetal.so " bridge
      if (seed != "") print "SWTOR on Mac " seed
      if (ENVIRON["D9MT_OVERLAY"] != "") {
        split(ENVIRON["D9MT_OVERLAY_OFFSET"], offset, ",")
        printf "SWTOR on Mac overlay: %s at %s %+d,%+d\n", ENVIRON["D9MT_OVERLAY"], ENVIRON["D9MT_OVERLAY_POS"], offset[1], offset[2]
      }
      if (ENVIRON["WINE_HEAT_COUNT"] == "1") print "SWTOR on Mac heat: " game " WINE_HEAT_WAKE=eventcount"
      printf "%s", components
    }
  ' "$engine/VERSION" "$tmp"
  # I report the size applied at Play even if the saved preference has changed.
  local driver=$WINEPREFIX/mac-driver.reg line
  if [ -f "$driver" ] && [ ! -L "$driver" ]; then
    while IFS= read -r line; do
      case "$line" in
        '"CursorScale"="1.5"') echo 'SWTOR on Mac cursor size: 1.5x'; break ;;
        '"CursorScale"="2"') echo 'SWTOR on Mac cursor size: 2x'; break ;;
      esac
    done <"$driver"
  fi
}
header=$(header || true)
unset SWTOR_APP_VERSION
publish passed
if open_log; then
  printf '%s\n' "$header" || true
else
  unset WINE_HEAT_COUNT WINE_HEAT_LOG FEX_BLOCKMAP_DIR WINE_HEAT_PROF WINE_HEAT_PROF_RAW
  unset WINE_HEAT_EXE WINE_HEAT_PROF_GAME
  exec </dev/null >/dev/null 2>&1
fi
exec "$SWTOR_ENGINE/bin/wine" "$@"
