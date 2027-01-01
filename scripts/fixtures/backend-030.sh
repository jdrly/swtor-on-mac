# shellcheck shell=bash
fx_030() {
  local expect=$1 rc=0
  shift
  HOME="$d/home" SWTOR_ON_MAC_ROOT="$d" SWTOR_ON_MAC_COMPONENT_SOURCE="$payload" \
    SWTOR_ON_MAC_TEST_MACOS_VERSION="$version" SWTOR_ON_MAC_SETTLE="$settle" \
    SWTOR_ON_MAC_TEST_FAULT="$fault" "$BASH" "$main" "$@" >"$out" || rc=$?
  if [ "$(head -1 "$out")" != "@protocol 1" ]; then
    bad "$*: missing protocol"
  elif [ "$expect" = ok ] && [ "$rc" = 0 ] && [ "$(tail -1 "$out")" = @done ] &&
       ! grep -q '^@error' "$out"; then
    ok "$*"
  elif [ "$expect" = fail ] && [ "$rc" != 0 ] && grep -q '^@error ' "$out" &&
       ! grep -Eq '^@(done|ready)' "$out"; then
    ok "${1%%[[:cntrl:]]*} refused without launch or completion"
  else
    bad "$1 exited $rc (expected $expect)"
    cat "$out"
  fi
}

fx_mac_driver() {
  local filter=""
  if [ "$4" != 1 ]; then filter=$'\n"CursorScaleFilter"="xbr"'; fi
  cat <<EOF
REGEDIT4

[HKEY_CURRENT_USER\Software\Wine\Mac Driver]
"RetinaMode"="$1"
"NativeFullscreen"="n"
"MonitorBelowHousing"="$2"
"PhysicalKeyboard"="$3"

[HKEY_CURRENT_USER\Software\Wine\AppDefaults\swtor.exe\Mac Driver]
"NativeFullscreen"="$2"
"RawMouseWhenCursorHidden"="y"
"PhysicalKeyboard"="$3"
"CursorScale"="$4"$filter

[HKEY_CURRENT_USER\Software\Wine\AppDefaults\swtor_RC2.exe\Mac Driver]
"NativeFullscreen"="$2"
"RawMouseWhenCursorHidden"="y"
"PhysicalKeyboard"="$3"
"CursorScale"="$4"$filter
EOF
}

fx_030_fit() {
  local users=$prefix/drive_c/users rel=AppData/Local/SWTOR/swtor/settings name=client_settings_DX12.ini
  local ini=$users/$USER/$rel/$name stale=$users/crossover/$rel/$name log="$d/home/Library/Logs/SWTOR on Mac/fit-window.log"
  local pair backup=$som/backup/$name state=$som/fit-dx12 link
  local panel=0,0,1512,982,0,65,1512,917,32,38 external=-2560,0,2560,1440,-2560,50,2560,1390,0,25,1.0
  local -x SWTOR_ON_MAC_TEST_SCREENS=0,0,1920,1080,0,50,1920,1030,0,25,2.0
  mkdir -p "${ini%/*}" "${stale%/*}"
  fx_030 ok prepare-play --skip-prewarm
  check "first Play waits for the game to create settings" test ! -e "$ini"
  echo '[Other]' >"$ini"
  fx_030 ok prepare-play
  check "no Renderer section stays intact" test "$(<"$ini")" = '[Other]'
  printf '%s\r\n' '[Renderer]' 'WindowX = 0' 'WindowY = 65' 'Width = 1512' 'Height = 917' \
    'NativeWidth = 1512' 'NativeHeight = 982' 'DX12_RenderWidth = 1512' 'DX12_RenderHeight = 917' \
    'Other = Écran' '[Private]' 'Width = SecretCanary' >"$ini"
  chmod 640 "$ini"
  cp "$ini" "$stale"
  ln "$ini" "$d/original.ini"
  fx_030 ok settings-set retina 1
  SWTOR_ON_MAC_TEST_SCREENS="" fx_030 ok prepare-play
  check "no screen leaves the file alone" test "$ini" -ef "$d/original.ini"
  fx_030 ok prepare-play --skip-prewarm
  printf '%s\r\n' '[Renderer]' 'WindowX = 0' 'WindowY = 100' 'Width = 3840' 'Height = 2060' \
    'NativeWidth = 3840' 'NativeHeight = 2160' 'DX12_RenderWidth = 3840' 'DX12_RenderHeight = 2060' \
    'Other = Écran' '[Private]' 'Width = SecretCanary' >"$d/retina.ini"
  check "Play fits only the active DX12 Renderer in backing pixels" cmp "$d/retina.ini" "$ini"
  check "the stale profile stays untouched" cmp "$d/original.ini" "$stale"
  check "I keep the original mode" test "$(stat -f %Lp "$ini")" = 640
  check "I remember the visible area" grep -Fxq '3840 2060 2060' "$state"
  check "private fit state" test "$(stat -f %Lp "$state")" = 600
  ln "$ini" "$d/fitted.ini"
  fx_030 ok prepare-play
  check "second Play keeps the same inode" test "$ini" -ef "$d/fitted.ini"
  check "already fitted" grep -q 'fitted already' "$log"
  if grep -Eq 'NativePlayer|SecretCanary|AppData' "$log" "$out"; then bad "fit leaked private data"; fi
  fx_030 ok settings-set retina 0
  fx_030 ok prepare-play
  sed 's/3840/1920/g;s/2060/1030/g;s/2160/1080/g;s/100/50/' "$d/retina.ini" >"$d/logical.ini"
  check "DX12 switches to points" cmp "$d/logical.ini" "$ini"
  fx_030 ok settings-set retina 1
  fx_030 ok prepare-play
  check "DX12 switches back to pixels" cmp "$d/retina.ini" "$ini"
  check "one original backup across toggles" cmp "$d/original.ini" "$backup"
  check "backup keeps its mode" test "$(stat -f %Lp "$backup")" = 640

  printf '[Renderer]\nWindowX = -2560\nWindowY = 50\nWidth = 2560\nHeight = 1390\nNativeWidth = 1\nDX12_RenderWidth = 1280\nDX12_RenderHeight = 720' >"$ini"
  fx_030 ok fit-window "$panel" "$external"
  check "1x secondary screen keeps a lower render size and no final newline" test "$(<"$ini")" = \
    $'[Renderer]\nWindowX = -2560\nWindowY = 50\nWidth = 2560\nHeight = 1390\nNativeWidth = 2560\nDX12_RenderWidth = 1280\nDX12_RenderHeight = 720'
  fx_030 ok fit-window "$panel"
  printf '[Renderer]\nWindowX = 0\nWindowY = 130\nWidth = 3024\nHeight = 1834\nNativeWidth = 3024\nDX12_RenderWidth = 1280\nDX12_RenderHeight = 720' >"$d/custom.ini"
  check "legacy Retina screen fits around custom rendering" cmp "$d/custom.ini" "$ini"
  printf '[Renderer]\nDX12_RenderWidth = 1920\nDX12_RenderHeight = 1030\n[Other]\nWidth = 2' >"$ini"
  fx_030 ok fit-window 0,0,1920,1080,0,50,1920,1030
  printf '[Renderer]\nDX12_RenderWidth = 3840\nDX12_RenderHeight = 2060\nWindowX = 0\nWindowY = 100\nWidth = 3840\nHeight = 2060\n[Other]\nWidth = 2' >"$d/added.ini"
  check "opposite scale is not custom, and missing keys stay inside Renderer" cmp "$d/added.ini" "$ini"

  local right=1512,0,1920,1080,1512,50,1920,1030,0,25,2
  sed 's/WindowX = 0/WindowX = 3024/' "$d/added.ini" >"$ini"
  fx_030 ok settings-set retina 0
  SWTOR_ON_MAC_TEST_SCREENS="$panel $right" fx_030 ok prepare-play
  check "the secondary display survives a change of scale" grep -Fxq 'WindowX = 1512' "$ini"
  fx_030 ok settings-set retina 1
  mv "${log%/*}" "$d/fit-logs"
  ln -s "$d/fit-logs" "${log%/*}"
  cp "$log" "$d/last-fit"
  fx_030 ok prepare-play
  check "fitting works without logs" cmp "$d/added.ini" "$ini"
  check "linked logs stay untouched" cmp "$log" "$d/last-fit"
  rm "${log%/*}"
  mv "$d/fit-logs" "${log%/*}"

  for link in "$ini" "$backup" "$state" "${ini%/*}"; do
    mv "$link" "$d/linked"
    ln -s "$d/linked" "$link"
    SWTOR_ON_MAC_TEST_SCREENS=$panel fx_030 ok prepare-play
    check "I refuse a linked ${link##*/}" test -L "$link"
    rm "$link"
    mv "$d/linked" "$link"
    check "unsafe fit leaves settings intact" cmp "$d/added.ini" "$ini"
  done
  mv "$users/$USER" "$users/Another Player"
  fx_030 ok fit-window "$panel"
  check "fallback prefers a native profile" grep -Fxq 'Width = 3024' "$users/Another Player/$rel/$name"
  rm -r "$users/Another Player"
  fx_030 ok fit-window "$panel"
  check "last resort fits crossover" grep -Fxq $'Width = 3024\r' "$stale"
  rm -r "$users/crossover"

  fx_030 ok settings-set renderer dx9
  fx_030 ok settings-set native_fullscreen 1
  ini=$users/$USER/$rel/client_settings.ini
  mkdir -p "${ini%/*}"
  printf '%s\n' '[renderer]' 'FullScreen = TRUE' 'D3DFullScreen = False' 'Width = 1512' 'Height = 982' 'NativeHeight = 982' >"$ini"
  printf '%s\n' '[Software\\Wine\\Mac Driver\\NativeFullscreenNotchInsets] 123' '"InsetCount"=dword:00000001' \
    '"InsetW0"=dword:000005e8' '"InsetH0"=dword:000003d6' '"InsetTopHalf0"=dword:00000047' >"$prefix/system.reg"
  fx_030 ok fit-window "$panel"
  check "DX9 uses the cached half-point notch" test "$(<"$ini")" = \
    $'[renderer]\nFullScreen = TRUE\nD3DFullScreen = False\nWidth = 3024\nHeight = 1893\nNativeHeight = 1964\nWindowX = 0\nWindowY = 0'
  rm "$prefix/system.reg"
  fx_030 ok settings-set retina 0
  fx_030 ok fit-window "$panel"
  check "DX9 uses visible top in points without the cache" grep -Fxq 'Height = 944' "$ini"
  fx_030 ok settings-set retina 1
  fx_030 ok fit-window "$panel"
  check "DX9 returns to backing pixels" grep -Fxq 'Height = 1888' "$ini"
  fx_030 ok settings-set native_fullscreen 0
  fx_030 ok fit-window "$panel"
  check "DX9 restores full height without native fullscreen" grep -Fxq 'Height = 1964' "$ini"
  fx_030 ok prepare-play
  check "DX9 recognizes a fitted size after disconnect" grep -Fxq 'Width = 3840' "$ini"
  for pair in 'true false 1280 720' 'false false 3840 2160' 'true true 3840 2160'; do
    set -- $pair
    printf '[Renderer]\nFullScreen = %s\nD3DFullScreen = %s\nWidth = %s\nHeight = %s\n' "$@" >"$ini"
    cp "$ini" "$d/unchanged.ini"
    fx_030 ok fit-window "$panel"
    check "DX9 leaves $pair alone" cmp "$d/unchanged.ini" "$ini"
  done
  rm -r "$users/${USER:?}"
  fx_030 ok settings-set renderer dx12
  fx_030 ok settings-set retina 0
}

fx_030_import() {
  # With the packaged layout and no component override, Play runs the import and waits for Wine.
  cp -R "$1/backend" "$1/prebuilt.lock" "$d/"
  mkdir "$d/helpers"
  cp "$payload/hold-launcher" "$d/helpers/"
  check "import helper locks backend directory" eval '"$d/helpers/hold-launcher" --lock-backend <"$som"'
  local main=$d/backend/main.sh payload="" fault=""
  local -x WINE_MAC_STEAM_OVERLAY=1 WINE_COMPATDB=old WINE_COMPATDB_FILE=old
  mkdir "$prefix/system.reg"
  fx_030 fail prepare-play
  check "reject directory as system.reg" grep -Fxq "@error Incomplete prefix" "$out"
  rmdir "$prefix/system.reg"
  ln -s .generation "$prefix/system.reg"
  fx_030 fail prepare-play
  check "reject symlink as system.reg" grep -Fxq "@error Unexpected symbolic link" "$out"
  rm "$prefix/system.reg"
  fault=regedit
  echo system >"$prefix/system.reg"
  printf '%s\n' '[Software\\Wine\\Mac Driver]' '"NativeFullscreen"="y"' '"MonitorBelowHousing"="y"' >"$prefix/user.reg"
  cp "$prefix/user.reg" "$d/legacy.reg"
  fx_030 fail prepare-play
  check "verification detects a silent import failure" grep -Fxq "@error Cannot apply Mac driver settings" "$out"
  check "silent import failure restores the registry" cmp "$d/legacy.reg" "$prefix/user.reg"
  fault=""
  fx_030 ok prepare-play
  check "Play repairs drift with an unchanged mac-driver.reg" grep -Fxq '"RetinaMode"="n"' "$prefix/user.reg"
  check "Play retires global fullscreen" test "$(grep -c '^"NativeFullscreen"="n"' "$prefix/user.reg")" = 3
  cp "$prefix/user.reg" "$d/off.reg"
  fault=regedit
  fx_030 ok prepare-play
  fault=""
  fx_030 ok settings-set cursor_size 1.5
  fx_030 ok settings-set native_fullscreen 1
  fx_030 ok prepare-play
  fx_mac_driver n y n 1.5 >"$d/on.reg"
  check "both clients use fullscreen with housing" cmp "$d/on.reg" "$prefix/mac-driver.reg"
  check "both clients imported" test "$(grep -c '^"NativeFullscreen"="y"' "$prefix/user.reg")" = 2
  check "both clients scale the cursor" test "$(grep -Fxc '"CursorScale"="1.5"' "$prefix/user.reg")" = 2
  check "both clients use xbr" test "$(grep -Fxc '"CursorScaleFilter"="xbr"' "$prefix/user.reg")" = 2
  fx_030 ok settings-set cursor_size 1
  fx_030 ok settings-set native_fullscreen 0
  fx_030 ok repair
  check "Repair turns fullscreen and housing back off" cmp "$d/off.reg" "$prefix/user.reg"
  fx_030 ok reset-prefix
  check "Reset imports the same driver settings after wineboot" cmp "$d/off.reg" "$prefix/user.reg"
  rm "$prefix/system.reg" "$prefix/user.reg"
}

fx_030_launch() {
  PATH="$d:$PATH" POWER=$1 HOME="$d/home" SWTOR_ON_MAC_TEST_FAULT="$fault" \
    FEX_BLOCKMAP_DIR=old WINE_HEAT_PROF=1 WINE_HEAT_PROF_RAW=1 WINE_HEAT_PROF_GAME=old \
    WINE_HEAT_WAKE=skip WINE_HEAT_EXE=old FEX_DISKCACHE=1 D9MT_SCENE_SCALE=old D9MT_PROFILE=old \
    MULLION_SHADER_CACHE_PATH=old MULLION_USE_DEFAULT_METAL_CACHE=old DXMT_CACHE_DIR=old D9MT_STATE_CACHE=old \
    D9MT_STATE_CACHE_SEED=/inherited \
    SWTOR_OVERLAY=old D9MT_OVERLAY=old D9MT_OVERLAY_POS=old D9MT_OVERLAY_OFFSET=old D9MT_OVERLAY_SCALE=old \
    DXVK_CONFIG=old DXVK_CONFIG_FILE=old DXVK_TEST=old SWTOR_VSYNC=0 \
    MULLION_CONFIG_FILE=old MULLION_CONFIG=old MULLION_LOG_LEVEL=old DXMT_TEST=old \
    "$BASH" "$wine/bin/wine-preloader" wine64 "$2" --session=SecretCanary >"$d/launch"
}

fx_030_reject() {
  rm -f "$receipt" "$d/home/pid"
  if fx_030_launch Battery "$1" || [ -e "$d/home/pid" ]; then
    bad "launched with $2"
  else
    check "receipt refused $2" grep -Fxq "verification=failed: $2" "$receipt"
  fi
}

fx_030_blockmap() {
  local fault="" logs=${receipt%/*} marker=$som/diag-blockmap
  check "ordinary DX9 scrubs profiling" grep -Fxq "unset:unset:unset:1:$logs:unset:unset" "$d/home/profile"
  touch "$marker"
  fx_030_launch Battery "$game"
  check "private block map" test "$(stat -f %Lp "$logs/blockmap")" = 700
  check "verified DX9 profiling targets GameThread" grep -Fxq "$logs/blockmap:1:1:1:$logs/blockmap:swtor.exe:GameThread" "$d/home/profile"
  for fault in FEX_BLOCKMAP_DIR WINE_HEAT_LOG missing-WINE_HEAT_PROF missing-WINE_HEAT_PROF_RAW missing-WINE_HEAT_COUNT \
      WINE_HEAT_EXE WINE_HEAT_PROF_GAME missing-WINE_HEAT_EXE missing-WINE_HEAT_PROF_GAME; do
    fx_030_reject "$game" blockmap
  done
  fault=""
  mv "$som/env-arm64" "$d/real-env"
  ln -s "$d/real-env" "$som/env-arm64"
  fx_030_reject "$game" blockmap
  rm "$som/env-arm64"
  mv "$d/real-env" "$som/env-arm64"
  mv "$logs/wine.log" "$d/last-wine"
  ln -s "$d/last-wine" "$logs/wine.log"
  fx_030_launch Battery "$game"
  check "failed log open disables all profiling" grep -Fxq unset:unset:unset:unset:unset:unset:unset "$d/home/profile"
  rm "$logs/wine.log"
  mv "$d/last-wine" "$logs/wine.log"
  fault=blockmap
  mv "$logs/blockmap" "$d/linked-map"
  ln -s "$d/linked-map" "$logs/blockmap"
  fx_030_reject "$game" blockmap
  rm "$logs/blockmap" "$marker"
  mv "$d/linked-map" "$logs/blockmap"
  for fault in blockmap WINE_HEAT_EXE WINE_HEAT_PROF_GAME; do fx_030_reject "$game" blockmap; done
  fault=WINE_HEAT_LOG
  fx_030_reject "$game" WINE_HEAT_LOG
  fault=""
  fx_030_launch Battery "$game"
}

fx_030_seed() {
  local seed=d9mt/swtor-seed-common.d9mtstate fault="" hash
  local staged=$som/engine-arm64/$seed log=${receipt%/*}/wine.log
  check "no seed inherited" grep -Fxq unset "$d/home/seed"
  check "no seed in receipt" grep -Fxq state_cache_seed=none "$receipt"
  check "no seed in header" grep -Fxq 'SWTOR on Mac state_cache_seed=none' "$log"
  fault=D9MT_STATE_CACHE_SEED
  fx_030_reject "$game" "$fault"
  fault=""
  echo fixture >"$payload/$seed"
  fx_030 fail repair
  check "unlisted seed refused" grep -Fxq '@error DX9 seed mismatch' "$out"
  "$BASH" scripts/stage-components.sh --after-signing "$payload"
  fx_030 ok repair
  hash=$(som_sha256_file "$payload/$seed")
  check "seed in bundle" grep -Fxq "$hash  $seed" "$payload/MANIFEST"
  check "seed in engine" grep -Fxq "$hash  ./$seed" "$som/manifest-arm64.sha256"
  fx_030_launch Battery "$game"
  check "only the installed seed" grep -Fxq "$staged" "$d/home/seed"
  check "verified seed in receipt" grep -Fxq "state_cache_seed=bundled:${hash:0:12}" "$receipt"
  check "verified seed in header" grep -Fxq "SWTOR on Mac state_cache_seed=bundled:${hash:0:12}" "$log"
  "$resources/session-report.sh" "$log" >"$d/report"
  check "verified seed in report" grep -Eq "^  +DX9 pipeline seed +bundled:${hash:0:12}$" "$d/report"
  for fault in D9MT_STATE_CACHE_SEED no-seed; do fx_030_reject "$game" D9MT_STATE_CACHE_SEED; done
  fault=""
  mv "$staged" "$d/original-seed"
  fx_030_reject "$game" components
  ln -s "$d/original-seed" "$staged"
  fx_030_reject "$game" D9MT_STATE_CACHE_SEED
  rm "$staged"
  echo changed >"$staged"
  fx_030_reject "$game" components
  cp "$som/manifest-arm64.sha256" "$d/inventory"
  sed "s|^.*  ./$seed$|$(som_sha256_file "$staged")  ./$seed|" "$d/inventory" >"$som/manifest-arm64.sha256"
  fx_030_reject "$game" components
  mv "$d/inventory" "$som/manifest-arm64.sha256"
  mv "$d/original-seed" "$staged"
  mv "${staged%/*}" "$d/linked"
  ln -s "$d/linked" "${staged%/*}"
  fx_030_reject "$game" D9MT_STATE_CACHE_SEED
  rm "${staged%/*}"
  mv "$d/linked" "${staged%/*}"
  fx_030_launch Battery "$game"
}

fx_030_dx12_seed() {
  local seed=mullion/swtor-dx12-seed.bin fault="" hash
  local staged=$som/engine-arm64/$seed
  check "uncapped without a DX12 seed" grep -Fxq dx12_pipeline_seed=none "$receipt"
  echo fixture12 >"$payload/$seed"
  fx_030 fail repair
  check "unlisted DX12 seed refused" grep -Fxq '@error DX12 seed mismatch' "$out"
  "$BASH" scripts/stage-components.sh --after-signing "$payload"
  fx_030 ok repair
  check "Repair adds the DX12 seed" cmp "$payload/$seed" "$staged"
  check "installed seed mode" test "$(stat -f %Lp "$staged")" = 644
  echo updated >"$payload/$seed"
  fx_030 fail repair
  check "stale DX12 hash refused" grep -Fxq '@error DX12 seed mismatch' "$out"
  "$BASH" scripts/stage-components.sh --after-signing "$payload"
  fx_030 ok repair
  hash=$(som_sha256_file "$payload/$seed")
  check "Repair updates the DX12 seed" grep -Fxq "$hash  ./$seed" "$som/manifest-arm64.sha256"
  fx_030 ok prepare-play
  printf 'd3d12.pipelineList = "Z:%s"\n' "$staged" >"$d/list"
  fx_030_launch Battery "$game"
  cat "$d/cap" "$d/list" >"$d/both"
  check "cap before quoted pipeline list" cmp "$d/both" "$config"
  check "verified DX12 seed with cap" grep -Fxq "dx12_pipeline_seed=bundled:${hash:0:12}" "$receipt"
  fx_030_launch AC "$game"
  check "uncapped session keeps only the list" cmp "$d/list" "$config"
  check "uncapped list exported" grep -Fxq "::Z:$config:debug" "$d/home/options"
  check "verified DX12 seed without cap" grep -Fxq "dx12_pipeline_seed=bundled:${hash:0:12}" "$receipt"
  check "receipt excludes the pipeline path" eval '! grep -Fq "$d" "$receipt"'
  for fault in missing-MULLION_CONFIG_FILE traverse-list extra-cap; do fx_030_reject "$game" MULLION_CONFIG_FILE; done
  fault=linked-list
  fx_030_reject "$game" dx12_pipeline_seed
  fault=""
  rm "$staged"
  fx_030_reject "$game" components
  echo damaged >"$staged"
  fx_030_reject "$game" components
  cp "$som/manifest-arm64.sha256" "$d/inventory"
  sed "s|^.*  ./$seed$|$(som_sha256_file "$staged")  ./$seed|" "$d/inventory" >"$som/manifest-arm64.sha256"
  fx_030_reject "$game" components
  mv "$d/inventory" "$som/manifest-arm64.sha256"
  mv "$staged.original" "$staged"
  rm "$payload/$seed"
  fx_030 fail repair
  check "missing DX12 seed refused" grep -Fxq '@error DX12 seed mismatch' "$out"
  "$BASH" scripts/stage-components.sh --after-signing "$payload"
  fx_030 ok repair
  check "Repair removes the DX12 seed" test ! -e "$staged"
  fx_030_launch AC "$game"
  check "no stale config after seed removal" test ! -e "$config"
}

fx_030_jit() {
  local pair key fault
  check "$1 passes all three FEX switches to Wine" grep -Fxq '1:1:1' "$d/home/jit"
  for pair in "${FX_GAME_JIT[@]}"; do
    check "$1 receipt records $pair" grep -Fxq "$pair" "$receipt"
  done
  for pair in "${FX_GAME_JIT[@]}"; do
    key=${pair%%=*}
    for fault in "$key" "missing-$key"; do fx_030_reject "$game" "$key"; done
  done
  fault=FEX_DISKCACHE
  fx_030_reject "$game" "$fault"
  fault=""
  fx_030_launch Battery "$game"
}

fx_030_receipt() {
  local receipt="$d/home/Library/Logs/SWTOR on Mac/launch-receipt.txt" config=$cache/mullion/session.conf
  local settings="$prefix/$user/$localdata/swtor/settings" system=$prefix/drive_c/windows/system32
  local lib=$som/engine-arm64/$file bridge=$som/engine-arm64/$file/dxgi/dxmt/aarch64-unix/winemetal.so
  local game="$bs/game/swtor.exe" hash fault=""
  mkdir -p "$settings"
  echo untouched >"$settings/client_settings_DX12.ini"
  ln "$settings/client_settings_DX12.ini" "$d/ini"
  fx_game_rules >"$d/rules"
  fx_030_launch Battery "$game"
  check "no launch arguments on stdout" test ! -s "$d/launch"
  check "overlay off with Metal HUD on" grep -Fxq ':::1' "$d/home/overlay"
  check "no overlay header by default" eval '! grep -q "^SWTOR on Mac overlay:" "${receipt%/*}/wine.log"'
  check "standard cursor omitted" eval '! grep -q "^SWTOR on Mac cursor size:" "${receipt%/*}/wine.log"'
  check "DX9 state cache verified" grep -Fxq state_cache=isolated "$receipt"
  fx_030_blockmap
  fx_030_seed
  check "local revision in receipt" grep -Fxq d9mt_revision=abcdef0123456789 "$receipt"
  check "kernel32 revision in receipt" grep -Fxq kernel32_revision=eda3ccf74705092b "$receipt"
  check "local revision in header" grep -Fq ', d9mt abcdef0,' "${receipt%/*}/wine.log"
  echo 'heat pid 123 exe swtor.exe mode count skip seconds 1.0 threads 1 eventcount' >"${receipt%/*}/heat-123.log"
  "$resources/session-report.sh" "${receipt%/*}/wine.log" >"$d/report"
  check "missing wake mode" grep -Fq 'WARNING: WINE_HEAT_WAKE=eventcount' "$d/report"
  echo 'heat pid 123 exe swtor.exe mode count skip eventcount seconds 1.0 threads 1' >"${receipt%/*}/heat-123.log"
  "$resources/session-report.sh" "${receipt%/*}/wine.log" >"$d/report"
  check "observed wake mode" grep -Fq 'Wake mode: eventcount' "$d/report"
  check "DX9 log" test -s "${receipt%/*}/wine.log"
  check "DX9 fallback forces VSync" grep -Fxq 'DXVK_CONFIG=d3d9.presentInterval=1;d3d9.allowOutOfRangeVsDefs=True' "$receipt"
  check "MetalFX 1 -> balanced D9MT_SCENE_SCALE=0.67" grep -Fxq D9MT_SCENE_SCALE=0.67 "$receipt"
  fault=missing-D9MT_SCENE_SCALE
  fx_030_reject "$game" D9MT_SCENE_SCALE
  fault=""
  sed '/^SWTOR_VSYNC=/d; s/^SWTOR_FPS_LIMIT=40$/SWTOR_FPS_LIMIT=45/; s/^SWTOR_METALFX=.*/SWTOR_METALFX=1/' "$som/env-arm64" >"$d/old-env"
  mv "$d/old-env" "$som/env-arm64"
  fx_030_launch Battery "$game"
  check "older env defaults to forced VSync" grep -Fxq 'DXVK_CONFIG=d3d9.presentInterval=1;d3d9.allowOutOfRangeVsDefs=True' "$receipt"
  sed -n '/^WINE_COMPATDB=/,/^WINEDLLOVERRIDES=/{ /^WINEDLLOVERRIDES=/d; s/^WINE_COMPATDB=//; p; }' "$receipt" >"$d/receipt-rules"
  check "receipt preserves the four literal rules" cmp "$d/rules" "$d/receipt-rules"
  check "receipt records the wake policy" grep -Fxq WINE_HEAT_WAKE=eventcount "$receipt"
  fx_030_jit DX9
  check "DX9 literal rules" cmp "$d/rules" "$d/home/rules"
  check "DX9 scale and cap, no inherited options" grep -Fxq '0.67:40::' "$d/home/options"
  check "receipt identifies the Wine process" grep -Fxq "wine_pid=$(cat "$d/home/pid")" "$receipt"
  check "legacy env enables balanced" grep -Fxq D9MT_SCENE_SCALE=0.67 "$receipt"
  hash=$(som_sha256_file prebuilt.lock)
  check "receipt identifies the staged lock" grep -Fxq "$hash  VERSION" "$receipt"
  hash=$(som_sha256_file "$bridge")
  check "receipt identifies the staged bridge" grep -Fxq "$hash  $file/dxgi/dxmt/aarch64-unix/winemetal.so" "$receipt"
  hash=$(som_sha256_file "$lib/aarch64-windows/kernel32.dll")
  check "receipt identifies the staged kernel32" grep -Fxq "$hash  $file/aarch64-windows/kernel32.dll" "$receipt"
  local pair choices="cursor_size=2 overlay=1 overlay_lines=fps,gpu,switches overlay_position=bottom-right overlay_x=-4096 overlay_y=4096"
  for pair in $choices; do fx_030 ok settings-set "${pair%%=*}" "${pair#*=}"; done
  fx_030 ok settings-get
  for pair in $choices; do check "read $pair" grep -Fxq "@kv ${pair%%=*} ${pair#*=}" "$out"; done
  for pair in quality=0.75 balanced=0.67 performance=0.50 off=unset; do
    fx_030 ok settings-set metalfx "${pair%%=*}"
    fx_030 ok prepare-play
    check "MetalFX exports ${pair%%=*}" grep -Fxq "SWTOR_METALFX=${pair%%=*}" "$som/env-arm64"
    fx_030_launch Battery "$game"
    check "MetalFX ${pair%%=*} D9MT_SCENE_SCALE=${pair#*=}" grep -Fxq "D9MT_SCENE_SCALE=${pair#*=}" "$receipt"
  done
  sed 's/^SWTOR_METALFX=.*/SWTOR_METALFX=0/' "$som/env-arm64" >"$d/old-env"
  mv "$d/old-env" "$som/env-arm64"
  fx_030_launch Battery "$game"
  check "legacy env disables MetalFX" grep -Fxq D9MT_SCENE_SCALE=unset "$receipt"
  fx_030 ok settings-set fps_limit 120
  fx_030 ok settings-set vsync 0
  fx_030 ok prepare-play
  fx_030_launch Battery "$game"
  check "Play writes the DX9 fallback overlay" grep -Fxq SWTOR_OVERLAY=fps,gpu,switches:bottom-right:-4096,4096 "$som/env-arm64"
  check "both overlays" grep -Fxq 'fps,gpu,switches:bottom-right:-4096,4096:1' "$d/home/overlay"
  check "receipt lines" grep -Fxq D9MT_OVERLAY=fps,gpu,switches "$receipt"
  check "receipt anchor" grep -Fxq D9MT_OVERLAY_POS=bottom-right "$receipt"
  check "receipt offsets" grep -Fxq D9MT_OVERLAY_OFFSET=-4096,4096 "$receipt"
  check "overlay header" grep -Fxq 'SWTOR on Mac overlay: fps,gpu,switches at bottom-right -4096,+4096' "${receipt%/*}/wine.log"
  "$resources/session-report.sh" "${receipt%/*}/wine.log" >"$d/report"
  check "report reads the overlay" grep -Eq '^  Overlay +fps,gpu,switches at bottom-right -4096,\+4096$' "$d/report"
  check "report reads the cursor size" grep -Eq '^  Cursor Size +2x$' "$d/report"
  for fault in DXVK_CONFIG D9MT_OVERLAY; do fx_030_reject "$game" "$fault"; done
  fault=""
  cp "$som/env-arm64" "$d/valid-env"
  for pair in fps,fps:center:0,0 cpu:invalid:0,0 fps:center:4097,0; do
    sed "s/^SWTOR_OVERLAY=.*/SWTOR_OVERLAY=$pair/" "$d/valid-env" >"$som/env-arm64"
    fx_030_reject "$game" D9MT_OVERLAY
  done
  mv "$d/valid-env" "$som/env-arm64"
  fx_030_launch Battery reg.exe
  check "helper gets no game FEX switches" grep -Fxq 'unset:unset:unset' "$d/home/jit"
  check "helper clears seed" grep -Fxq unset "$d/home/seed"
  check "helper clears overlay and HUD" grep -Fxq ':::' "$d/home/overlay"
  fx_030 ok settings-set metal_hud 0
  fx_030 ok prepare-play
  fx_030_launch Battery "$game"
  check "overlay without Metal HUD" grep -Fxq 'fps,gpu,switches:bottom-right:-4096,4096:0' "$d/home/overlay"
  check "DX9 forces VSync off" grep -Fxq 'DXVK_CONFIG=d3d9.presentInterval=0;d3d9.allowOutOfRangeVsDefs=True' "$receipt"
  check "DX9 cap at 120" grep -Fxq D9MT_FPS_CAP=120 "$receipt"
  fx_030_launch AC "$game"
  check "DX9 scale off on fallback, cap off on AC" grep -Fxq ':0::' "$d/home/options"
  touch "$bs/game/swtor_RC2.exe"
  fx_030 ok settings-set metalfx performance
  fx_030 ok prepare-play
  fx_030_launch Battery "$game"
  check "DX12 preserves MetalFX" grep -Fxq metalfx=performance "$conf"
  check "DX12 ignores MetalFX" grep -Fxq D9MT_SCENE_SCALE=unset "$receipt"
  check "DX12 clears overlay" grep -Fxq ':::0' "$d/home/overlay"
  check "DX12 clears seed" grep -Fxq unset "$d/home/seed"
  check "no overlay in DX12 header" eval '! grep -q "^SWTOR on Mac overlay:" "${receipt%/*}/wine.log"'
  check "DX12 isolated shader folder" test -d "$cache/mullion/swtor_RC2.exe"
  touch "$som/diag-blockmap"
  for fault in blockmap WINE_HEAT_EXE WINE_HEAT_PROF_GAME; do fx_030_reject "$game" blockmap; done
  rm "$som/diag-blockmap"
  fault=""
  fx_030_launch Battery "$game"
  fx_030_jit DX12
  check "DX12 literal rules" cmp "$d/rules" "$d/home/rules"
  check "DX12 config and debug level, no d9mt" grep -Fxq "::Z:$config:debug" "$d/home/options"
  echo 'd3d12.preferredMaxFrameRate = 120' >"$d/cap"
  check "capped without a DX12 seed" grep -Fxq dx12_pipeline_seed=none "$receipt"
  check "DX12 exact cap" cmp "$d/cap" "$config"
  check "private config" test "$(stat -f %Lp "$config")" = 600
  check "receipt names selected executable" grep -Fxq exe=swtor_RC2.exe "$receipt"
  check "receipt records config contents" grep -Fxq "MULLION_CONFIG_FILE=$(cat "$d/cap")" "$receipt"
  check "receipt excludes arguments and paths" eval '! grep -F -e SecretCanary -e "$d" "$receipt"'
  ln "$config" "$d/previous-cap"
  echo stale >"$config"
  fx_030_launch Battery "$game"
  check "config replaced atomically" grep -Fxq stale "$d/previous-cap"
  check "no stale config lines" cmp "$d/cap" "$config"
  fx_030_launch AC "$game"
  check "DX12 battery-only off on AC" test ! -e "$config"
  check "no config export on AC" grep -Fxq ':::debug' "$d/home/options"
  fx_030_dx12_seed
  fx_030 ok settings-set overlay 0
  fx_030 ok settings-set fps_limit 0
  fx_030 ok settings-set debug_logging 0
  fx_030 ok prepare-play
  fx_030_launch Battery "$game"
  check "disabled overlay omitted from env" eval '! grep -q "^SWTOR_OVERLAY=" "$som/env-arm64"'
  check "disabling preserves lines" grep -Fxq overlay_lines=fps,gpu,switches "$som/overlay-03.conf"
  check "uncapped without debug" grep -Fxq ':::' "$d/home/options"
  check "no uncapped config" test ! -e "$config"
  fx_030 ok settings-set vsync 1
  fx_030 ok prepare-play
  fx_030_launch AC "$game"
  echo 'd3d12.preferredMaxFrameRate = 144' >"$d/cap"
  check "DX12 automatic cap on AC" cmp "$d/cap" "$config"
  check "receipt verifies the display cap" grep -Fxq "MULLION_CONFIG_FILE=$(cat "$d/cap")" "$receipt"
  fault=extra-cap
  fx_030_reject "$game" MULLION_CONFIG_FILE
  fault=""
  fx_030 ok settings-set fps_limit 60
  fx_030 ok prepare-play
  fx_030_launch Battery "$game"
  echo 'd3d12.preferredMaxFrameRate = 60' >"$d/cap"
  check "explicit battery limit wins over display rate" cmp "$d/cap" "$config"
  fx_030_launch AC "$game"
  echo 'd3d12.preferredMaxFrameRate = 144' >"$d/cap"
  check "battery-only limit on AC respects VSync display cap" cmp "$d/cap" "$config"
  fx_030 ok settings-set vsync 0
  fx_030 ok prepare-play
  fx_030_launch Battery "$game"
  echo 'd3d12.preferredMaxFrameRate = 60' >"$d/cap"
  check "explicit battery limit applies with VSync off" cmp "$d/cap" "$config"
  fx_030_launch AC "$game"
  check "battery-only limit on AC is uncapped with VSync off" test ! -e "$config"
  fx_030 ok settings-set vsync 1
  fx_030 ok settings-set fps_limit 0
  fx_030 ok prepare-play
  rm "$bs/game/swtor_RC2.exe"
  fx_030_launch Battery "$game"
  check "DX9 fallback stays uncapped with VSync" grep -Fxq D9MT_FPS_CAP=0 "$receipt"
  touch "$bs/game/swtor_RC2.exe"
  fx_030_launch Battery "$game"
  check "automatic cap on battery" grep -Fxq 'd3d12.preferredMaxFrameRate = 144' "$config"
  fx_030 ok settings-set vsync 0
  fx_030 ok prepare-play
  fx_030_launch Battery "$game"
  check "turning VSync off clears the DX12 cap" test ! -e "$config"
  fx_030_launch AC "$game"
  check "DX12 uncapped on AC with VSync off and limit off" test ! -e "$config"
  check "DX12 settings untouched" test "$settings/client_settings_DX12.ini" -ef "$d/ini"
  check "DX12 settings content" grep -Fxq untouched "$d/ini"
  rm "$settings/client_settings_DX12.ini"
  rmdir "$settings" "${settings%/*}"

  echo native >"$system/d3dx9_43.dll"
  fx_030_reject "$game" 'native d3dx9_43.dll in system32'
  printf 'MZ%062dWine placeholder DLL\0' 0 >"$system/d3dx9_43.dll"
mkdir "$prefix/dosdevices"
  ln -s "$bs/game" "$prefix/dosdevices/d:"
  echo native >"$bs/game/D3DX9_43.DLL"
  fx_030_reject 'D:\swtor.exe' 'native d3dx9_43.dll in game'
  rm "$bs/game/D3DX9_43.DLL" "$system/d3dx9_43.dll" "$prefix/dosdevices/d:"
  rmdir "$prefix/dosdevices"
  local manifest=$som/engine-arm64/MANIFEST
  cp "$manifest" "$d/manifest"
  cp "$som/manifest-arm64.sha256" "$d/inventory"
  local lock=$som/engine-arm64/VERSION other=v0.9.0
  cp "$lock" "$d/lock"
  if grep -Fxq "mach9_version=$other" "$lock"; then other=v0.8.1; fi
  sed "s/^mach9_version=.*/mach9_version=$other/" "$d/lock" >"$lock"
  sed "s|^.*  ./VERSION$|$(som_sha256_file "$lock")  ./VERSION|" "$d/inventory" >"$som/manifest-arm64.sha256"
  fx_030_reject "$game" components
  check "launch rejects a different Mach9 pin" grep -Fxq 'mismatch: VERSION' "$receipt"
  mv "$d/lock" "$lock"
  hash=$(som_sha256_file "$bridge")
  sed "/d3d9.dll/s/^[0-9a-f]*/$hash/" "$d/manifest" >"$manifest"
  sed "s|^.*  ./MANIFEST$|$(som_sha256_file "$manifest")  ./MANIFEST|" "$d/inventory" >"$som/manifest-arm64.sha256"
  fx_030_reject "$game" components
  check "stale manifest named" grep -Fq 'mismatch: ../prefix-arm64/drive_c/windows/system32/d3d9.dll' "$receipt"
  mv "$d/manifest" "$manifest"
  mv "$d/inventory" "$som/manifest-arm64.sha256"
  mv "$bridge" "$d/bridge"
  cp "$lib/aarch64-unix/d9mtmetal.so" "$bridge"
  fx_030_reject "$game" components
  check "wrong bridge named" grep -Fq 'mismatch: ' "$receipt"
  mv "$d/bridge" "$bridge"
  mv "$lib/aarch64-windows/kernel32.dll" "$d/kernel32"
  echo tampered >"$lib/aarch64-windows/kernel32.dll"
  fx_030_reject "$game" components
  check "tampered kernel32 named" grep -Fq "mismatch: $file/aarch64-windows/kernel32.dll" "$receipt"
  mv "$d/kernel32" "$lib/aarch64-windows/kernel32.dll"
  for fault in heat modeset duplicate mono mullion gcmouse; do fx_030_reject "$game" WINE_COMPATDB; done
  for fault in d9mt overlay D9MT_STATE_CACHE_SEED; do fx_030_reject "$game" d9mt; done
  for fault in WINE_HEAT_WAKE WINE_COMPATDB_FILE WINE_MAC_STEAM_OVERLAY MULLION_SHADER_CACHE_PATH MULLION_USE_DEFAULT_METAL_CACHE; do
    fx_030_reject "$game" "$fault"
  done
  fault=""
  fx_030_logs
  rm "$bs/game/swtor_RC2.exe"
  fault=D9MT_STATE_CACHE
  fx_030_reject "$game" "$fault"
}

fx_030_diagnostic_settings() {
  local root=$2 som="$2/home/Library/Application Support/SWTOR on Mac" zip file
  mkdir -p "$som"
  printf '%s\n' renderer=dx9 fps_limit=45 mouse_look_speed=0.5 >"$root/settings-03.conf"
  printf '%s\n' overlay=1 overlay_lines=fps,gpu,switches overlay_position=bottom-right \
    overlay_x=-4096 overlay_y=4096 >"$root/overlay-03.conf"
  printf '%s\n' SWTOR_VSYNC=1 SWTOR_METALFX=quality SWTOR_OVERLAY=fps,gpu,switches:bottom-right:-4096,4096 >"$root/env-arm64"
  cp "$root"/*.conf "$root/env-arm64" "$som/"
  printf '%s\n' renderer=1 vsync=120 token=Canary >>"$som/settings-03.conf"
  printf '%s\n' overlay=2 overlay_lines=fps,fps overlay_lines=gpu,Canary overlay_position=center-center \
    overlay_x=4097 overlay_y=/Users/Canary >>"$som/overlay-03.conf"
  printf '%s\n' SWTOR_METALFX=Canary SWTOR_OVERLAY=fps,fps:center:0,0 SWTOR_OVERLAY=cpu:Canary:0,0 \
    SWTOR_OVERLAY=cpu:center:0,-4097 SWTOR_OVERLAY=gpu:center:1,2: SWTOR_OVERLAY=gpu:center:1,2:Canary >>"$som/env-arm64"
  zip=$(SWTOR_ON_MAC_ROOT="$root" "$BASH" "$1" "$root" 2>"$root/errors")
  for file in settings-03.conf overlay-03.conf env-arm64; do
    unzip -p "$zip" "*/$file" >"$root/export" 2>/dev/null || true
    check "Collect Logs keeps only valid $file settings" cmp -s "$root/$file" "$root/export"
  done
}

fx_030_logs() {
  local logs="$d/home/Library/Logs/SWTOR on Mac" i id
  rm -f "$logs"/wine.log*
  for i in 1 2 3 4 5 6; do
    fx_030_launch AC "$game"
    cp "$logs/wine.log" "$d/start.$i"
    touch "$logs/heat-$i.log" "$logs/heat-requests-$i.log"
  done
  check "old counters expire" eval '! compgen -G "$logs/heat-*1.log*"'
  check "counters follow wine.log" test -f "$logs/heat-2.log.4"
  check "requests follow wine.log" test -f "$logs/heat-requests-5.log.1"
  check "wine.log is the last start" cmp "$logs/wine.log" "$d/start.6"
  for i in 1 2 3 4; do check "wine.log.$i" cmp "$logs/wine.log.$i" "$d/start.$((6 - i))"; done
  check "five starts kept" test ! -e "$logs/wine.log.5"
  check "private log" test "$(stat -f %Lp "$logs/wine.log")" = 600
  check "stdout and stderr captured" test "$(tail -2 "$logs/wine.log")" = $'output\nerror'
  check "header" grep -Eq '^SWTOR on Mac [^ :]+: engine arm64 mach9-v[0-9.]+, d9mt [0-9a-f]{7}, started [0-9-]{10} [0-9:]{8}$' <(head -1 "$logs/wine.log")
  check "fullscreen setting in the log" grep -Fxq "SWTOR on Mac native fullscreen: off" "$logs/wine.log"
  check "DX12 header" grep -Eq '^SWTOR on Mac DirectX 12: swtor_RC2.exe, driver mullion \(dxgi=dxmt\), Mullion [0-9a-f]{7}$' "$logs/wine.log"
  check "hashes in header" grep -Eq '^SWTOR on Mac driver files: d3d12.dll [0-9a-f]{12}, winemetal.so [0-9a-f]{12}$' "$logs/wine.log"
  id=$(sed -n 's/^attempt=//p' "$receipt")
  "$resources/session-report.sh" "$logs/wine.log" >"$d/session"
  check "session report identifies the build" grep -Eq ' [0-9][^ ]* mach9-v[0-9.]+ d9mt [0-9a-f]{7}' "$d/session"
  check "DX12 driver without debug logging" grep -Fq '(driver mullion; no session header' "$d/session"
  check "session report identifies the attempt" grep -Fq "$id" "$d/session"
  check "attempt in log and receipt" grep -Fxq "SWTOR on Mac attempt: $id" "$logs/wine.log"
  check "no arguments logged" eval '! grep -rqF SecretCanary "$logs"'
  check "Windows user" grep -Fxq "$USER" "$d/home/user"
  fault=heat
  fx_030_reject "$game" WINE_COMPATDB
  fault=""
  check "a refused start keeps the logs" cmp "$logs/wine.log" "$d/start.6"
  mv "$logs/wine.log" "$d/last"
  echo target >"$d/target"
  ln -s "$d/target" "$logs/wine.log"
  rm -f "$d/home/pid"
  fx_030_launch AC "$game"
  check "a linked log never stops the game" test -s "$d/home/pid"
  check "link target untouched" grep -Fxq target "$d/target"
  check "link not rotated" test -L "$logs/wine.log"
  rm "$logs/wine.log"
  chmod 500 "$logs"
  rm -f "$d/home/pid"
  fx_030_launch AC "$game"
  chmod 700 "$logs"
  check "an unwritable log folder never stops the game" test -s "$d/home/pid"
}

fx_030_state_file() {  # <file> <entries> <byte>
  python3 -I -c 'import struct, sys
n = int(sys.argv[2])
open(sys.argv[1], "wb").write(b"D9MTSTC\0" + struct.pack("<4I", 1, 64, 384, n) + bytes(40) + sys.argv[3].encode() * (384 * n))' "$@"
}

fx_030_carry() {
  local old="$d/darwin-cache/d9mt/state" dev="$d/home/Library/Caches/d9mt/state" new="$cache/d9mt/state" n=swtor.exe.d9mtstate
  mkdir -p "$old" "$dev"
  fx_030_state_file "$old/$n" 1024 a
  echo journal >"$old/$n.journal"
  echo trips >"$old/$n.trips"
  echo marker >"$old/$n.prewarm"
  echo skip >"$old/$n.seedskip"
  fx_030_state_file "$dev/$n" 242 b
  cp -R "$old" "$d/old-state"
  rm -rf "$new" "$som/state-import-03"
  fx_030 ok prepare-play
  check "Play imports the 0.1.x pipelines, not the dev build's" cmp "$old/$n" "$new/$n"
  check "with their journal" cmp "$old/$n.journal" "$new/$n.journal"
  check "without the crash guard" test -z "$(find "$new" -name '*.trips' -o -name '*.prewarm' -o -name '*.seedskip')"
  check "source untouched" diff -r "$old" "$d/old-state"
  echo newer >"$new/$n"
  fx_030 ok prepare-play
  fx_030 ok repair
  check "newer pipelines never replaced" grep -Fxq newer "$new/$n"
  rm "$new/$n"
  fx_030 ok repair
  check "a journal alone blocks the import" test ! -e "$new/$n"
  rm "$new/$n.journal"
  fx_030 ok prepare-play
  check "Play never imports twice" test ! -e "$new/$n"
  fx_030 ok repair
  check "Repair imports again when the cache is gone" cmp "$old/$n" "$new/$n"
  rm -r "$new"
  echo x >>"$old/$n"
  fx_030 ok repair
  check "a damaged file falls back to the dev build's" cmp "$dev/$n" "$new/$n"
  rm -r "$new"
  rm "$dev/$n"
  ln -s "$d/old-state/$n" "$dev/$n"
  fx_030 ok repair
  check "a linked source is never imported" test ! -e "$new/$n"
  rm "$dev/$n"
  cp "$d/old-state/$n" "$dev/$n"
  printf x | dd of="$dev/$n" bs=1 seek=7 conv=notrunc 2>/dev/null
  fx_030 ok repair
  check "the eighth magic byte must be NUL" test ! -e "$new/$n"
  mkdir -p "$new"
  ln -s "$d/old-state/$n" "$new/$n"
  fx_030 fail repair
  check "linked target refused" test -L "$new/$n"
  rm "$new/$n"
  rm -r "$old" "$dev"
}

fx_030_cache() {
  local root=$1 name sig rc
  name=onmac-kit-$(sed -n 's/^KIT_VERSION=//p' kit.lock)
  mkdir -p "$root/scripts" "$root/$name/Resources/Fonts"
  cp scripts/cache-env.sh "$root/scripts/"
  touch "$root/$name"/{standalone-base-sources.list,launcher-sources.list,LICENSE,Resources/Fonts/BarlowCondensed-Bold.ttf}
  (cd "$root/$name" && fx_manifest LICENSE >MANIFEST.sha256)
  tar -cJf "$root/$name.tar.xz" -C "$root" "$name"
  sed "s/^KIT_SHA256=.*/KIT_SHA256=$(som_sha256_file "$root/$name.tar.xz")/" kit.lock >"$root/kit.lock"

  for sig in empty zero INT TERM success; do
    rc=0
    # The parallel fixture runner backgrounds each group, so I reset its inherited SIGINT ignore.
    python3 -I -c 'import os, signal, sys
signal.signal(signal.SIGINT, signal.SIG_DFL)
signal.alarm(12)
os.execv(sys.argv[1], sys.argv[1:])' "$BASH" -eu -s "$root" "$name" "$sig" <<'CACHE' || rc=$?
root=$1 name=$2 sig=$3
export SWTOR_ON_MAC_CACHE_DIR="$root/$sig" SWTOR_ON_MAC_LOCK_TIMEOUT=0 SWTOR_ON_MAC_KIT_DIR=""
cache=$SWTOR_ON_MAC_CACHE_DIR
kit_lock="$cache/locks/$name.lock"
. "$root/scripts/cache-env.sh"
if [ "$sig" = zero ]; then
  mkdir -p "$kit_lock"
  : >"$kit_lock/pid"
  if som_cache_lock "$name" 0 2>"$cache/error"; then exit 70; fi
  grep -q "Timed out" "$cache/error"
  som_cache_lock "$name" 10
  som_cache_unlock "$name"
  [ ! -e "$kit_lock" ]
  exit 0
fi
if [ "$sig" = empty ]; then
  som_cache_lock "$name"
  som_cache_unlock "$name"
  mkdir "$kit_lock"
  som_cache_unlock "$name"
  [ -d "$kit_lock" ]
  exit
fi
trap 'echo caller >>"$cache/traps"' EXIT
trap 'exit 77' INT TERM
trap -p EXIT INT TERM >"$root/before"
curl() {
  while [ $# -gt 0 ]; do
    case "$1" in
      -o) cp "$root/$name.tar.xz" "$2"; return 0 ;;
    esac
    shift
  done
  return 1
}
if [ "$sig" = success ]; then
  som_ensure_kit >"$root/path"
  [ "$(cat "$root/path")" = "$cache/kit/$name" ]
  som_ensure_kit >/dev/null
else
  rm() {
    case "$2" in *.part.*) echo part >>"$cache/removed" ;; "$kit_lock") echo lock >>"$cache/removed" ;; esac
    command rm "$@"
  }
  tar() {
    [ -d "$4" ] && [ -f "$kit_lock/pid" ] || exit 78
    (som_cache_unlock "$name")
    [ -f "$kit_lock/pid" ] || exit 79
    /bin/sh -c 'test "$(cat "$1/pid")" = "$PPID" && kill -"$2" "$PPID"' sh "$kit_lock" "$sig"
    return 1
  }
  rc=0
  som_ensure_kit >/dev/null || rc=$?
  case "$sig:$rc" in INT:130|TERM:143) ;; *) exit 80 ;; esac
  [ "$(cat "$cache/removed")" = $'part\nlock' ]
  [ ! -e "$kit_lock" ]
  som_cache_lock "$name"
  som_cache_unlock "$name"
fi
trap -p EXIT INT TERM >"$root/after"
cmp "$root/before" "$root/after"
[ -z "$(find "$cache" -name '*.lock' -o -name '*.part.*')" ]
CACHE
    if [ "$rc" = 0 ] && { [ "$sig" = empty ] || [ "$sig" = zero ] || [ "$(cat "$root/$sig/traps")" = caller ]; }; then
      ok "cache lock: $sig"
    else
      bad "cache lock: $sig (exit $rc)"
    fi
  done
}

fx_030_fetch_resume() {
  local root=$1 resources=$2 archive="$1/mach9-fixture.tar.xz" sha port pid rc=0
  local mock_root="$1/mock-install" mock_app="$1/mock-install/app" mock_home="$1/mock-install/home"
  local mock_bs="$1/mock-install/home/Library/Application Support/com.broadsword.swtor/Star Wars - The Old Republic"
  local mock_bin="$1/mock-install/bin" mock_out="$1/mock-install/out"
  local mach9_tar="$1/mock-install/mach9.tar.xz" mach9_sha b
  mkdir -p "$root/data/wine/wine.app/Contents/SharedSupport/wine/bin" \
    "$root/data/wine/wine.app/Contents/SharedSupport/wine/lib/wine/aarch64-unix" \
    "$root/data/wine/wine.app/Contents/SharedSupport/wine/lib/wine/aarch64-windows" \
    "$root/data/wine/wine.app/Contents/SharedSupport/wine/lib/wine/dxgi/dxmt/aarch64-unix" \
    "$root/data/wine/wine.app/Contents/SharedSupport/wine/lib/wine/dxgi/dxmt/aarch64-windows"
  python3 -I - "$root/data/wine/wine.app/payload.bin" <<'PY'
import sys
# Deterministic non-trivial content (~200 KB) so partial resume and byte progress are real.
data = bytes((i * 131 + 17) & 0xff for i in range(200 * 1024))
open(sys.argv[1], "wb").write(data)
PY
  tar -cJf "$archive" -C "$root/data" wine/wine.app
  sha=$(som_sha256_file "$archive")

  python3 -I - "$archive" "$root/server.port" "$root/server.log" <<'PY' &
import http.server, os, socketserver, sys, time

archive_path, port_file, log_file = sys.argv[1], sys.argv[2], sys.argv[3]
payload = open(archive_path, "rb").read()
total = len(payload)
state = {"drop_once": 0, "persist": 0}

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def record(self, msg):
        with open(log_file, "a") as f:
            f.write(msg + "\n")

    def do_GET(self):
        rng = self.headers.get("Range")
        self.record(f"GET {self.path} Range={rng or 'none'}")
        start = 0
        if rng and rng.startswith("bytes="):
            spec = rng[6:].split("-", 1)[0]
            if spec.isdigit():
                start = int(spec)
        if self.path == "/drop-once.tar.xz":
            state["drop_once"] += 1
            if state["drop_once"] == 1:
                half = total // 2
                self.send_response(200)
                self.send_header("Content-Length", str(total))
                self.end_headers()
                self.wfile.write(payload[:half])
                self.wfile.flush()
                return
            if start > 0 and start < total:
                self.send_response(206)
                self.send_header("Content-Range", f"bytes {start}-{total - 1}/{total}")
                self.send_header("Content-Length", str(total - start))
                self.end_headers()
                self.wfile.write(payload[start:])
                return
            self.send_response(200)
            self.send_header("Content-Length", str(total))
            self.end_headers()
            self.wfile.write(payload)
            return
        if self.path == "/persist.tar.xz":
            state["persist"] += 1
            if state["persist"] == 1:
                cut = total // 3
                self.send_response(200)
                self.send_header("Content-Length", str(total))
                self.end_headers()
                self.wfile.write(payload[:cut])
                self.wfile.flush()
                return
            if start > 0 and start < total:
                self.send_response(206)
                self.send_header("Content-Range", f"bytes {start}-{total - 1}/{total}")
                self.send_header("Content-Length", str(total - start))
                self.end_headers()
                self.wfile.write(payload[start:])
                return
            self.send_response(200)
            self.send_header("Content-Length", str(total))
            self.end_headers()
            self.wfile.write(payload)
            return
        if self.path == "/stall.tar.xz":
            self.send_response(200)
            self.send_header("Content-Length", str(total))
            self.end_headers()
            self.wfile.write(payload[:16])
            self.wfile.flush()
            time.sleep(2.5)
            return
        if self.path == "/bad-hash.tar.xz":
            bad = b"\xfd7zXZ\x00" + b"corrupt-data" * 32
            self.send_response(200)
            self.send_header("Content-Length", str(len(bad)))
            self.end_headers()
            self.wfile.write(bad)
            return
        if self.path == "/range-416.tar.xz":
            if rng:
                self.send_response(416)
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            self.send_response(200)
            self.send_header("Content-Length", str(total))
            self.end_headers()
            self.wfile.write(payload)
            return
        if self.path == "/clean.tar.xz":
            self.send_response(200)
            self.send_header("Content-Length", str(total))
            self.end_headers()
            self.wfile.write(payload)
            return
        self.send_response(404)
        self.send_header("Content-Length", "0")
        self.end_headers()

class ReuseServer(socketserver.TCPServer):
    allow_reuse_address = True

with ReuseServer(("127.0.0.1", 0), Handler) as srv:
    open(port_file, "w").write(str(srv.server_address[1]))
    srv.serve_forever()
PY
  pid=$!
  local i=0
  while [ ! -s "$root/server.port" ] && [ "$i" -lt 100 ]; do sleep 0.05; i=$((i + 1)); done
  port=$(cat "$root/server.port" 2>/dev/null || true)
  if [ -z "$port" ]; then
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    bad "fetch resume: test HTTP server did not start"
    return
  fi

  (
    export SWTOR_ON_MAC_CACHE_DIR="$root/cache-1"
    export SWTOR_ON_MAC_FETCH_PROTOCOL=1
    export SWTOR_ON_MAC_FETCH_RETRY_DELAY=0
    export SWTOR_ON_MAC_FETCH_ERROR="$root/err-1"
    . scripts/cache-env.sh
    som_fetch_verified "http://127.0.0.1:$port/drop-once.tar.xz" "$sha" >"$root/path-1" 2>"$root/proto-1"
  ) || rc=$?
  check "interrupted download resumes and completes" eval '[ "$rc" = 0 ] && cmp -s "$archive" "$(cat "$root/path-1")"'
  check "resume sent Range header on retry" grep -Eq '^GET /drop-once\.tar\.xz Range=bytes=[1-9][0-9]*-$' "$root/server.log"
  check "fetch protocol emitted download progress" grep -Eq '^@fetch progress [1-9][0-9]* [1-9][0-9]*$' "$root/proto-1"
  check "fetch protocol emitted verify and extract phases" eval 'grep -Fxq "@fetch phase verifying" "$root/proto-1" && grep -Fxq "@fetch phase extracting" "$root/proto-1"'

  rc=0
  (
    export SWTOR_ON_MAC_CACHE_DIR="$root/cache-2"
    export SWTOR_ON_MAC_FETCH_PROTOCOL=1
    export SWTOR_ON_MAC_FETCH_TRIES=1
    export SWTOR_ON_MAC_FETCH_RETRY_DELAY=0
    export SWTOR_ON_MAC_FETCH_ERROR="$root/err-2"
    . scripts/cache-env.sh
    som_fetch_verified "http://127.0.0.1:$port/persist.tar.xz" "$sha" >"$root/path-2" 2>"$root/proto-2"
  ) || rc=$?
  check "first run fails cleanly and keeps SHA-keyed partial" eval '[ "$rc" != 0 ] && [ -s "$root/cache-2/downloads/$sha/persist.tar.xz.$sha.part" ]'
  check "network drop reports specific player-safe reason" grep -Fxq "Download interrupted by network error" "$root/err-2"
  rc=0
  (
    export SWTOR_ON_MAC_CACHE_DIR="$root/cache-2"
    export SWTOR_ON_MAC_FETCH_PROTOCOL=1
    export SWTOR_ON_MAC_FETCH_TRIES=2
    export SWTOR_ON_MAC_FETCH_RETRY_DELAY=0
    export SWTOR_ON_MAC_FETCH_ERROR="$root/err-2b"
    . scripts/cache-env.sh
    som_fetch_verified "http://127.0.0.1:$port/persist.tar.xz" "$sha" >"$root/path-2b" 2>"$root/proto-2b"
  ) || rc=$?
  check "second run resumes persistent partial" eval '[ "$rc" = 0 ] && cmp -s "$archive" "$(cat "$root/path-2b")" && [ ! -e "$root/cache-2/downloads/$sha/persist.tar.xz.$sha.part" ]'
  check "second run sent Range header" grep -Eq '^GET /persist\.tar\.xz Range=bytes=[1-9][0-9]*-$' "$root/server.log"

  rc=0
  (
    export SWTOR_ON_MAC_CACHE_DIR="$root/cache-3"
    export SWTOR_ON_MAC_FETCH_PROTOCOL=1
    export SWTOR_ON_MAC_FETCH_TRIES=1
    export SWTOR_ON_MAC_FETCH_SPEED_TIME=1
    export SWTOR_ON_MAC_FETCH_SPEED_LIMIT=1024
    export SWTOR_ON_MAC_FETCH_RETRY_DELAY=0
    export SWTOR_ON_MAC_FETCH_ERROR="$root/err-3"
    . scripts/cache-env.sh
    som_fetch_verified "http://127.0.0.1:$port/stall.tar.xz" "$sha" >"$root/path-3" 2>"$root/proto-3"
  ) || rc=$?
  check "stalled download aborts with specific reason" eval '[ "$rc" != 0 ] && grep -Fxq "Download stalled (connection too slow)" "$root/err-3"'
  check "stalled download keeps partial for resume" test -s "$root/cache-3/downloads/$sha/stall.tar.xz.$sha.part"

  mkdir -p "$root/cache-4/downloads/$sha"
  printf '<html>captive portal</html>' >"$root/cache-4/downloads/$sha/clean.tar.xz.$sha.part"
  rc=0
  (
    export SWTOR_ON_MAC_CACHE_DIR="$root/cache-4"
    export SWTOR_ON_MAC_FETCH_PROTOCOL=1
    export SWTOR_ON_MAC_FETCH_RETRY_DELAY=0
    . scripts/cache-env.sh
    som_fetch_verified "http://127.0.0.1:$port/clean.tar.xz" "$sha" >"$root/path-4" 2>"$root/proto-4"
  ) || rc=$?
  check "non-XZ partial discarded and downloaded cleanly" eval '[ "$rc" = 0 ] && cmp -s "$archive" "$(cat "$root/path-4")"'

  mkdir -p "$root/cache-4b/downloads/$sha"
  cp "$archive" "$root/cache-4b/downloads/$sha/range-416.tar.xz.$sha.part"
  printf 'extra' >>"$root/cache-4b/downloads/$sha/range-416.tar.xz.$sha.part"
  rc=0
  (
    export SWTOR_ON_MAC_CACHE_DIR="$root/cache-4b"
    export SWTOR_ON_MAC_FETCH_PROTOCOL=1
    export SWTOR_ON_MAC_FETCH_RETRY_DELAY=0
    . scripts/cache-env.sh
    som_fetch_verified "http://127.0.0.1:$port/range-416.tar.xz" "$sha" >"$root/path-4b" 2>"$root/proto-4b"
  ) || rc=$?
  check "HTTP 416 range error resets partial and downloads cleanly" eval '[ "$rc" = 0 ] && cmp -s "$archive" "$(cat "$root/path-4b")"'

  rc=0
  (
    export SWTOR_ON_MAC_CACHE_DIR="$root/cache-5"
    export SWTOR_ON_MAC_FETCH_PROTOCOL=1
    export SWTOR_ON_MAC_FETCH_TRIES=1
    export SWTOR_ON_MAC_FETCH_RETRY_DELAY=0
    export SWTOR_ON_MAC_FETCH_ERROR="$root/err-5"
    . scripts/cache-env.sh
    som_fetch_verified "http://127.0.0.1:$port/bad-hash.tar.xz" "$sha" >"$root/path-5" 2>"$root/proto-5"
  ) || rc=$?
  check "checksum mismatch fails with specific reason and removes partial" eval '[ "$rc" != 0 ] && grep -Fxq "Download verification failed (checksum mismatch)" "$root/err-5" && grep -q "SHA-256 mismatch" "$root/proto-5" && [ ! -e "$root/cache-5/downloads/$sha/bad-hash.tar.xz.$sha.part" ]'

  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true

  mkdir -p "$mock_app/Contents/Resources" "$mock_root/Applications/Star Wars - The Old Republic.app/Contents/MacOS" \
    "$mock_bs/swtor-precompiled/Libraries/Wine/bin" "$mock_bs/game" "$mock_bin"
  cp -R "$resources/backend" "$resources/scripts" "$resources/prebuilt.lock" "$mock_app/Contents/Resources/"
  mkdir -p "$mock_app/Contents/Resources/helpers"
  fx_hold "$mock_app/Contents/Resources/helpers/hold-launcher"
  check "fetch-resume synthetic app helper locks backend directory" eval '"$mock_app/Contents/Resources/helpers/hold-launcher" --lock-backend <"$mock_app/Contents/Resources"'
  scripts/stage-components.sh --standin "$mock_root/standin"
  rm "$mock_root/standin/STANDIN"
  echo ' eventcount' >>"$mock_root/standin/wine/ntdll/ntdll.so"
  cat >"$root/data/wine/wine.app/Contents/SharedSupport/wine/bin/wine" <<'MOCKWINE'
#!/bin/bash
if [ "$1" = wineboot ]; then
  echo system >"$WINEPREFIX/system.reg"
  echo empty >"$WINEPREFIX/pending"
else
  sed 's/^\[HKEY_CURRENT_USER\\/[/; s/\\/\\\\/g; s/\]$/] 1700000000/' >"$WINEPREFIX/pending"
fi
MOCKWINE
  printf '#!/bin/bash\n[ "$1" = -w ] && mv "$WINEPREFIX/pending" "$WINEPREFIX/user.reg"\n' >"$root/data/wine/wine.app/Contents/SharedSupport/wine/bin/wineserver"
  chmod +x "$root/data/wine/wine.app/Contents/SharedSupport/wine/bin/"*
  tar -cJf "$mach9_tar" -C "$root/data" wine/wine.app
  mach9_sha=$(som_sha256_file "$mach9_tar")
  sed -e "s/^mach9_sha256=.*/mach9_sha256=$mach9_sha/" -e 's|^mach9_url=.*|mach9_url=https://github.com/fixture/mach9.tar.xz|' \
    "$mock_app/Contents/Resources/prebuilt.lock" >"$mock_root/prebuilt.lock"
  mv "$mock_root/prebuilt.lock" "$mock_app/Contents/Resources/prebuilt.lock"
  cp "$mock_app/Contents/Resources/prebuilt.lock" "$mock_root/standin/VERSION"
  local mach9_ver expected_eng sub
  mach9_ver=$(sed -n 's/^mach9_version=//p' "$mock_app/Contents/Resources/prebuilt.lock")
  expected_eng="engine: Mach9 $mach9_ver (mach9.tar.xz, sha256 $mach9_sha)"
  for sub in wine/ntdll wine/macdrv wine/d3dx9 wine/kernel32 fex; do echo "$expected_eng" >"$mock_root/standin/$sub/VERSION"; done
  SWTOR_ON_MAC_DX12_SEED="" SWTOR_ON_MAC_COMPONENTS_DIR="$mock_root/standin" \
    scripts/stage-components.sh --bundle "$mock_app/Contents/Resources/components-arm64"
  echo '<plist version="1.0"><dict><key>CFBundleExecutable</key><string>launcher</string></dict></plist>' \
    >"$mock_root/Applications/Star Wars - The Old Republic.app/Contents/Info.plist"
  sandbox_launcher "$mock_root/Applications/Star Wars - The Old Republic.app/Contents/MacOS/launcher"
  printf '\317\372\355\376\014\000\000\001\000\000\000\000\002\000\000\000' >"$mock_root/macho"
  for b in wine64 wine-preloader wine64-preloader; do
    install -m 755 "$mock_root/macho" "$mock_bs/swtor-precompiled/Libraries/Wine/bin/$b"
    echo "$b" >>"$mock_bs/swtor-precompiled/Libraries/Wine/bin/$b"
  done
  cat >"$mock_bin/curl" <<'MOCK'
#!/bin/bash
out="" hdr=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out=$2; shift 2 ;;
    -D) hdr=$2; shift 2 ;;
    *) shift ;;
  esac
done
if [ "${MOCK_CURL_MODE:-ok}" = stall ]; then
  echo "curl: (28) Operation too slow. Less than 1024 bytes/sec transferred the last 30 seconds" >&2
  exit 28
fi
if [ "${MOCK_CURL_MODE:-ok}" = badhash ]; then
  printf 'HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\n' >"$hdr"
  printf 'wrongbytes' >"$out"
  printf '200'
  exit 0
fi
size=$(wc -c <"$MOCK_MACH9_TAR" | tr -d ' ')
printf 'HTTP/1.1 200 OK\r\nContent-Length: %s\r\n\r\n' "$size" >"$hdr"
cp "$MOCK_MACH9_TAR" "$out"
printf '200'
MOCK
  chmod +x "$mock_bin/curl"

  rc=0
  PATH="$mock_bin:$PATH" MOCK_CURL_MODE=stall MOCK_MACH9_TAR="$mach9_tar" \
    HOME="$mock_home" SWTOR_ON_MAC_ROOT="$mock_root" SWTOR_ON_MAC_TEST_MACOS_VERSION=27.0 \
    SWTOR_ON_MAC_SETTLE=0 SWTOR_ON_MAC_FETCH_TRIES=1 SWTOR_ON_MAC_FETCH_RETRY_DELAY=0 \
    "$BASH" "$mock_app/Contents/Resources/backend/main.sh" install >"$mock_out" || rc=$?
  check "install surfaces stalled download error" eval '[ "$rc" != 0 ] && grep -Fxq "@error Download stalled (connection too slow)" "$mock_out"'

  rc=0
  PATH="$mock_bin:$PATH" MOCK_CURL_MODE=badhash MOCK_MACH9_TAR="$mach9_tar" \
    HOME="$mock_home" SWTOR_ON_MAC_ROOT="$mock_root" SWTOR_ON_MAC_TEST_MACOS_VERSION=27.0 \
    SWTOR_ON_MAC_SETTLE=0 SWTOR_ON_MAC_FETCH_TRIES=1 SWTOR_ON_MAC_FETCH_RETRY_DELAY=0 \
    "$BASH" "$mock_app/Contents/Resources/backend/main.sh" install >"$mock_out" || rc=$?
  check "install surfaces checksum mismatch error" eval '[ "$rc" != 0 ] && grep -Fxq "@error Download verification failed (checksum mismatch)" "$mock_out"'

  rc=0
  PATH="$mock_bin:$PATH" MOCK_CURL_MODE=ok MOCK_MACH9_TAR="$mach9_tar" \
    HOME="$mock_home" SWTOR_ON_MAC_ROOT="$mock_root" SWTOR_ON_MAC_TEST_MACOS_VERSION=27.0 \
    SWTOR_ON_MAC_SETTLE=0 SWTOR_ON_MAC_FETCH_TRIES=1 SWTOR_ON_MAC_FETCH_RETRY_DELAY=0 \
    "$BASH" "$mock_app/Contents/Resources/backend/main.sh" install >"$mock_out" || rc=$?
  check "install with real fetch path emits truthful download/verify/extract steps" eval '
    grep -Fxq "@step engine active Downloading engine" "$mock_out" &&
    grep -Eq "^@progress 0\.[0-9]+ Downloading engine \(" "$mock_out" &&
    grep -Fxq "@step engine active Verifying engine" "$mock_out" &&
    grep -Fxq "@step engine active Extracting engine" "$mock_out" &&
    grep -Fxq "@step settings active Preparing settings" "$mock_out" &&
    grep -Fxq "@progress 0.68 Preparing settings" "$mock_out" &&
    grep -Fxq "@progress 1 Launcher hook installed" "$mock_out"
  '
}

fx_030_update_sync() {
  local resources=$1 app_b="$d/app-bundle-b" payload_b="$d/app-bundle-b/components-arm64"
  local main_b="$d/app-bundle-b/backend/main.sh" player_keep="$prefix/drive_c/users/keep-across-sync.txt"
  local saved_main=$main saved_payload=$payload settle=0
  mkdir -p "$app_b/helpers"
  cp -R "$resources/backend" "$resources/prebuilt.lock" "$app_b/"
  if [ -x "$resources/helpers/hold-launcher" ]; then
    cp "$resources/helpers/hold-launcher" "$app_b/helpers/hold-launcher"
  else
    cp "$payload/hold-launcher" "$app_b/helpers/hold-launcher"
  fi
  check "bundle B helper locks backend directory" eval '"$app_b/helpers/hold-launcher" --lock-backend <"$som"'
  cp -R "$payload" "$payload_b"
  echo updated-d3d9-b >>"$payload_b/d9mt/aarch64-windows/d3d9.dll"
  echo updated-bridge-b >>"$payload_b/d9mt/aarch64-unix/d9mtmetal.so"
  echo '# updated-launch-b' >>"$app_b/backend/launch-game.sh"
  echo '# updated-helper-b' >>"$payload_b/hold-launcher"
  "$BASH" scripts/stage-components.sh --after-signing "$payload_b"

  echo keep-me >"$player_keep"
  cp "$conf" "$d/settings-before-sync"
  cp "$som/engine-arm64/d3d9.dll" "$d/d3d9-a"

  main=$main_b payload=$payload_b
  fx_030 ok status
  check "post-update status detects engine drift as needs_sync" grep -Fxq "@kv engine_sync needs_sync" "$out"
  check "post-update status sees intact hook" grep -Fxq "@kv hook_state ok" "$out"
  check "status check is strictly read-only" cmp -s "$d/d3d9-a" "$som/engine-arm64/d3d9.dll"

  fx_030 ok prepare-play --skip-prewarm
  check "auto-sync updated engine d3d9.dll" cmp -s "$payload_b/d9mt/aarch64-windows/d3d9.dll" "$som/engine-arm64/d3d9.dll"
  check "auto-sync updated prefix d3d9.dll" cmp -s "$payload_b/d9mt/aarch64-windows/d3d9.dll" "$prefix/drive_c/windows/system32/d3d9.dll"
  check "auto-sync updated bundled bridge" cmp -s "$payload_b/d9mt/aarch64-unix/d9mtmetal.so" "$som/engine-arm64/wine.app/Contents/SharedSupport/wine/lib/wine/aarch64-unix/d9mtmetal.so"
  check "auto-sync updated launch-game.sh" cmp -s "$app_b/backend/launch-game.sh" "$som/engine-arm64/launch-game.sh"
  check "auto-sync preserved settings-03.conf" cmp -s "$d/settings-before-sync" "$conf"
  check "auto-sync preserved prefix player data" grep -Fxq keep-me "$player_keep"

  fx_030 ok status
  check "status after auto-sync reports engine_sync ok" grep -Fxq "@kv engine_sync ok" "$out"
  check "status after auto-sync reports hook_state ok" grep -Fxq "@kv hook_state ok" "$out"

  local real_b="$d/app-packaged-b.app/Contents/Resources"
  mkdir -p "$real_b/helpers"
  cp -R "$app_b/backend" "$app_b/prebuilt.lock" "$app_b/components-arm64" "$real_b/"
  rm -rf "$real_b/components-arm64/wine.app" "$real_b/components-arm64/hold-launcher"
  cp "$app_b/helpers/hold-launcher" "$real_b/helpers/hold-launcher"
  check "packaged bundle B helper locks backend directory" eval '"$real_b/helpers/hold-launcher" --lock-backend <"$som"'
  exec 9<"$som"
  python3 -I -c 'import fcntl; fcntl.flock(9, fcntl.LOCK_EX | fcntl.LOCK_NB)'
  check "packaged bundle B helper rejects contended backend lock" eval '! "$real_b/helpers/hold-launcher" --lock-backend <"$som"'
  exec 9<&-
  echo updated-packaged-d3d9-b >>"$real_b/components-arm64/d9mt/aarch64-windows/d3d9.dll"
  echo updated-packaged-bridge-b >>"$real_b/components-arm64/d9mt/aarch64-unix/d9mtmetal.so"
  echo updated-packaged-kernel32-b >>"$real_b/components-arm64/wine/kernel32/kernel32.dll"
  echo '# updated-packaged-launch-b' >>"$real_b/backend/launch-game.sh"
  "$BASH" scripts/stage-components.sh --after-signing "$real_b/components-arm64"
  rm -f "$real_b/components-arm64/STANDIN"
  cp "$som/engine-arm64/d3d9.dll" "$d/d3d9-before-packaged-b"
  echo system >"$prefix/system.reg"
  sed 's/^\[HKEY_CURRENT_USER\\/[/; s/\\/\\\\/g; s/\]$/] 1700000000/' "$prefix/mac-driver.reg" >"$prefix/user.reg"
  main="$real_b/backend/main.sh" payload=""
  fx_030 ok status
  check "packaged layout A->B status reports needs_sync" grep -Fxq "@kv engine_sync needs_sync" "$out"
  check "packaged layout A->B status reports intact hook" grep -Fxq "@kv hook_state ok" "$out"
  check "packaged layout A->B status is read-only" cmp -s "$d/d3d9-before-packaged-b" "$som/engine-arm64/d3d9.dll"
  fx_030 ok prepare-play --skip-prewarm
  check "packaged layout auto-syncs helper" cmp -s "$real_b/helpers/hold-launcher" "$som/engine-arm64/hold-launcher"
  check "packaged layout auto-syncs engine d3d9.dll" cmp -s "$real_b/components-arm64/d9mt/aarch64-windows/d3d9.dll" "$som/engine-arm64/d3d9.dll"
  check "packaged layout auto-syncs prefix d3d9.dll" cmp -s "$real_b/components-arm64/d9mt/aarch64-windows/d3d9.dll" "$prefix/drive_c/windows/system32/d3d9.dll"
  check "packaged layout auto-syncs d9mtmetal.so" cmp -s "$real_b/components-arm64/d9mt/aarch64-unix/d9mtmetal.so" "$som/engine-arm64/wine.app/Contents/SharedSupport/wine/lib/wine/aarch64-unix/d9mtmetal.so"
  check "packaged layout auto-syncs kernel32.dll" cmp -s "$real_b/components-arm64/wine/kernel32/kernel32.dll" "$som/engine-arm64/wine.app/Contents/SharedSupport/wine/lib/wine/aarch64-windows/kernel32.dll"
  check "packaged layout auto-syncs launch-game.sh" cmp -s "$real_b/backend/launch-game.sh" "$som/engine-arm64/launch-game.sh"
  fx_030 ok status
  check "packaged layout reports engine_sync ok after sync" grep -Fxq "@kv engine_sync ok" "$out"
  check "packaged layout reports hook_state ok after sync" grep -Fxq "@kv hook_state ok" "$out"
  touch "$real_b/components-arm64/STANDIN"
  fx_030 fail prepare-play --skip-prewarm
  check "packaged layout sync refuses STANDIN payload" grep -Fxq "@error Fixture components cannot run the game" "$out"
  rm -f "$real_b/components-arm64/STANDIN" "$prefix/system.reg" "$prefix/user.reg"
  main=$main_b payload=$payload_b
  fx_030 ok prepare-play --skip-prewarm

  echo stale-prefix-dll >"$prefix/drive_c/windows/system32/d3d9.dll"
  fx_030 ok status
  check "status detects prefix-only d3d9.dll drift as needs_sync" grep -Fxq "@kv engine_sync needs_sync" "$out"
  fx_030 ok prepare-play --skip-prewarm
  check "prepare-play syncs stale prefix d3d9.dll in-place" cmp -s "$som/engine-arm64/d3d9.dll" "$prefix/drive_c/windows/system32/d3d9.dll"
  fx_030 ok status
  check "status ok after prefix d3d9.dll sync" grep -Fxq "@kv engine_sync ok" "$out"

  local k32_rel="wine.app/Contents/SharedSupport/wine/lib/wine/aarch64-windows/kernel32.dll"
  local k32="$som/engine-arm64/$k32_rel"
  cp -p "$k32" "$d/k32-synced"
  rm -f "$k32"
  fx_030 ok status
  check "status flags missing kernel32.dll as needs_sync" grep -Fxq "@kv engine_sync needs_sync" "$out"
  echo stale-kernel32 >"$k32"
  fx_030 ok status
  check "status flags stale kernel32.dll as needs_sync" grep -Fxq "@kv engine_sync needs_sync" "$out"
  mv "$d/k32-synced" "$k32"

  cp -p "$k32.stock" "$k32"
  rm -f "$k32.stock"
  grep -v 'wine/kernel32/' "$som/engine-arm64/components.sha256" >"$d/pre-k32-payload"
  mv "$d/pre-k32-payload" "$som/engine-arm64/components.sha256"
  ( . "$resources/backend/lib/components.sh"; engine_inventory "$som/engine-arm64" ) >"$som/manifest-arm64.sha256"
  fx_030 ok status
  check "pre-kernel32 install classifies as needs_sync" grep -Fxq "@kv engine_sync needs_sync" "$out"
  check "pre-kernel32 status leaves stock kernel32.dll untouched" eval 'grep -Fxq Mach9-kernel32 "$k32" && [ ! -e "$k32.stock" ]'
  fx_030 ok prepare-play --skip-prewarm
  check "pre-kernel32 sync installs bundled kernel32.dll" cmp -s "$payload_b/wine/kernel32/kernel32.dll" "$k32"
  check "pre-kernel32 sync backs up Mach9 kernel32.dll to .stock" grep -Fxq Mach9-kernel32 "$k32.stock"
  fx_030 ok status
  check "status reports engine_sync ok after pre-kernel32 upgrade" grep -Fxq "@kv engine_sync ok" "$out"

  echo updated-kernel32-b >>"$payload_b/wine/kernel32/kernel32.dll"
  "$BASH" scripts/stage-components.sh --after-signing "$payload_b"
  fx_030 ok status
  check "status detects updated kernel32.dll as needs_sync" grep -Fxq "@kv engine_sync needs_sync" "$out"
  fx_030 ok prepare-play --skip-prewarm
  check "subsequent sync updates kernel32.dll" cmp -s "$payload_b/wine/kernel32/kernel32.dll" "$k32"
  check "subsequent sync preserves original kernel32.dll.stock" grep -Fxq Mach9-kernel32 "$k32.stock"

  echo updated-again >>"$payload_b/d9mt/aarch64-windows/d3d9.dll"
  echo updated-k32-again >>"$payload_b/wine/kernel32/kernel32.dll"
  "$BASH" scripts/stage-components.sh --after-signing "$payload_b"
  cp -p "$wine/bin/wine-preloader" "$d/saved-arm64-hook"
  printf '#!/bin/bash\n# FOREIGN_WRAPPER_TOOL\nexec /bin/false\n' >"$wine/bin/wine-preloader"
  chmod +x "$wine/bin/wine-preloader"
  cp -p "$wine/bin/wine-preloader" "$d/foreign-hook"
  fx_030 ok status
  check "status detects foreign wrapper" grep -Fxq "@kv hook_state foreign" "$out"
  check "status detects simultaneous engine drift" grep -Fxq "@kv engine_sync needs_sync" "$out"
  fx_030 fail prepare-play --skip-prewarm
  check "prepare-play refuses foreign wrapper" grep -Fxq "@error Unknown launcher hook" "$out"
  check "foreign wrapper untouched byte-for-byte" cmp -s "$d/foreign-hook" "$wine/bin/wine-preloader"
  check "failed foreign-hook play rolled back engine sync" eval '! cmp -s "$payload_b/d9mt/aarch64-windows/d3d9.dll" "$som/engine-arm64/d3d9.dll"'
  check "failed foreign-hook play rolled back kernel32.dll and kept .stock" eval '! cmp -s "$payload_b/wine/kernel32/kernel32.dll" "$k32" && grep -Fxq Mach9-kernel32 "$k32.stock"'

  cp -p "$d/stock/swtor-precompiled/Libraries/Wine/bin/wine-preloader" "$wine/bin/wine-preloader"
  fx_030 ok status
  check "status reports missing hook when stock preloader returned" grep -Fxq "@kv hook_state missing" "$out"
  check "status did not clobber stock preloader" cmp -s "$d/stock/swtor-precompiled/Libraries/Wine/bin/wine-preloader" "$wine/bin/wine-preloader"
  rm "$wine/bin/wine-preloader"
  fx_030 ok status
  check "status reports missing hook when preloader deleted" grep -Fxq "@kv hook_state missing" "$out"
  cp -p "$d/saved-arm64-hook" "$wine/bin/wine-preloader"

  mv "$app" "$d/app-temporarily-missing"
  fx_030 ok status
  check "status reports missing official app" grep -Fxq "@kv official_app missing" "$out"
  check "status reports no_official hook_state" grep -Fxq "@kv hook_state no_official" "$out"
  mv "$d/app-temporarily-missing" "$app"

  cp "$app_b/prebuilt.lock" "$d/lock-b"
  sed 's/^mach9_sha256=.*/mach9_sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/' "$d/lock-b" >"$app_b/prebuilt.lock"
  cp "$app_b/prebuilt.lock" "$payload_b/VERSION"
  "$BASH" scripts/stage-components.sh --after-signing "$payload_b"
  fx_030 ok status
  check "status detects Mach9 pin change as needs_repair" grep -Fxq "@kv engine_sync needs_repair" "$out"
  fx_030 fail prepare-play --skip-prewarm
  check "Mach9 pin change requires Repair" grep -Fxq "@error Repair the engine" "$out"

  rm -f "$player_keep"
  main=$saved_main payload=$saved_payload
  fx_030 ok prepare-play --skip-prewarm
  fx_030 ok status
  check "restored bundle A reports engine_sync ok" grep -Fxq "@kv engine_sync ok" "$out"
}

fx_030_settings_recovery() {
  cp "$conf" "$d/rec-settings"
  cp "$som/overlay-03.conf" "$d/rec-overlay"
  cp "$som/cursor-03.conf" "$d/rec-cursor"

  printf '%s\n' 'future_flag=1' 'future_profile=high-2.0,a:b' 'future_empty=' >>"$conf"
  echo 'overlay_future=compact' >>"$som/overlay-03.conf"
  echo 'cursor_future=custom_1' >>"$som/cursor-03.conf"
  fx_030 ok status
  check "status accepts safe unknown future keys" grep -Fxq "@kv settings_state ok" "$out"
  fx_030 ok settings-get
  fx_030 ok settings-set game_mode 1
  check "future_flag preserved verbatim in settings-03.conf" grep -Fxq 'future_flag=1' "$conf"
  check "future_profile preserved verbatim in settings-03.conf" grep -Fxq 'future_profile=high-2.0,a:b' "$conf"
  check "future_empty preserved verbatim in settings-03.conf" grep -Fxq 'future_empty=' "$conf"
  check "overlay_future preserved verbatim in overlay-03.conf" grep -Fxq 'overlay_future=compact' "$som/overlay-03.conf"
  check "cursor_future preserved verbatim in cursor-03.conf" grep -Fxq 'cursor_future=custom_1' "$som/cursor-03.conf"
  check "ADR 0013/0014: overlay and cursor keys stay out of settings-03.conf" eval '! grep -Eq "^(overlay|cursor_size)=" "$conf"'
  fx_030 ok prepare-play --skip-prewarm
  check "future keys never leak into env-arm64" eval '! grep -q "^future_" "$som/env-arm64"'

  cp "$d/rec-settings" "$conf"
  printf 'future_bad=$(touch "%s/pwned")\n' "$d" >>"$conf"
  fx_030 ok status
  check "status stays alive on unsafe unknown key" eval 'grep -Fxq "@kv generation arm64" "$out" && grep -Fxq "@kv settings_state invalid" "$out"'
  fx_030 fail settings-get
  check "unsafe unknown key never executed" test ! -e "$d/pwned"

  cp "$d/rec-settings" "$conf"
  printf '%s\n' 'future_dup=1' 'future_dup=2' >>"$conf"
  fx_030 ok status
  check "status flags duplicate unknown key as invalid" grep -Fxq "@kv settings_state invalid" "$out"
  fx_030 fail settings-get

  cp "$d/rec-overlay" "$som/overlay-03.conf"
  cp "$d/rec-cursor" "$som/cursor-03.conf"
  printf 'corrupt garbage line!\n' >"$conf"
  fx_030 ok status
  check "status succeeds on corrupt settings-03.conf" eval 'grep -Fxq "@kv generation arm64" "$out" && grep -Fxq "@kv settings_state invalid" "$out"'
  fx_030 ok settings-reset
  local bak
  bak=$(find "$som" -maxdepth 1 -name 'settings-03.conf.bak.*' | head -n 1)
  check "settings-reset created timestamped backup" eval '[ -f "$bak" ] && grep -Fxq "corrupt garbage line!" "$bak"'
  check "settings-reset wrote clean 12-key defaults" eval '[ "$(wc -l <"$conf" | tr -d " ")" = 12 ] && grep -Fxq "renderer=dx9" "$conf" && grep -Fxq "vsync=1" "$conf"'
  check "settings-reset preserved valid overlay-03.conf" cmp -s "$d/rec-overlay" "$som/overlay-03.conf"
  check "settings-reset preserved valid cursor-03.conf" cmp -s "$d/rec-cursor" "$som/cursor-03.conf"
  fx_030 ok status
  check "status reports valid settings after settings-reset" grep -Fxq "@kv settings_state ok" "$out"
  fx_030 ok settings-get
  rm -f "$som"/settings-03.conf.bak.*

  printf 'unreadable-original\n' >"$conf"
  chmod 000 "$conf"
  fx_030 ok status
  check "status succeeds on unreadable settings-03.conf" grep -Fxq "@kv settings_state invalid" "$out"
  fx_030 ok settings-reset
  bak=$(find "$som" -maxdepth 1 -name 'settings-03.conf.bak.*' | head -n 1)
  check "settings-reset backed up unreadable file" test -f "$bak"
  chmod 600 "$bak"
  check "unreadable backup kept original bytes" grep -Fxq "unreadable-original" "$bak"
  fx_030 ok status
  check "status ok after recovering unreadable settings" grep -Fxq "@kv settings_state ok" "$out"
  rm -f "$som"/settings-03.conf.bak.*

  echo 'target-untouched' >"$d/link-target"
  rm -f "$conf"
  ln -s "$d/link-target" "$conf"
  fx_030 ok status
  check "status flags symlinked settings-03.conf as invalid" grep -Fxq "@kv settings_state invalid" "$out"
  fx_030 ok settings-reset
  bak=$(find "$som" -maxdepth 1 -name 'settings-03.conf.bak.*' | head -n 1)
  check "settings-reset moved symlink aside without following" eval '[ -L "$bak" ] && [ ! -L "$conf" ] && [ -f "$conf" ] && grep -Fxq "target-untouched" "$d/link-target"'
  fx_030 ok status
  check "status ok after recovering symlinked settings" grep -Fxq "@kv settings_state ok" "$out"
  rm -f "$som"/settings-03.conf.bak.* "$d/link-target"

  cp "$d/rec-settings" "$conf"
  echo 'cursor_size=9' >"$som/cursor-03.conf"
  fx_030 ok status
  check "status flags invalid cursor-03.conf" grep -Fxq "@kv settings_state invalid" "$out"
  fx_030 ok settings-reset
  bak=$(find "$som" -maxdepth 1 -name 'cursor-03.conf.bak.*' | head -n 1)
  check "settings-reset backed up invalid cursor-03.conf" eval '[ -f "$bak" ] && grep -Fxq "cursor_size=9" "$bak"'
  check "settings-reset preserved valid settings-03.conf when only cursor was damaged" cmp -s "$d/rec-settings" "$conf"
  fx_030 ok status
  check "status ok after cursor recovery" grep -Fxq "@kv settings_state ok" "$out"
  rm -f "$som"/settings-03.conf.bak.* "$som"/overlay-03.conf.bak.* "$som"/cursor-03.conf.bak.*

  fx_030 ok settings-reset
  check "full settings-reset backs up all valid files and writes defaults" eval '
    [ -n "$(find "$som" -maxdepth 1 -name "settings-03.conf.bak.*" | head -n 1)" ] &&
    [ -n "$(find "$som" -maxdepth 1 -name "overlay-03.conf.bak.*" | head -n 1)" ] &&
    [ -n "$(find "$som" -maxdepth 1 -name "cursor-03.conf.bak.*" | head -n 1)" ] &&
    grep -Fxq "renderer=dx9" "$conf" && grep -Fxq "cursor_size=1" "$som/cursor-03.conf"
  '
  rm -f "$som"/settings-03.conf.bak.* "$som"/overlay-03.conf.bak.* "$som"/cursor-03.conf.bak.*

  cp "$d/rec-settings" "$conf"
  cp "$d/rec-overlay" "$som/overlay-03.conf"
  cp "$d/rec-cursor" "$som/cursor-03.conf"
  fx_030 ok prepare-play --skip-prewarm
}

fx_backend_030() {
  local USER=NativePlayer
  export USER
  local resources=$1 d=$2 main=$1/backend/main.sh out=$2/out payload=$2/components-arm64
  local version=27.0 fault="" settle=0 name="Star Wars - The Old Republic" b key pair file hash
  local base="$d/home/Library/Application Support" cache="$d/home/Library/Caches/SWTOR on Mac/arm64"
  local som="$base/SWTOR on Mac" bs="$base/com.broadsword.swtor/$name" app="$d/Applications/$name.app"
  local wine="$bs/swtor-precompiled/Libraries/Wine" tree=$payload/wine.app/Contents/SharedSupport/wine
  local conf="$som/settings-03.conf" prefix="$som/prefix-arm64" identity="$som/gamemode/$name.app"
  local user="drive_c/users/Test Player" localdata="AppData/Local/SWTOR" settings docs
  local pairs="renderer=dx12 retina=0 native_fullscreen=0 fps_limit=40 fps_limit_battery=1
    game_mode=0 metal_hud=1 physical_keyboard=0 mouse_look_speed=1.5 debug_logging=1"
  check "staged backend executable" test -x "$main"
  mkdir -p "$d"
  if env -i "$BASH" "$main" status >"$out" 2>"$d/stderr"; then
    bad "status succeeded without HOME"
  else
    check "status reports missing HOME" test "$(cat "$out")" = $'@protocol 1\n@error HOME is not set'
    check "no shell diagnostics without HOME" test ! -s "$d/stderr"
  fi
  fx_030_diagnostic_settings "$resources/collect-logs.sh" "$d/diagnostics"
  fx_030_cache "$d/cache-lock"
  fx_030_fetch_resume "$d/fetch-resume" "$resources"
  scripts/stage-components.sh --standin "$d/standin"
  echo ' eventcount' >>"$d/standin/wine/ntdll/ntdll.so"
  echo 'commit: eda3ccf74705092b' >"$d/standin/wine/kernel32/VERSION"
  echo 'commit: abcdef0123456789' >"$d/standin/d9mt/VERSION"
  echo 'commit: 123456789abcdef0' >"$d/standin/mullion/VERSION"
  SWTOR_ON_MAC_DX12_SEED="" SWTOR_ON_MAC_COMPONENTS_DIR="$d/standin" scripts/stage-components.sh --bundle "$payload"
  mkdir -p "$tree/bin" "$tree/lib/wine/"{,dxgi/dxmt/}aarch64-{windows,unix} "$app/Contents/Resources" "$wine/bin" "$bs/game"
  mkdir "$app/Contents/MacOS"
  echo '<plist version="1.0"><dict><key>CFBundleExecutable</key><string>launcher</string></dict></plist>' >"$app/Contents/Info.plist"
  # A Mach-O header is enough for file(1). I never execute the stock files.
  printf '\317\372\355\376\014\000\000\001\000\000\000\000\002\000\000\000' >"$d/macho"
  sandbox_launcher "$app/Contents/MacOS/launcher"
  check "portable sandbox launcher" "$app/Contents/MacOS/launcher"
  echo icon >"$app/Contents/Resources/app.icns"
  echo untouched >"$bs/game/asset"
  for b in wine64 wine-preloader wine64-preloader; do
    install -m 755 "$d/macho" "$wine/bin/$b"
    echo "$b" >>"$wine/bin/$b"
  done
  cp -R "$bs" "$d/stock"
  cat >"$tree/bin/wineserver" <<'STANDIN'
#!/bin/bash
[ "$1" = -w ] && mv "$WINEPREFIX/pending" "$WINEPREFIX/user.reg"
STANDIN
  echo compatdb >"$tree/lib/wine/aarch64-unix/compatdb.so"
  echo Mach9 >"$tree/lib/wine/aarch64-windows/mmdevapi.dll"
  echo Mach9-kernel32 >"$tree/lib/wine/aarch64-windows/kernel32.dll"
  # Install records the helper's hash, so I choose the import helper before installing.
  if [ -x "$1/helpers/hold-launcher" ]; then
    cp "$1/helpers/hold-launcher" "$payload/"
  else
    fx_hold "$payload/hold-launcher"
  fi
  cat >"$tree/bin/wine" <<'STANDIN'
#!/bin/bash
[ -z "${WINE_MAC_STEAM_OVERLAY+x}${WINE_COMPATDB_FILE+x}" ] || exit 1
if [ "$*" = "wineboot -i" ] || [ "$*" = "regedit /S -" ]; then
  [ "$WINE_COMPATDB" = 'exe=*;emulate_modeset=false
exe=rundll32.exe;dll_overrides=mscoree=' ] || exit 1
  if [ "$1" = wineboot ]; then
    echo system >"$WINEPREFIX/system.reg"
    echo empty >"$WINEPREFIX/pending"
    exit 0
  fi
  if [ "$SWTOR_ON_MAC_TEST_FAULT" = regedit ]; then echo partial >"$WINEPREFIX/pending"
  else sed 's/^\[HKEY_CURRENT_USER\\/[/; s/\\/\\\\/g; s/\]$/] 1700000000/' >"$WINEPREFIX/pending"; fi
  exit 0
fi
[ -z "${FEX_DISKCACHE+x}${DXMT_TEST+x}${MULLION_CONFIG+x}" ] || exit 1
[ -z "${DXVK_TEST+x}${DXVK_CONFIG_FILE+x}" ] || exit 1
[ -z "${SWTOR_OVERLAY+x}${D9MT_OVERLAY_SCALE+x}" ] || exit 1
echo "${FEX_TRUSTREADONLYDATA-unset}:${FEX_SCALARUPPER-unset}:${FEX_NATIVELEAFCALLS-unset}" >"$HOME/jit"
case "$1" in *swtor.exe) ;; *) [ -z "${DXVK_CONFIG+x}${!D9MT_OVERLAY*}" ] || exit 1 ;; esac
echo "${D9MT_OVERLAY:-}:${D9MT_OVERLAY_POS:-}:${D9MT_OVERLAY_OFFSET:-}:${MTL_HUD_ENABLED:-}" >"$HOME/overlay"
printf '%s:%s:%s:%s:%s:%s:%s\n' "${FEX_BLOCKMAP_DIR-unset}" "${WINE_HEAT_PROF-unset}" "${WINE_HEAT_PROF_RAW-unset}" \
  "${WINE_HEAT_COUNT-unset}" "${WINE_HEAT_LOG-unset}" "${WINE_HEAT_EXE-unset}" "${WINE_HEAT_PROF_GAME-unset}" >"$HOME/profile"
echo "$$" >"$HOME/pid"
echo "${D9MT_STATE_CACHE_SEED-unset}" >"$HOME/seed"
printf '%s\n' "${WINE_COMPATDB:-}" >"$HOME/rules"
printf '%s:%s:%s:%s\n' "${D9MT_SCENE_SCALE:-}" "${D9MT_FPS_CAP:-}" "${MULLION_CONFIG_FILE:-}" "${MULLION_LOG_LEVEL:-}" >"$HOME/options"
printf '%s\n' "$WINEPREFIX" "${D9MT_AIR_CACHE:-}" "${D9MT_FPS_CAP:-}" "${WINE_MAC_APP_BUNDLE_ID:-helper}" "$@" >"$HOME/launch"
echo "${USER:-}" >"$HOME/user"
if [ -n "${WINE_MAC_APP_NAME:-}" ]; then echo output; echo error >&2; fi
STANDIN
  chmod +x "$tree"/bin/*
  fx_030 fail $'bad\r\n@ready bad\n@done\t\033'
  check "one error frame, all controls removed" grep -Fxq "@error Unknown command bad@ready bad@done" "$out"
  mv "$payload/fex" "$d/fex"
  fx_030 fail install
  check "partial payload cannot modify the launcher" diff -r "$d/stock" "$bs"
  mv "$d/fex" "$payload/fex"
  mv "$payload/MANIFEST" "$d/staged"
  sed '/  VERSION$/d' "$d/staged" >"$payload/MANIFEST"
  fx_030 fail install
  check "Install requires the staged engine pin" grep -Fxq "@error Component lock mismatch" "$out"
  mv "$d/staged" "$payload/MANIFEST"
  # I plant Mach9's link after the payload inventory, which rejects source symlinks.
  mkdir "$d/tools"
  cat >"$d/tools/install" <<'STANDIN'
#!/bin/bash
set -eu
dest=${!#}
case "$dest" in
  */engine/hold-launcher)
    lib=${dest%/*}/wine.app/Contents/SharedSupport/wine/lib/wine
    mono=${lib%/lib/wine}/share/wine/mono
    mkdir -p "$mono/4.5" "$mono/gac"
    echo assembly >"$mono/gac/System.dll"
    ln -s "${MONO_TARGET:-../gac/System.dll}" "$mono/4.5/System.dll"
    if [ "${OTHER_LINK:-}" = 1 ]; then ln -s mono/gac/System.dll "$mono/../other"; fi
    echo stock >"$lib/aarch64-unix/winemetal.so"
    ln -s ../../../aarch64-unix/winemetal.so "$lib/dxgi/dxmt/aarch64-unix/winemetal.so" ;;
  */dxgi/dxmt/aarch64-unix/) [ ! -L "${dest}winemetal.so" ] ;;
esac
exec /usr/bin/install "$@"
STANDIN
  chmod +x "$d/tools/install"
  local target
  for target in ../../../../bin/wineserver /bin/sh ../gac/missing ../gac; do
    MONO_TARGET=$target PATH="$d/tools:$PATH" fx_030 fail install
    check "invalid Mono link to $target" grep -Fxq '@error Invalid engine' "$out"
  done
  OTHER_LINK=1 PATH="$d/tools:$PATH" fx_030 fail install
  check "unexpected link outside Mono" grep -Fxq '@error Invalid engine' "$out"
  PATH="$d/tools:$PATH" fx_030 ok install
  check "inventory records the relative Mono link" grep -Fq 'mono/4.5/System.dll -> ../gac/System.dll' "$som/manifest-arm64.sha256"
  fx_mac_driver y y y 1 >"$d/default.reg"
  check "installed Mac driver defaults" cmp "$d/default.reg" "$prefix/mac-driver.reg"
  ln "$prefix/mac-driver.reg" "$d/original.reg"
  fx_030 ok status
  check "active generation" grep -Fxq "@kv generation arm64" "$out"
  check "status reports synced engine" grep -Fxq "@kv engine_sync ok" "$out"
  check "status reports intact hook" grep -Fxq "@kv hook_state ok" "$out"
  check "status reports valid settings" grep -Fxq "@kv settings_state ok" "$out"
  check "native d9mt installed" cmp "$prefix/drive_c/windows/system32/d3d9.dll" "$payload/d9mt/aarch64-windows/d3d9.dll"
  file=wine.app/Contents/SharedSupport/wine/lib/wine
  local audio=$som/engine-arm64/$file/aarch64-windows/mmdevapi.dll
  check "Install keeps Mach9 audio" grep -Fxq Mach9 "$audio"
  check "Install overlays kernel32.dll" cmp "$som/engine-arm64/$file/aarch64-windows/kernel32.dll" "$payload/wine/kernel32/kernel32.dll"
  check "Install backs up stock kernel32.dll" grep -Fxq Mach9-kernel32 "$som/engine-arm64/$file/aarch64-windows/kernel32.dll.stock"
  check "Wine uses the pinned FEX translator" cmp "$som/engine-arm64/$file/aarch64-windows/xtajit64.dll" "$payload/fex/aarch64-windows/libarm64ecfex.dll"
  local bridge="$som/engine-arm64/$file/dxgi/dxmt/aarch64-unix/winemetal.so"
  check "Mullion uses a private bridge" eval '[ ! -L "$bridge" ] && cmp "$bridge" "$payload/mullion/aarch64-unix/winemetal.so"'
  check "the original bridge is untouched" grep -Fxq stock "$som/engine-arm64/$file/aarch64-unix/winemetal.so"
  for b in d9mt mullion fex; do check "$b cache" test -d "$cache/$b"; done
  mv "$som/overlay-03.conf" "$d/overlay"
  rm "$som/cursor-03.conf"
  fx_030 ok settings-get
  for pair in metalfx=off cursor_size=1 overlay=0 overlay_lines=fps,frametime,draws,version overlay_position=top-right overlay_x=0 overlay_y=0; do
    check "older settings default to $pair" grep -Fxq "@kv ${pair%%=*} ${pair#*=}" "$out"
  done
  grep -v '^overlay_x=' "$d/overlay" >"$som/overlay-03.conf"
  fx_030 fail settings-get
  mv "$d/overlay" "$som/overlay-03.conf"
  sed 's/^metalfx=.*/metalfx=0/' "$conf" >"$d/old"
  mv "$d/old" "$conf"
  fx_030 ok settings-get
  check "MetalFX 0 reads as off" grep -Fxq '@kv metalfx off' "$out"
  grep -v '^retina=' "$conf" >"$d/incomplete"
  mv "$d/incomplete" "$conf"
  fx_030 fail settings-get
  sed '/^vsync=/d; s/^fps_limit=.*/fps_limit=45/; s/^metalfx=.*/metalfx=1/' "$conf" >"$d/old"
  echo retina=1 >>"$d/old"
  mv "$d/old" "$conf"
  fx_030 ok settings-get
  check "MetalFX 1 reads as balanced" grep -Fxq '@kv metalfx balanced' "$out"
  check "old settings default VSync on" grep -Fxq '@kv vsync 1' "$out"
  check "old settings map 45 to 40" grep -Fxq '@kv fps_limit 40' "$out"
  ln "$conf" "$d/defaults"
  fx_030 ok settings-set renderer dx12
  check "save upgrades to 12 settings" test "$(wc -l <"$conf")" -eq 12
  check "save persists balanced" grep -Fxq metalfx=balanced "$conf"
  check "save persists default VSync" grep -Fxq vsync=1 "$conf"
  check "save persists normalized cap" grep -Fxq fps_limit=40 "$conf"
  for pair in $pairs; do fx_030 ok settings-set "${pair%%=*}" "${pair#*=}"; done
  check "atomic replacement keeps old inode intact" grep -Fxq renderer=dx9 "$d/defaults"
  fx_030 ok settings-get
  for pair in $pairs; do check "read $pair" grep -Fxq "@kv ${pair%%=*} ${pair#*=}" "$out"; done
  cp "$conf" "$d/valid"
  for key in memory dx12driver dx12fit overlaylines dx12.foo; do fx_030 fail settings-set "$key" 1; done
  cp "$som/overlay-03.conf" "$d/overlay"
  cp -R "$bs" "$d/before-cursor"
  fx_030 ok settings-set cursor_size 1.5
  for pair in 0 0.5 1,5 1.50 3; do fx_030 fail settings-set cursor_size "$pair"; done
  fx_030 ok settings-get
  check "cursor size survives invalid edits" grep -Fxq '@kv cursor_size 1.5' "$out"
  check "cursor leaves the original settings readable" cmp "$conf" "$d/valid"
  check "cursor leaves the overlay readable" cmp "$som/overlay-03.conf" "$d/overlay"
  check "cursor leaves the official install intact" diff -r "$bs" "$d/before-cursor"
  echo cursor_size=3 >"$som/cursor-03.conf"
  fx_030 fail prepare-play
  rm "$som/cursor-03.conf"
  for pair in overlay=2 overlay_lines= 'overlay_lines=fps,' overlay_lines=fps,fps overlay_lines=fps,bad \
      overlay_position=center-center overlay_x=4097 overlay_y=-4097 overlay_x=1.5 overlay_y=1+2; do
    fx_030 fail settings-set "${pair%%=*}" "${pair#*=}"
  done
  check "rejections preserved overlay" cmp "$som/overlay-03.conf" "$d/overlay"
  fx_030 fail settings-set metalfx ultra
  fx_030 fail settings-set vsync 2
  fx_030 fail settings-set fps_limit 45
  fx_030 fail settings-set fps_limit 31
  fx_030 fail settings-set retina "\$(touch '$d/pwned')"
  check "rejections preserved settings" cmp "$conf" "$d/valid"
  version=26.7.3
  fx_030 fail prepare-play
  check "macOS floor" grep -Fxq "@error macOS 27 or later is required" "$out"
  fx_030 fail reset-prefix
  check "reset requires macOS 27" grep -Fxq "@error macOS 27 or later is required" "$out"
  version=27.0
  exec 9<"$som"
  python3 -I -c 'import fcntl; fcntl.flock(9, fcntl.LOCK_EX | fcntl.LOCK_NB)'
  fx_030 fail settings-set game_mode 0
  check "another acquisition holds the directory lock" grep -Fxq "@notice busy" "$out"
  exec 9<&-
  mkdir "$som/.op.lock"
  echo "$$" >"$som/.op.lock/pid"
  fx_030 fail prepare-play
  check "live lock" grep -Fxq "@notice busy" "$out"
  echo 99999999 >"$som/.op.lock/pid"
  mkdir "$som/.lock"
  ln "$som/.op.lock/pid" "$som/.lock/backend-pid"
  mkdir "$som/.op.lock.reap"
  touch -t 202001010000 "$som/.op.lock.reap"
  fx_030 ok settings-set game_mode 0
  check "orphan reaper and matched legacy lock removed" test ! -e "$som/.op.lock.reap"
  mkdir "$som/.op.lock" "$som/.lock"
  echo 99999999 >"$som/.op.lock/pid"
  fx_030 fail settings-set game_mode 0
  check "fresh legacy lock stays in place" test -d "$som/.lock"
  touch -t 202001010000 "$som/.lock"
  printf '#!/bin/sh\nexit 1\n' >"$d/ps"
  chmod +x "$d/ps"
  PATH="$d:$PATH" fx_030 fail settings-set game_mode 0
  check "failed process listing blocks recovery" grep -Fxq "@notice busy" "$out"
  printf '#!/bin/sh\necho "/bin/bash /old app/som.sh install"\n' >"$d/ps"
  PATH="$d:$PATH" fx_030 fail settings-set game_mode 0
  check "live legacy installer keeps its lock" test -d "$som/.lock"
  printf '#!/bin/sh\necho "/bin/bash /old app/som.sh.bak"\n' >"$d/ps"
  PATH="$d:$PATH" fx_030 ok settings-set game_mode 0
  rm "$d/ps"
  check "interrupted legacy lock acquisition recovers" test ! -e "$som/.lock"
  mkdir "$som/.op.lock"
  : >"$som/.op.lock/pid"
  fx_030 fail settings-set game_mode 0
  touch -t 202001010000 "$som/.op.lock" "$som/.op.lock/pid"
  fx_030 ok settings-set game_mode 0
  check "stale empty pid recovers" test ! -e "$som/.op.lock"
  mkdir "$som/.op.lock"
  touch -t 202001010000 "$som/.op.lock"
  fx_030 ok settings-set game_mode 0
  settle=20
  fx_030 ok prepare-play
  check "launch route" grep -Fxq "@ready broadsword-mac $app" "$out"
  check "new frame limit" grep -Fxq SWTOR_FPS_LIMIT=40 "$som/env-arm64"
  fx_mac_driver n n n 1 >"$d/custom.reg"
  check "Play applies display and keyboard changes" cmp "$d/custom.reg" "$prefix/mac-driver.reg"
  check "Mac driver settings replaced atomically" cmp "$d/default.reg" "$d/original.reg"
  rm "$prefix/mac-driver.reg"
  ln -s "$d/default.reg" "$prefix/mac-driver.reg"
  fx_030 fail prepare-play
  rm "$prefix/mac-driver.reg"
  fx_030 ok prepare-play
  check "Play restores missing settings" cmp "$d/custom.reg" "$prefix/mac-driver.reg"
  ln "$prefix/mac-driver.reg" "$d/unchanged.reg"
  fx_030 ok prepare-play
  check "Play keeps matching settings" test "$prefix/mac-driver.reg" -ef "$d/unchanged.reg"
  fx_030_fit
  fx_030_import "$1"
  if [ -x "$1/helpers/hold-launcher" ]; then
    fx_hold "$payload/hold-launcher"
    fx_030 ok repair
    cmp "$payload/hold-launcher" "$som/engine-arm64/hold-launcher"
  fi
  printf '#!/bin/sh\necho "$POWER Power"\n' >"$d/pmset"
  printf '#!/bin/sh\necho 144\n' >"$d/osascript"
  chmod +x "$d/pmset" "$d/osascript"
  PATH="$d:$PATH" POWER=AC HOME="$d/home" "$BASH" "$wine/bin/wine-preloader" wine64 swtor.exe >"$d/launch"
  check "battery-only limit off on AC" grep -Fxq 0 "$d/home/launch"
  PATH="$d:$PATH" POWER=Battery HOME="$d/home" "$BASH" "$wine/bin/wine-preloader" wine64 swtor.exe >"$d/launch"
  printf '%s\n' "$prefix" "$cache/d9mt/air-cache.sqlite3" 40 helper swtor.exe >"$d/expected"
  check "the installed hook selects the new prefix with Game Mode off" cmp "$d/home/launch" "$d/expected"
  HOME="$d/home" "$BASH" "$wine/bin/wine64-preloader" wine64 reg.exe >"$d/launch"
  check "helpers get no game identity" grep -Fxq helper "$d/home/launch"
  check "only current runtime controls" eval '[ "$(grep -Ec "^(D9MT_|MULLION_)" "$som/env-arm64")" = 0 ]'
  fx_030_receipt
  fx_030_update_sync "$1"
  fx_030_settings_recovery
  fx_prewarm
  fx_mac_driver n n n 2 >"$d/large.reg"
  fx_030 ok install
  check "reinstall keeps the large cursor" cmp "$d/large.reg" "$prefix/mac-driver.reg"
  fx_030_carry
  printf 'retina=$(touch "%s/pwned")\n' "$d" >"$conf"
  fx_030 fail prepare-play
  check "settings never executed" test ! -e "$d/pwned"
  cp "$d/valid" "$conf"
  printf '\0' >>"$conf"
  fx_030 fail prepare-play
  cp "$d/valid" "$conf"
  mkdir -p "$prefix/$user/$localdata"
  echo data >"$prefix/$user/$localdata/keep"
  cp -R "$prefix" "$d/prefix"
  echo overlay >"$audio"
  echo damaged >>"$som/engine-arm64/wine.app/Contents/SharedSupport/wine/bin/wine"
  fx_030 fail prepare-play
  fx_030 ok repair
  check "Repair restores Mach9 audio" grep -Fxq Mach9 "$audio"
  check "component restored" cmp "$tree/bin/wine" "$som/engine-arm64/wine.app/Contents/SharedSupport/wine/bin/wine"
  check "repair leaves prefix alone" diff -r "$prefix" "$d/prefix"
  echo damaged >>"$identity/Contents/Info.plist"
  fx_030 fail prepare-play
  fx_030 ok repair
  mv "$wine/bin/wine-preloader" "$d/missing"
  fx_030 fail prepare-play
  check "changing launcher" grep -Fxq "@notice changing" "$out"
  cp -p "$d/stock/swtor-precompiled/Libraries/Wine/bin/wine-preloader" "$wine/bin/"
  fx_030 fail prepare-play
  check "recent stock preloader" grep -Fxq "@notice changing" "$out"
  settle=0
  fx_030 ok prepare-play
  check "hook repaired" cmp "$d/missing" "$wine/bin/wine-preloader"
  touch "$prefix/discard"
  ln -s "$bs/game" "$prefix/$user/$localdata/link"
  fx_030 fail reset-prefix
  check "failed backup preserves prefix" test -f "$prefix/discard"
  rm "$prefix/$user/$localdata/link"
  fx_030 ok reset-prefix
  check "reset keeps player files and drops other state" diff -r "$prefix" "$d/prefix"
  cp -p "$wine/bin-real/wine64-preloader" "$d/backup"
  echo damaged >>"$wine/bin-real/wine64-preloader"
  fx_030 fail uninstall
  check "bad backup blocks both restores" cmp "$d/missing" "$wine/bin/wine-preloader"
  cp -p "$d/backup" "$wine/bin-real/wine64-preloader"
  fx_030 ok uninstall
  check "stock preloaders and game restored exactly" diff -r "$d/stock" "$bs"
  check "uninstall preserves player data" diff -r "$prefix" "$d/prefix"
  check "overlay preferences removed" test ! -e "$som/overlay-03.conf"
  check "cursor preference removed" test ! -e "$som/cursor-03.conf"
  check "engine removed" test ! -e "$som/engine-arm64"
  mv "$prefix" "$d/retained"
  mv "$cache" "$d/retained-cache"

  user=drive_c/users/crossover
  settings="$user/$localdata/swtor/settings"
  docs="$user/Documents/$name"
  local state="01_Écran large_PlayerGUIState.ini" native="$prefix/drive_c/users/$USER/$localdata/swtor/settings"
  mkdir -p "$som/engine/bin" "$som/prefix/$settings"/{GUIProfiles,Keybindings} "$som/prefix/$docs"/{Screenshots,CombatLogs} "$identity" "$wine/bin-real"
  for file in client_settings.ini client_settings_DX12.ini KeyBindings.ini GUIProfiles/layout.xml \
      "GUIProfiles/Écran large.xml" Keybindings/keys.xml "$state" account.ini ContextError.ini; do
    echo "$file" >"$som/prefix/$settings/$file"
  done
  echo shot >"$som/prefix/$docs/Screenshots/a.jpg"
  echo log >"$som/prefix/$docs/CombatLogs/a.txt"
  echo old >"$identity/old"
  echo legacy >"$som/generation"
  echo previous >"$som/env"
  touch "$wine/bin-real/hold-launcher" "$wine/bin-real/setsid-exec"
  echo previous >"$som/engine/bin/wine"
  chmod +x "$som/engine/bin/wine"
  printf '%s\n' dx12=on metalfx=quality dx12fps=45 physkeys=off nativefs=off cursorsize=1.5 hud=off dx12.hud=on debug=on \
    memory=high overlay=on overlaylines=cpu,draws overlaypos=center overlayoffset=+08,-20 vsync=off "retina=\$(touch '$d/pwned')" >"$som/settings.conf"
  for b in wine-preloader wine64-preloader; do
    mv "$wine/bin/$b" "$wine/bin-real/$b"
    printf '#!/bin/bash\n# SWTOR_ON_MAC_WRAPPER v1\nCONF="%s/env"\n' "$som" >"$wine/bin/$b"
    chmod +x "$wine/bin/$b"
  done
  hash=$(som_sha256_file "$wine/bin-real/wine-preloader")
  printf '{"original_preloaders_sha256":{"wine-preloader":"%s",' "$hash" >"$som/install-manifest.json"
  hash=$(som_sha256_file "$wine/bin-real/wine64-preloader")
  printf '"wine64-preloader":"%s"}}\n' "$hash" >>"$som/install-manifest.json"
  cp -R "$som" "$d/legacy"
  cp -R "$bs" "$d/previous"
  fault=hook
  fx_030 fail migrate
  check "fault after first hook replacement" grep -Fxq "@error Injected hook failure" "$out"
  check "no partial generation" diff -r "$som" "$d/legacy"
  check "original hook and game intact" diff -r "$bs" "$d/previous"
  check "no staged caches" test ! -e "$cache"
  fault=""
  ln -s "$d/stock" "$som/prefix/$settings/GUIProfiles/link"
  fx_030 fail migrate
  check "linked legacy layout leaves no prefix" test ! -e "$prefix"
  rm "$som/prefix/$settings/GUIProfiles/link"
  fx_030 ok migrate
  fx_mac_driver y n n 1.5 >"$d/migrated.reg"
  check "migration applies keyboard and cursor settings" cmp "$d/migrated.reg" "$prefix/mac-driver.reg"
  fx_030 ok prepare-play
  check "legacy import never executes settings" test ! -e "$d/pwned"
  for pair in renderer=dx12 metalfx=quality fps_limit=40 vsync=0 physical_keyboard=0 metal_hud=1 debug_logging=1; do
    check "imported $pair" grep -Fxq "$pair" "$conf"
  done
  check "legacy overlay imported" grep -Fxq 'SWTOR_OVERLAY=cpu,draws:center:8,-20' "$som/env-arm64"
  check "only 12 current settings" test "$(wc -l <"$conf" | tr -d ' ')" = 12
  cp -R "$som/prefix" "$d/migrated"
  rm "$d/migrated/$settings/ContextError.ini"
  mv "$d/migrated/$user" "$d/migrated/drive_c/users/$USER"
  check "all settings and local files except ContextError.ini" diff -r "$d/migrated/drive_c/users" "$prefix/drive_c/users"
  echo keep >"$prefix/drive_c/users/$USER/backup.zip"
  cp -R "$prefix/drive_c/users" "$d/native"
  fx_030 ok prepare-play
  fx_030 ok repair
  check "Repair keeps the imported cursor size" cmp "$d/migrated.reg" "$prefix/mac-driver.reg"
  check "Play and Repair keep native settings and backups" diff -r "$d/native" "$prefix/drive_c/users"
  cp -R "$som/prefix/$user" "$prefix/$user"
  echo custom >"$native/client_settings.ini"
  echo custom >"$native/GUIProfiles/layout.xml"
  cp -R "$native" "$d/expected-settings"
  rm -r "$native/Keybindings"
  rm "$native/GUIProfiles/Écran large.xml" "$native/$state"
  cp -R "$native" "$d/partial-settings"
  mkdir "$d/outside"
  ln -s "$d/outside" "$native/Keybindings"
  fx_030 fail repair
  check "Repair never follows a linked destination" test ! -e "$d/outside/keys.xml"
  rm "$native/Keybindings"
  check "failed Repair rolls back additions" diff -r "$d/partial-settings" "$native"
  USER=../escape fx_030 fail repair
  fx_030 ok repair
  check "Repair fills only missing settings" diff -r "$d/expected-settings" "$native"
  fx_030 ok repair
  check "repeated Repair keeps custom files" diff -r "$d/expected-settings" "$native"
  check "Repair leaves the source intact" diff -r "$som/prefix/$user" "$prefix/$user"
  rm -rf "$som/gamemode"
  fx_030 ok rollback
  check "back to legacy" grep -Fxq legacy "$som/generation"
  fx_030 fail prepare-play
  check "rollback keeps legacy settings" cmp "$som/settings.conf" "$d/legacy/settings.conf"
  check "legacy wrappers restored exactly" diff -r "$bs" "$d/previous"
  check "legacy Game Mode bundle" diff -r "$som/gamemode" "$d/legacy/gamemode"
  mv "$prefix" "$d/first-prefix"
  mv "$som/prefix/$user" "$som/prefix/drive_c/users/Test Player"
  rm "$conf"
  printf '%s\n' vsync=on fpslimit=45 metalfx=performance >"$som/settings.conf"
  fx_030 ok migrate
  check "one custom profile becomes native" diff -r "$d/migrated/drive_c/users" "$prefix/drive_c/users"
  mv "$som/prefix/drive_c/users/Test Player" "$som/prefix/$user"
  check "imported metalfx=performance" grep -Fxq metalfx=performance "$conf"
  check "imported VSync on" grep -Fxq vsync=1 "$conf"
  check "imported DX9 cap" grep -Fxq fps_limit=40 "$conf"
  cp "$d/legacy/settings.conf" "$som/settings.conf"
  file=swtor-precompiled/Libraries/Wine/bin/wine-preloader
  echo update >>"$d/stock/$file"
  cp -p "$d/stock/$file" "$bs/$file"
  fx_030 ok prepare-play
  # A migration interrupted after replacing only the first preloader.
  cp -p "$som/rollback-03/wine64-preloader" "$wine/bin/"
  rm "$som/wine64-preloader.arm64.sha256"
  echo legacy >"$som/generation"
  fx_030 ok rollback
  mv "$prefix" "$d/custom-prefix"
  local existing="$som/prefix/drive_c/users/$USER/$localdata/swtor/settings"
  mkdir -p "$existing"
  echo custom >"$existing/client_settings.ini"
  fx_030 ok migrate
  check "migration fills gaps in an existing native profile" cmp "$som/prefix/$settings/$state" "$native/$state"
  check "migration keeps native graphics settings" grep -Fxq custom "$native/client_settings.ini"
  fx_030 ok rollback
  mv "$prefix" "$d/mixed-prefix"
  rm -r "$som/prefix/drive_c/users/$USER"
  mv "$som/prefix/$user" "$som/prefix/drive_c/users/First"
  cp -R "$som/prefix/drive_c/users/First" "$som/prefix/drive_c/users/Second"
  fx_030 ok migrate
  check "ambiguous profiles keep their names" eval '[ ! -e "$prefix/drive_c/users/$USER" ] &&
    [ -s "$prefix/drive_c/users/First/$localdata/swtor/settings/KeyBindings.ini" ] &&
    [ -s "$prefix/drive_c/users/Second/$localdata/swtor/settings/KeyBindings.ini" ]'
  mv "$som/prefix/drive_c/users/First" "$som/prefix/$user"
  mv "$som/prefix/drive_c/users/Second" "$d/second-profile"
  fx_030 ok uninstall
  for file in engine prefix env settings.conf install-manifest.json gamemode; do
    check "legacy $file untouched" diff -r "$som/$file" "$d/legacy/$file"
  done
  check "official install byte-for-byte" diff -r "$bs" "$d/stock"
  fx_030 ok install
  fx_030 ok uninstall
  check "reinstall preserves the old bundle" diff -r "$som/gamemode" "$d/legacy/gamemode"
  fx_030_external
}

fx_030_external() {
  local container link target op external="$d/External Disk" fault=""
  local -x ORIGINAL_STAT
  ORIGINAL_STAT=$(command -v stat)
  local -x PATH="$d/cross:$PATH"
  mkdir "$d/cross"
  cat >"$d/cross/ln" <<'STANDIN'
#!/bin/bash
case $1 in
  "$SWTOR_ON_MAC_ROOT/External Disk/"*) echo EXDEV >>"$SWTOR_ON_MAC_ROOT/moves"; exit 1 ;;
esac
exec /bin/ln "$@"
STANDIN
  cat >"$d/cross/cp" <<'STANDIN'
#!/bin/bash
case "$2:$3" in
  */old.*:"$SWTOR_ON_MAC_ROOT/External Disk/"*/bin/.stage.*)
    echo cancel >>"$SWTOR_ON_MAC_ROOT/moves"
    kill -TERM "$PPID" ;;
esac
exec /bin/cp "$@"
STANDIN
  cat >"$d/cross/stat" <<'STANDIN'
#!/bin/bash
if [ "$2" = %d ]; then
  shift 2
  for path in "$@"; do
    case $path in "$SWTOR_ON_MAC_ROOT/External Disk"*) echo 2 ;; *) echo 1 ;; esac
  done
  exit
fi
exec "$ORIGINAL_STAT" "$@"
STANDIN
  cat >"$d/cross/mv" <<'STANDIN'
#!/bin/bash
[ "$1" != -f ] || shift
case $2 in
  "$SWTOR_ON_MAC_ROOT/External Disk/"*/bin/*-preloader)
    [ "${1%/*}" = "${2%/*}" ] && [ -x "$1" ] && [ -s "$2" ] || exit 1
    echo rename >>"$SWTOR_ON_MAC_ROOT/moves" ;;
esac
exec /bin/mv -f "$@"
STANDIN
  chmod +x "$d/cross/"*
  for container in "$base/com.broadsword.swtor" "$bs" "$bs/swtor-precompiled"; do
    echo "== external ${container##*/}"
    rm -rf "${som:?}" "${bs:?}" "${cache:?}"
    cp -R "$d/legacy" "$som"
    cp -R "$d/previous" "$bs"
    mv "$container" "$external"
    ln -s "$external" "$container"
    fx_030 ok status
    : >"$d/moves"
    fault=hook
    fx_030 fail migrate
    if ! grep -Fxq '@error Injected hook failure' "$out"; then
      cat "$out"
      bad "external migration stopped before hook replacement"
      return
    fi
    check "external replace and undo rename next to the live slot" test "$(<"$d/moves")" = $'EXDEV\nrename\ncancel\nrename'
    check "external undo restores both wrappers without debris" diff -r "$d/previous" "$bs"
    fault=""
    for op in migrate repair prepare-play rollback; do fx_030 ok "$op"; done
    check "external rollback restores the old hook" diff -r "$d/previous" "$bs"
    fx_030 ok migrate
    for link in "$d/home/Library" "$base" "${wine%/*}" "$wine" "$wine/bin" "$wine/bin/wine64" "$wine/bin/wine-preloader" \
        "$wine/bin-real" "$wine/bin-real/wine64-preloader"; do
      mv "$link" "$d/linked"
      ln -s "$d/linked" "$link"
      fx_030 fail repair
      check "reject external inner link ${link##*/}" grep -Fxq '@error Unexpected symbolic link' "$out"
      rm "$link"
      mv "$d/linked" "$link"
    done
    # Apply the same launcher update as the stock snapshot.
    cp -p "$d/stock/swtor-precompiled/Libraries/Wine/bin/wine-preloader" "$wine/bin/"
    for op in prepare-play uninstall install uninstall; do fx_030 ok "$op"; done
    check "external uninstall restores stock without debris" diff -r "$d/stock" "$bs"
    rm "$container"
    mv "$external" "$container"
  done
  mv "$bs" "$external"
  mkdir -p "$d/"$'control\n'
  for target in / /usr /System "$d/missing" "$d/macho" "$d/"$'control\n'; do
    ln -s "$target" "$bs"
    fx_030 fail status
    check "reject unsafe game directory" grep -Fxq '@error Unexpected symbolic link' "$out"
    rm "$bs"
  done
  mv "$external" "$bs"
}
