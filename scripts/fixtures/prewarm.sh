# shellcheck shell=bash
# shellcheck disable=SC2154,SC2034 # I share the backend fixture's sandbox and settings.
fx_prewarm() {
  local dir=$bs/game/swtor/retailclient stamp=$cache/d9mt/.prewarm-stamp helper=$som/prefix-prewarm-arm64
  local runtime=$som/engine-arm64/wine.app/Contents/SharedSupport/wine
  local tool=d9mt/aarch64-windows/d9mt-prewarm.exe code p pid i
  local -x SWTOR_ON_MAC_TEST_BUILD=fixture SWTOR_PREWARM_SKIP=$d/skip
  cc -Wall -Werror -I src/helpers/hold-launcher -x c -o "$d/mock-hold" - <<'C'
#include "prewarm.h"
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
    if (argc == 4 && !strcmp(argv[1], "game")) {
        int lease = game_lease(argv[2]);
        if (lease < 0 || !(fcntl(lease, F_GETFD) & FD_CLOEXEC)) return 1;
        fclose(fopen(argv[3], "w"));
        for (int i = 0; i < 500 && !access(argv[3], F_OK); i++) usleep(10000);
        return 0;
    }
    return prewarm(argv[2], argv[3], argv + 4);
}
C
  cat >"$d/mock-server" <<'STUB'
#!/bin/bash
[ "$WINEPREFIX" = "$HOME/Library/Application Support/SWTOR on Mac/prefix-prewarm-arm64" ] || exit 1
case "$1" in
  -w) if [ -e "$HOME/stuck" ]; then exec sleep 30; fi; echo waited >>"$HOME/waits" ;;
  -k) rm "$HOME/stuck" ;;
  *) exit 1 ;;
esac
STUB
  cat >"$d/mock-prewarm" <<'STUB'
#!/bin/bash
set -eu
echo called >>"$HOME/preps"
[ -z "${!FEX_*}${!WINE_HEAT_*}" ]
som="$HOME/Library/Application Support/SWTOR on Mac"
cache="$HOME/Library/Caches/SWTOR on Mac/arm64/d9mt"
dir="$HOME/Library/Application Support/com.broadsword.swtor/Star Wars - The Old Republic/game/swtor/retailclient"
[ "$WINEPREFIX" = "$som/prefix-prewarm-arm64" ]
[ "$WINEDLLOVERRIDES" = 'd3d9=n,b;winecoreaudio.drv=d' ]
[ "$D9MT_APP_PROFILE" = swtor ]
[ "$D9MT_STATE_CACHE" = "$cache/state/swtor.exe.d9mtstate" ]
[ "$D9MT_STATE_CACHE_SEED" = "$som/engine-arm64/d9mt/swtor-seed-common.d9mtstate" ]
[ "$D9MT_PSO_ARCHIVE_DIR" = "$cache/pso" ]
[ "$D9MT_AIR_CACHE" = "$cache/air-cache.sqlite3" ]
[ "$DXVK_CONFIG" = 'd3d9.presentInterval=0;d3d9.allowOutOfRangeVsDefs=True' ]
[ "$#" = 6 ] && [ "$1" = "$som/engine-arm64/d9mt/d9mt-prewarm.exe" ] && [ "$2:$3:$5" = --progress:--input:--input ] || exit 1
dir=$(cd -P "$dir" && pwd -P)
[ "$4" = "$dir/shaders/shaders.bin" ]
[ "$6" = "$dir/swtor.exe" ]
echo '@error untrusted'
printf 'PROGRESS 1 2\r\n'
touch "$D9MT_AIR_CACHE"
code=$(cat "$HOME/code")
case "$code" in
  crash) kill -KILL $$ ;;
  wait|ignore)
    if [ "$code" = wait ]; then trap 'exit 5' INT; else trap '' INT; fi
    touch "$HOME/running"
    for ((i=0;i<400;i++)); do sleep 0.02; done
    exit 1 ;;
  bad) air=0; code=0 ;;
  *) air=1 ;;
esac
echo "RESULT total=2 completed=2 failed=0 skipped=0 unavailable=0 archive=1 air=$air"
exit "$code"
STUB
  chmod +x "$d/mock-server" "$d/mock-prewarm"
  echo fixture >"$payload/$tool"
  fx_030 fail repair
  check "unlisted helper refused" grep -Fxq '@error DX9 helper mismatch' "$out"
  "$BASH" scripts/stage-components.sh --after-signing "$payload"
  fx_030 ok repair
  check "helper installed" grep -Fxq "$(som_sha256_file "$payload/$tool")  ./d9mt/d9mt-prewarm.exe" "$som/manifest-arm64.sha256"
  mkdir -p "$dir/shaders"
  echo input >"$dir/shaders/shaders.bin"
  echo input >"$dir/swtor.exe"
  echo 0 >"$d/home/code"
  fx_030 ok prepare-play
  check "DX12 skips" test ! -e "$d/home/preps"
  fx_030 ok settings-set renderer dx9
  fx_030 ok prepare-play --skip-prewarm
  mv "$bs" "$d/External Game"
  ln -s "$d/External Game" "$bs"
  for p in "$dir/swtor.exe" "$dir/shaders/shaders.bin" "$dir/shaders"; do
    mv "$p" "$d/input"
    ln -s "$d/input" "$p"
    fx_030 ok prepare-play
    rm "$p"
    mv "$d/input" "$p"
  done
  "$d/mock-hold" game "$runtime" "$d/live" &
  pid=$!
  for ((i=0;i<100;i++)); do [ ! -e "$d/live" ] || break; sleep 0.01; done
  fx_030 ok prepare-play
  rm "$d/live"
  wait "$pid"
  check "Skip, linked files and live game prevent prep" test ! -e "$d/home/preps"
  cp -R "$prefix" "$d/before"
  fx_030 ok prepare-play
  check "shader progress" grep -Fxq '@progress 0.500000 Optimizing shaders (1/2)' "$out"
  check "cold success on a linked game folder" test -s "$stamp"
  rm "$bs"
  mv "$d/External Game" "$bs"
  fx_030 ok prepare-play
  (
    export SWTOR_ON_MAC_ROOT=$d SWTOR_ON_MAC_COMPONENT_SOURCE=$payload
    BACKEND=${main%/*}
    . "$BACKEND/lib/paths.sh"
    . "$BACKEND/lib/protocol.sh"
    . "$BACKEND/lib/prewarm.sh"
    renderer=dx9 vsync=0 WORK=$d
    cp "$MANIFEST" "$WORK/hashes"
    TIMEFORMAT='%R'
    { time prewarm; } 2>"$d/time"
  )
  check "warm stamp under 50 ms ($(cat "$d/time") s)" awk '$1+0 < 0.050 {ok=1} END {exit !ok}' "$d/time"
  check "warm stamp skips" test "$(grep -c called "$d/home/preps")" = 1
  SWTOR_ON_MAC_TEST_BUILD=updated
  fx_030 ok prepare-play
  echo patch >>"$dir/shaders/shaders.bin"
  fx_030 ok prepare-play
  check "build and file changes each invalidate" test "$(grep -c called "$d/home/preps")" = 3
  for code in 1 2 3 4 5 6 crash bad; do
    SWTOR_ON_MAC_TEST_BUILD=build-$code
    echo "$code" >"$d/home/code"
    : >"$d/home/preps"
    fx_030 ok prepare-play
    fx_030 ok prepare-play
    check "$code still ready" grep -q '^@ready broadsword-mac ' "$out"
    check "$code leaves no stamp" test ! -e "$stamp"
    i=1
    if [ "$code" = 5 ]; then i=2; fi
    check "$code retry policy" test "$(grep -c called "$d/home/preps")" = "$i"
  done
  echo wait >"$d/home/code"
  SWTOR_ON_MAC_TEST_BUILD=cancel
  touch "$d/home/stuck"
  for code in skip game; do
    rm -f "$d/home/running" "$d/home/waits"
    fx_030 ok prepare-play &
    pid=$!
    for ((i=0;i<300;i++)); do [ ! -e "$d/home/running" ] || break; sleep 0.01; done
    check "prep started" test -e "$d/home/running"
    if [ "$code" = skip ]; then touch "$d/skip"
    else
      "$d/mock-hold" game "$runtime" "$d/live" &
      local player=$!
      for ((i=0;i<900;i++)); do [ ! -e "$d/live" ] || break; sleep 0.01; done
      check "server joined before game" test -s "$d/home/waits"
      rm "$d/live"
      wait "$player"
    fi
    wait "$pid"
    check "$code waits before Play" test -s "$d/home/waits"
    check "$code continues" grep -q '^@ready broadsword-mac ' "$out"
    check "$code leaves no attempt" test ! -e "$cache/d9mt/.prewarm-attempt"
    echo ignore >"$d/home/code"
    rm -f "$d/skip"
  done
  check "prep leaves player prefix intact" diff -r "$prefix" "$d/before"
  fx_030 ok settings-set renderer dx12
  rm -r "$bs/game/swtor"
  rm "$payload/$tool"
  "$BASH" scripts/stage-components.sh --after-signing "$payload"
  fx_030 ok repair
  check "repair removes helper prefix" test ! -e "$helper"
}
