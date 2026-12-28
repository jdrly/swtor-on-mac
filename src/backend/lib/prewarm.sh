# shellcheck shell=bash
# shellcheck disable=SC2154 # I load renderer and vsync in settings.sh.
reset_prewarm() {
  replace "$SOM/prefix-prewarm-arm64"
  replace "$CACHE/d9mt/.prewarm-stamp"
  replace "$CACHE/d9mt/.prewarm-attempt"
}

# I reuse the engine hashes computed by components_match on this Play.
prewarm_key() {
  local build gpu inputs hashes
  if [ -n "$ROOT" ]; then
    build=${SWTOR_ON_MAC_TEST_BUILD:-}
    gpu=fixture
  else
    build=$(sw_vers -buildVersion) || return 1
    gpu=$(ioreg -r -c AGXAccelerator -d 1 | awk -F'"' '/"model" =/ {print $4}') || return 1
    if [ -z "$gpu" ]; then gpu=$(sysctl -n machdep.cpu.brand_string) || return 1; fi
  fi
  [ -n "$build" ] && [ -n "$gpu" ] || return 1
  inputs=$(stat -f '%z:%Fm' "$shaders" "$client") || return 1
  hashes=$(awk '
    FILENAME == ARGV[1] { bundled[$2]=$1; next }
    $2 == "./d9mt/d3d9.dll" { dll=$1 }
    $2 == "./wine.app/Contents/SharedSupport/wine/lib/wine/aarch64-unix/d9mtmetal.so" { so=$1 }
    $2 == "./d9mt/d9mt-prewarm.exe" { exe=$1 }
    $2 == "./d9mt/swtor-seed-common.d9mtstate" { seed=$1 }
    END {
      if (!dll || !so || !exe || dll != bundled["d9mt/aarch64-windows/d3d9.dll"] ||
          so != bundled["d9mt/aarch64-unix/d9mtmetal.so"] ||
          exe != bundled["d9mt/aarch64-windows/d9mt-prewarm.exe"] ||
          seed != bundled["d9mt/swtor-seed-common.d9mtstate"]) exit 1
      print dll,so,exe,(seed ? seed : "none")
    }' "$SOURCE/MANIFEST" "$WORK/hashes") || return 1
  printf '%s\n' "$build" "$gpu" "$inputs" "$hashes"
}

prewarm_output() {
  local line n total fraction seen=0
  local progress='^PROGRESS ([0-9]{1,9}) ([1-9][0-9]{0,8})$'
  local result='^RESULT total=[0-9]+ completed=[0-9]+ failed=[0-9]+ skipped=[0-9]+ unavailable=[0-9]+ archive=1 air=1$'
  while IFS= read -r line; do
    line=${line%$'\r'}
    if [[ $line =~ $progress ]]; then
      n=$((10#${BASH_REMATCH[1]})) total=${BASH_REMATCH[2]}
      [ "$n" -le "$total" ] || continue
      printf -v fraction '%d.%06d' "$((n / total))" "$((n % total * 1000000 / total))"
      proto_progress "$fraction" "Optimizing shaders ($n/$total)"
    elif [[ $line = RESULT* ]]; then
      if [ "$seen" = 0 ] && [[ $line =~ $result ]]; then seen=1; else seen=2; fi
    fi
  done
  [ "$seen" = 1 ]
}

prewarm() (
  local cache=$CACHE/d9mt helper=$SOM/prefix-prewarm-arm64 tool=$ENGINE/d9mt/d9mt-prewarm.exe
  local seed=$ENGINE/d9mt/swtor-seed-common.d9mtstate state=$cache/state/swtor.exe.d9mtstate
  local game="$H/Library/Application Support/com.broadsword.swtor/$NAME/game"
  local client=$game/swtor/retailclient/swtor.exe shaders=$game/swtor/retailclient/shaders/shaders.bin
  local stamp=$cache/.prewarm-stamp attempt=$cache/.prewarm-attempt key p free unsafe
  local supervisor=$BACKEND/../helpers/hold-launcher wine=$RUNTIME/bin/wine server=$RUNTIME/bin/wineserver
  [ "$renderer" = dx9 ] || return 0
  safe_path "$tool" >/dev/null
  [ -f "$tool" ] || return 0
  if [ -n "$ROOT" ]; then
    # In a sandbox I only run the fixture harness, never an engine binary.
    supervisor=$ROOT/mock-hold
    wine=$ROOT/mock-prewarm
    server=$ROOT/mock-server
    [ -x "$supervisor" ] && [ -x "$wine" ] && [ -x "$server" ] || return 0
  fi
  for p in "$client" "$shaders" "$seed" "$state" "$cache/air-cache.sqlite3" "$cache/pso" "$stamp" "$attempt"; do
    safe_path "$p" >/dev/null
  done
  [ -f "$client" ] && [ -f "$shaders" ] && { [ -f "$seed" ] || [ -f "$state" ]; } || return 0
  key=$(prewarm_key) || return 0
  if [ -f "$attempt" ] && [ "$(<"$attempt")" = "$key" ]; then return 0; fi
  if [ -f "$stamp" ] && [ "$(<"$stamp")" = "$key" ] &&
      [ -d "$cache/pso" ] && [ -f "$cache/air-cache.sqlite3" ]; then return 0; fi
  for p in "$ENGINE/d9mt/d3d9.dll" "$state.journal" "$cache"/air-cache.sqlite3{-wal,-shm,-journal} "$helper"; do
    safe_path "$p" >/dev/null
  done
  free=$(df -Pk "$SOM" | awk 'NR==2 {print $4}') || return 0
  [ "$free" -ge 524288 ] || return 0
  mkdir -p "$cache/state" "$cache/pso" "$helper" || return 0
  unsafe=$(find "$cache" ! -type d ! -type f -print) || return 0
  [ -z "$unsafe" ] || return 0
  for p in "$helper"/{system.reg,user.reg,userdef.reg,drive_c/windows/system32,dosdevices}; do
    safe_path "$p" >/dev/null
  done
  # I publish the attempt before spawning so even a killed supervisor cannot loop.
  printf '%s\n' "$key" >"$WORK/attempt" && mv -f "$WORK/attempt" "$attempt" || return 0
  rm -f "$stamp" || return 0
  cd "$helper" || return 0
  proto_step shaders active "Optimizing shaders..."
  local -a env_args=(HOME="$H" PATH=/usr/bin:/bin:/usr/sbin:/sbin WINEPREFIX="$helper" WINEDEBUG=-all
    'WINEDLLOVERRIDES=d3d9=n,b;winecoreaudio.drv=d' WINE_COMPATDB='exe=rundll32.exe;dll_overrides=mscoree='
    D9MT_APP_PROFILE=swtor D9MT_STATE_CACHE="$state" D9MT_STATE_CACHE_MAX=2048
    D9MT_AIR_CACHE="$cache/air-cache.sqlite3" D9MT_PSO_ARCHIVE_DIR="$cache/pso"
    "DXVK_CONFIG=d3d9.presentInterval=$vsync;d3d9.allowOutOfRangeVsDefs=True"
    SWTOR_PREWARM_SKIP="${SWTOR_PREWARM_SKIP:-}")
  if [ -f "$seed" ]; then env_args+=(D9MT_STATE_CACHE_SEED="$seed"); fi
  env -i "${env_args[@]}" "$supervisor" --prewarm "$RUNTIME" "$server" "$wine" "$tool" \
    --progress --input "$shaders" --input "$client" </dev/null | prewarm_output
  case "${PIPESTATUS[*]}" in
    "0 0") mv -f "$attempt" "$stamp" ;;
    "5 "*) rm -f "$attempt" ;;
  esac
  proto_step shaders "done" "Continuing to Play"
)
