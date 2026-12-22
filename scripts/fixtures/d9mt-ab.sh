# shellcheck shell=bash
# Development builds' d9mt A/B switches (scripts/d9mt-ab.sh) on a planted install: an env that
# reads d9mt-ab.env as a development build's does, in a sandbox root of its own, without the app,
# Wine or a game start. The checks read what the game would get, by sourcing that env. Fixture
# group d9mt-ab (scripts/test-fixtures.sh only) covers the air-legacy switch and its own caches,
# flush-cap-off, d9mt's switches that are off by default and Mullion's switches;
# the other switches are checked by scripts/test-sandbox.sh's section 4d on an installed
# development build. Sourced; check and its counters come from lib.sh.

# fx_ab [d9mt-ab.sh's arguments]: the script in the planted sandbox; FX_RC its exit status,
# $FX_AB_D/out.txt what it printed
fx_ab() {
  FX_RC=0
  SWTOR_ON_MAC_ROOT="$FX_AB_D/root" "$FX_AB_SCRIPT" "$@" >"$FX_AB_D/out.txt" 2>&1 || FX_RC=$?
}
# fx_ab_env <variable>: its value as the game gets it from the planted env, or <unset>
fx_ab_env() { ( set -a; . "$FX_AB_SOM/env"; set +a; eval "printf '%s' \"\${$1-<unset>}\"" ); }

# fx_d9mt_ab <d9mt-ab.sh> <folder>
fx_d9mt_ab() {
  local d=$2 c pair name all="" n
  FX_AB_SCRIPT=$1 FX_AB_D=$2
  FX_AB_SOM="$d/root/home/Library/Application Support/SWTOR on Mac"
  c="$d/root/home/Library/Caches/SWTOR on Mac/d9mt-ab"
  mkdir -p "$FX_AB_SOM"
  # (the lines som.sh's write_env gives a development build's env)
  printf 'D9MT_STATE_CACHE="%s"\n[ ! -f "%s" ] || . "%s"\n' "$d/usercache/d9mt/state" "$FX_AB_SOM/d9mt-ab.env" "$FX_AB_SOM/d9mt-ab.env" >"$FX_AB_SOM/env"

  fx_ab air-legacy
  check "d9mt-ab: air-legacy: the game gets D9MT_AIR_LEGACY=1, and the switch is named ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_ab_env D9MT_AIR_LEGACY)/$(fx_ab_env SWTOR_D9MT_AB)" = 1/air-legacy ]'
  check "d9mt-ab: air-legacy: a shader cache and pipeline archives of its own, in the sandbox's d9mt-ab/air-legacy" \
    eval '[ "$(fx_ab_env D9MT_AIR_CACHE)" = "$c/air-legacy/air-cache.sqlite3" ] && [ "$(fx_ab_env D9MT_PSO_ARCHIVE_DIR)" = "$c/air-legacy/pso" ]'
  check "d9mt-ab: air-legacy: the state cache stays the normal one" test "$(fx_ab_env D9MT_STATE_CACHE)" = "$d/usercache/d9mt/state"
  fx_ab
  check "d9mt-ab: the status names air-legacy and shows its three lines ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -qx "d9mt A/B switches for the next game start: air-legacy" "$d/out.txt" && [ "$(grep -c -e "^  D9MT_AIR_LEGACY=1$" -e "^  D9MT_AIR_CACHE=" -e "^  D9MT_PSO_ARCHIVE_DIR=" "$d/out.txt")" = 3 ]'

  # the game made its caches there; the next call keeps them, without the note for a cold name
  mkdir -p "$c/air-legacy/pso"
  echo kept >"$c/air-legacy/air-cache.sqlite3"
  fx_ab air-legacy air-legacy
  check "d9mt-ab: air-legacy again, its caches there: the same caches, kept, and no \"used before\" note ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && ! grep -q "used before" "$d/out.txt" && [ "$(cat "$c/air-legacy/air-cache.sqlite3")" = kept ] && [ "$(fx_ab_env D9MT_AIR_CACHE)" = "$c/air-legacy/air-cache.sqlite3" ]'
  check "d9mt-ab: air-legacy given twice: named once, one D9MT_AIR_LEGACY line" \
    eval '[ "$(fx_ab_env SWTOR_D9MT_AB)" = air-legacy ] && [ "$(grep -c "^D9MT_AIR_LEGACY=" "$FX_AB_SOM/d9mt-ab.env")" = 1 ]'

  fx_ab air-legacy cold=c1
  check "d9mt-ab: air-legacy cold=c1: the cold name's caches, D9MT_AIR_LEGACY=1 still ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_ab_env D9MT_AIR_LEGACY)" = 1 ] && [ "$(fx_ab_env D9MT_AIR_CACHE)" = "$c/c1/air-cache.sqlite3" ] && [ "$(fx_ab_env D9MT_PSO_ARCHIVE_DIR)" = "$c/c1/pso" ]'
  fx_ab cold=c2 air-legacy
  check "d9mt-ab: cold=c2 air-legacy, the other order: the cold name's caches too ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_ab_env D9MT_AIR_LEGACY)" = 1 ] && [ "$(fx_ab_env D9MT_AIR_CACHE)" = "$c/c2/air-cache.sqlite3" ] && [ "$(grep -c "^D9MT_AIR_CACHE=" "$FX_AB_SOM/d9mt-ab.env")" = 1 ]'
  fx_ab cold=c3
  check "d9mt-ab: cold=c3 alone: its caches as before, no D9MT_AIR_LEGACY ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_ab_env D9MT_AIR_LEGACY)" = "<unset>" ] && [ "$(fx_ab_env D9MT_AIR_CACHE)" = "$c/c3/air-cache.sqlite3" ]'
  fx_ab air-legacy
  fx_ab cold=air-legacy
  check "d9mt-ab: cold=air-legacy: refused, the folder is the switch's own, and the switches stay ($FX_RC)" \
    eval '[ "$FX_RC" = 2 ] && grep -q "cold=air-legacy: " "$d/out.txt" && [ "$(fx_ab_env SWTOR_D9MT_AB)" = air-legacy ]'
  fx_ab pfv
  check "d9mt-ab: pfv after air-legacy: no D9MT_AIR_LEGACY and d9mt's own caches again ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_ab_env D9MT_TEX_PFV)/$(fx_ab_env D9MT_AIR_LEGACY)/$(fx_ab_env D9MT_AIR_CACHE)/$(fx_ab_env D9MT_PSO_ARCHIVE_DIR)" = "1/<unset>/<unset>/<unset>" ]'

  # (the A/B for d9mt #222, whose swtor profile caps flushes: the app itself never sets it)
  fx_ab flush-cap-off
  check "d9mt-ab: flush-cap-off: the game gets D9MT_FLUSH_CAP=0 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_ab_env D9MT_FLUSH_CAP)/$(fx_ab_env SWTOR_D9MT_AB)" = 0/flush-cap-off ]'

  # Mullion's switches: the two safety switches on (off in the pinned build), and the MSAA
  # compression the pinned build has off turned on, each one's variable, named together
  fx_ab mullion-guard-static mullion-check-ranges mullion-msaa-compress
  check "d9mt-ab: Mullion's switches: the game gets each one's variable, and they are named ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_ab_env MULLION_D3D12_GUARD_STATIC_RANGES)/$(fx_ab_env MULLION_D3D12_CHECK_RANGES)/$(fx_ab_env MULLION_TEX_MSAA_COMPRESSION)" = 1/1/1 ] && [ "$(fx_ab_env SWTOR_D9MT_AB)" = "mullion-guard-static mullion-check-ranges mullion-msaa-compress" ]'
  fx_ab mullion-check-ranges
  check "d9mt-ab: mullion-check-ranges alone: the others unset again, the build's defaults ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_ab_env MULLION_D3D12_GUARD_STATIC_RANGES)/$(fx_ab_env MULLION_D3D12_CHECK_RANGES)/$(fx_ab_env MULLION_TEX_MSAA_COMPRESSION)" = "<unset>/1/<unset>" ]'
  # the allocator wait's switches: the fork removed MULLION_D3D12_RESET_WAITS (fork #50), so
  # both the old mullion-reset-waits and mullion-reset-waits-off are refused, the switches kept
  fx_ab mullion-reset-waits
  check "d9mt-ab: the old mullion-reset-waits is refused ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && grep -q "^Unknown switch: mullion-reset-waits$" "$FX_AB_D/out.txt"'
  fx_ab mullion-reset-waits-off
  check "d9mt-ab: mullion-reset-waits-off is refused, the fork has no MULLION_D3D12_RESET_WAITS any more, and the switches stay ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && grep -q "^Unknown switch: mullion-reset-waits-off$" "$FX_AB_D/out.txt" && [ "$(fx_ab_env SWTOR_D9MT_AB)" = mullion-check-ranges ] && [ "$(fx_ab_env MULLION_D3D12_RESET_WAITS)" = "<unset>" ]'
  # the present thread, on in the pinned build: mullion-present-off turns it off, and only it
  fx_ab mullion-present-off
  check "d9mt-ab: mullion-present-off: MULLION_PRESENT_THREAD=0, named, the safety switches unset ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_ab_env MULLION_PRESENT_THREAD)" = 0 ] && [ "$(fx_ab_env SWTOR_D9MT_AB)" = mullion-present-off ] && [ "$(fx_ab_env MULLION_D3D12_CHECK_RANGES)" = "<unset>" ]'
  fx_ab mullion-check-ranges
  check "d9mt-ab: without mullion-present-off: no MULLION_PRESENT_THREAD, the build's default ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_ab_env MULLION_PRESENT_THREAD)" = "<unset>" ]'

  # the switches that turn one variable on or off: each one alone, then all of them together
  while read -r name pair; do
    all="$all $name"
    fx_ab "$name"
    check "d9mt-ab: $name: the game gets $pair, and only that ($FX_RC)" \
      eval '[ "$FX_RC" = 0 ] && [ "$(fx_ab_env SWTOR_D9MT_AB)" = "$name" ] && [ "$(grep -v -e "^#" -e "^SWTOR_D9MT_AB=" "$FX_AB_SOM/d9mt-ab.env")" = "$pair" ] && [ "$(fx_ab_env "${pair%=*}")" = "${pair#*=}" ]'
  done <<'SWITCHES'
cs-queue-wake D9MT_CS_QUEUE_WAKE=1
cs-retry-append D9MT_CS_RETRY_APPEND=1
frame-lead=1 D9MT_LIMIT_FRAME_LEAD=1
cs-constants D9MT_CS_CONSTANTS=1
low-spin D9MT_LOW_SPIN=1
promotion D9MT_PROMOTION=1
present-deadline D9MT_PRESENT_DEADLINE=1
bulk-null-table D9MT_BULK_NULL_TABLE=1
release-array D9MT_RELEASE_ARRAY=1
present-fold-resolve D9MT_PRESENT_FOLD_RESOLVE=1
clear-visit-carry D9MT_CLEAR_VISIT_CARRY=1
exit-trace D9MT_EXIT_TRACE=1
overlay D9MT_OVERLAY=1
mullion-async-archive-off MULLION_D3D12_ASYNC_ARCHIVE=0
mullion-queue-residency-off MULLION_D3D12_QUEUE_RESIDENCY=0
mullion-skip-read-barriers MULLION_D3D12_SKIP_READ_BARRIERS=1
mullion-direct-present MULLION_D3D12_DIRECT_PRESENT=1
SWITCHES
  # shellcheck disable=SC2086
  fx_ab $all frame-lead=1
  check "d9mt-ab: all of them together, frame-lead=1 twice: each variable once ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_ab_env SWTOR_D9MT_AB)" = "${all# }" ] && [ "$(grep -c -e "^D9MT_" -e "^MULLION_" "$FX_AB_SOM/d9mt-ab.env")" = 17 ]'
  fx_ab frame-lead=3
  for n in "" 0 4 10 2x -1; do
    fx_ab "frame-lead=$n"
    check "d9mt-ab: frame-lead=$n: refused, d9mt takes 1 to 3, and the switches stay ($FX_RC)" \
      eval '[ "$FX_RC" = 2 ] && grep -q "a number of frames, 1 to 3$" "$d/out.txt" && [ "$(fx_ab_env D9MT_LIMIT_FRAME_LEAD)" = 3 ]'
  done
  fx_ab frame-lead=1 frame-lead=2
  check "d9mt-ab: two different frame-lead: refused, and the switches stay ($FX_RC)" \
    eval '[ "$FX_RC" = 2 ] && grep -q "^Only one frame-lead" "$d/out.txt" && [ "$(fx_ab_env D9MT_LIMIT_FRAME_LEAD)" = 3 ]'

  fx_ab air-legacy
  fx_ab reset
  check "d9mt-ab: reset after air-legacy: no switches, its caches stay for the next time ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ ! -e "$FX_AB_SOM/d9mt-ab.env" ] && [ "$(fx_ab_env D9MT_AIR_LEGACY)" = "<unset>" ] && [ "$(cat "$c/air-legacy/air-cache.sqlite3")" = kept ]'
  fx_ab reset --clean
  check "d9mt-ab: reset --clean: air-legacy's caches go with the other test caches ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ ! -e "$c" ] && [ -d "$FX_AB_SOM" ]'

  mkdir -p "$d/bin" "$d/bin-real"
  sed "s|@CONF@|$FX_AB_SOM/env|" "$REPO/src/wine-wrapper.sh" >"$d/bin/wrapper"
  printf '#!/bin/bash\nexit 0\n' >"$d/bin-real/hold-launcher"
  printf '#!/bin/bash\necho "$WINE_D3DX9_SKIP_EQUAL_SETS" >"$SWTOR_ENGINE/result"\n' >"$d/bin/wine"
  chmod +x "$d/bin/wine" "$d/bin-real/hold-launcher"
  printf 'SWTOR_ENGINE="%s"\nSWTOR_LOG_DIR="%s/logs"\nSWTOR_LOG_FILTER=.\n' "$d" "$d" >>"$FX_AB_SOM/env"
  local value
  for value in 0 1 PRIVATE_VALUE; do
    echo "WINE_D3DX9_SKIP_EQUAL_SETS=$value" >"$FX_AB_SOM/d9mt-ab.env"
    /bin/bash "$d/bin/wrapper" loader start.exe /exec swtor.exe -set username PRIVATE_ACCOUNT
    check "d9mt-ab: start.exe gets the validated equal-sets switch ($value)" \
      test "$(cat "$d/result")" = "$([ "$value" = 0 ] && echo 0 || echo 1)"
  done
  check "d9mt-ab: no invalid value or account in wrapper logs" eval '! grep -rE "PRIVATE_VALUE|PRIVATE_ACCOUNT" "$d/logs"'
  sed '/d9mt-ab.env/d' "$FX_AB_SOM/env" >"$d/release"
  mv "$d/release" "$FX_AB_SOM/env"
  echo WINE_D3DX9_SKIP_EQUAL_SETS=0 >"$FX_AB_SOM/d9mt-ab.env"
  WINE_D3DX9_SKIP_EQUAL_SETS=0 /bin/bash "$d/bin/wrapper" loader swtor.exe
  check "d9mt-ab: release ignores inherited and leftover overrides" test "$(cat "$d/result")" = 1
}
