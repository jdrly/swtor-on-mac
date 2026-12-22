#!/bin/bash
# d9mt A/B switches for the next game starts, in development builds of SWTOR on Mac
# (Resources/d9mt-ab.sh; release builds have neither this script nor the line that reads its
# file). It writes ~/Library/Application Support/SWTOR on Mac/d9mt-ab.env, which a development
# build's env reads after its own settings (som.sh write_env), so Settings and Reinstall keep it.
# Each call sets exactly the switches it is given, the others go off; they stay until the next
# call. The game's wine.log names them in its second line ("d9mt-ab: ..."), and
# session-report.sh shows them with what d9mt says it does.
#
#   d9mt-ab.sh                    what the next game start gets
#   d9mt-ab.sh <switch>...        set exactly these switches
#   d9mt-ab.sh reset [--clean]    no switches (--clean: also delete the test caches below)
#
# Switches:
#   state-off     D9MT_STATE_CACHE=0: no pipeline state cache (no prewarm, nothing recorded)
#   pfv           D9MT_TEX_PFV=1: PixelFormatView on every texture (no lossless compression)
#   barrier-all   D9MT_PASS_BARRIER=all: the end-of-pass barrier before all stages
#   clear-keep    D9MT_CLEAR_DISCARD=0: a clear that ends a pass keeps the pass's stores
#   gpu-old       pfv barrier-all clear-keep: d9mt's GPU path as in SWTOR on Mac 0.1.0
#   vsync-off     DXVK_CONFIG d3d9.presentInterval=0 (vsync off, whatever Settings says)
#   repro         DXVK_CONFIG d3d9.reproducibleCommandStream=True (no implicit mid-frame
#                 submits: the split counters without them)
#   cap=<fps>     D9MT_FPS_CAP=<fps> (20-1000): d9mt's frame cap, as Settings' Frame Rate Limit
#                 sets it (that one wins while it is on)
#   cap-noalign   D9MT_FPS_CAP_ALIGN=0: the cap's timer only, presents not aligned to vsync
#   dxvkcap=<fps> DXVK_CONFIG d3d9.maxFrameRate=<fps>: DXVK's frame limiter (busy-waits the last
#                 4+ ms of every sleep), the cap before 0.1.3, for comparison
#   unwritten-off D9MT_UNWRITTEN_NULL=0: a texture sampled before its first write shows its
#                 memory again, as before d9mt #105 (the magenta icons on an M4)
#   pso-async     D9MT_PSO_ASYNC_FLUSH=1: d9mt writes its pipeline archive on a thread at a quiet
#                 moment instead of in the build that makes it due (d9mt #114); no archive write
#                 at exit, so the last pipelines of a session aren't kept
#   flush-cap     D9MT_FLUSH_CAP=1: weak flush hints don't submit a command buffer mid-frame
#                 (upstream DXVK's cap on tiling GPUs, d9mt #113); SWTOR's app profile has it on
#                 since d9mt #222, so this matters only under D9MT_APP_PROFILE=generic
#   flush-cap-off D9MT_FLUSH_CAP=0: no flush cap, over the app profile's (the A/B for #222)
#   compile-maxconc D9MT_COMPILE_MAXCONC=1: asks Metal to compile more pipelines at once
#                 (d9mt #117)
#   cold=<name>   an empty shader cache and pipeline archives of their own for this run, in
#                 ~/Library/Caches/SWTOR on Mac/d9mt-ab/<name> (D9MT_AIR_CACHE,
#                 D9MT_PSO_ARCHIVE_DIR): the game starts as after an update that changed
#                 d9mt's shader compiler. d9mt's own caches are not touched, and the state
#                 cache stays the normal one (add state-off for a run without it). A name
#                 that was used before is warm: take a new one for every cold run.
#   air-legacy    D9MT_AIR_LEGACY=1: d9mt writes the game's shaders in the AIR format it used
#                 before 0.1.8, for a Mac where the format of its macOS fails (d9mt #167). The
#                 run gets a shader cache and pipeline archives of its own, in
#                 ~/Library/Caches/SWTOR on Mac/d9mt-ab/air-legacy, or cold=<name>'s when that
#                 is given too. They are kept from start to start. On d9mt's own cache the
#                 switch would cost the compiled shaders twice, going on and going off: a
#                 cache file keeps one format's shaders and drops the other's. A d9mt before
#                 #167 (the pin of 0.1.7 and older) doesn't read the variable.
#
# d9mt's switches that are off by default, each turned on for an A/B (d9mt's
# docs/configuration.md describes them):
#   cs-queue-wake   D9MT_CS_QUEUE_WAKE=1: the command stream thread is woken only when its queues
#                 were empty
#   cs-retry-append D9MT_CS_RETRY_APPEND=1: a draw retried after a full chunk can batch with the
#                 next one
#   cs-constants    D9MT_CS_CONSTANTS=1: the command stream thread packs the vertex shader constants
#   bulk-null-table D9MT_BULK_NULL_TABLE=1: a new argument table's empty slots in one Wine call
#   release-array   D9MT_RELEASE_ARRAY=1: finished Metal objects released many to a Wine call
#   clear-visit-carry D9MT_CLEAR_VISIT_CARRY=1: a flush can be carried over a visit to other
#                 targets that only clears them
#   present-fold-resolve D9MT_PRESENT_FOLD_RESOLVE=1: the last render pass resolves a multisampled
#                 back buffer, not a pass of its own
#   frame-lead=<n>  D9MT_LIMIT_FRAME_LEAD=<n> (1-3): the most frames waiting for the GPU
#   low-spin        D9MT_LOW_SPIN=1: frame waits sleep and spin for 0.1 ms at most
#   promotion       D9MT_PROMOTION=1: frame pacing for ProMotion displays
#   present-deadline D9MT_PRESENT_DEADLINE=1: Metal is asked for the time each frame is shown
#   exit-trace      D9MT_EXIT_TRACE=1: the steps of the game's exit in /tmp/d9mt-exit-XXXXXX
#   overlay         D9MT_OVERLAY=1: d9mt's performance overlay
#
# Mullion's switches, for DirectX 12 on a Mullion driver (docs/settings.md). Two safety
# switches my fork's build has off until each is measured on a Mac; these turn one on for the
# next starts:
#   mullion-guard-static  MULLION_D3D12_GUARD_STATIC_RANGES=1: shaders keep the bounds checks
#                 of buffer views in static descriptor ranges (fork #16)
#   mullion-check-ranges  MULLION_D3D12_CHECK_RANGES=1: a copy, view, root view, descriptor
#                 index or ExecuteIndirect that runs past its resource is dropped or clamped
#                 (fork #20, #23, #25, #29-#31)
#   The shader cache keys on these two: the first start with one of them on converts the
#   game's shaders again.
# And the ones the pinned build has on; these turn one off, to compare against the code before it:
#   mullion-present-off   MULLION_PRESENT_THREAD=0: a present takes its drawable on the queue's
#                 commit thread again, as before fork #40, which brings back the ~1.2 s fence
#                 stall at a switch away from the game's Space (the DirectX 12 crash there)
#   mullion-msaa-compress  MULLION_TEX_MSAA_COMPRESSION=1: multisampled textures keep Metal's
#                 lossless compression before Apple10 (M1 to M4) again, as before fork #44
#   mullion-async-archive-off MULLION_D3D12_ASYNC_ARCHIVE=0: the pipeline archives are opened on
#                 demand, not on a compile thread
#   mullion-queue-residency-off MULLION_D3D12_QUEUE_RESIDENCY=0: a new allocation is added to the
#                 residency set at once, not queued
# Two more that are off by default; these turn one on:
#   mullion-skip-read-barriers MULLION_D3D12_SKIP_READ_BARRIERS=1: a barrier between two read
#                 states orders nothing
#   mullion-direct-present MULLION_D3D12_DIRECT_PRESENT=1: draws straight into a free drawable
#                 (not together with mullion-present-off)
#
# SWTOR_ON_MAC_ROOT=/abs/dir: a sandbox (as for som.sh).
set -euo pipefail
H="${SWTOR_ON_MAC_ROOT:+$SWTOR_ON_MAC_ROOT/home}"
H="${H:-$HOME}"
SOM="$H/Library/Application Support/SWTOR on Mac"
FILE="$SOM/d9mt-ab.env"
COLD="$H/Library/Caches/SWTOR on Mac/d9mt-ab"

usage() { sed -n '2,/^# SWTOR_ON_MAC_ROOT/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2; exit 2; }

# What the next game start gets
status() {
  if [ -f "$FILE" ]; then
    echo "d9mt A/B switches for the next game start: $(sed -n 's/^SWTOR_D9MT_AB="\(.*\)"$/\1/p' "$FILE")"
    grep -v -e '^#' -e '^SWTOR_D9MT_AB=' "$FILE" | sed 's/^/  /'
  else
    echo "d9mt A/B switches: none (the next game start runs as installed)"
  fi
  if [ ! -f "$SOM/env" ]; then
    echo "Note: SWTOR on Mac is not installed here ($SOM)."
  elif ! grep -qF 'd9mt-ab.env' "$SOM/env"; then
    echo "Note: the installed SWTOR on Mac does not read these switches (only development builds"
    echo "do): click Reinstall (or Update to ...) in a development build of the app first."
  fi
  if [ -d "$COLD" ] && [ -n "$(ls -A "$COLD" 2>/dev/null)" ]; then
    echo "Test caches: $(ls "$COLD" | tr '\n' ' ')($(du -sh "$COLD" 2>/dev/null | cut -f1); reset --clean deletes them)"
  fi
}

case "${1:-}" in
  "") status; exit 0 ;;
  -h|--help) usage ;;
  reset)
    case "${2:-}" in "") ;; --clean) rm -rf "$COLD"; echo "Deleted the test caches ($COLD)" ;; *) usage ;; esac
    rm -f "$FILE"
    status
    exit 0 ;;
esac

[ -d "$SOM" ] || { echo "SWTOR on Mac is not installed ($SOM)" >&2; exit 1; }
names="" vars="" config="" cold="" legacy=""
add() { case " $names " in *" $1 "*) ;; *) names="${names:+$names }$1" ;; esac; }
var() { case "$vars" in *"$1"*) ;; *) vars="$vars$1
" ;; esac; }
for a in "$@"; do
  case "$a" in
    state-off) add "$a"; var 'D9MT_STATE_CACHE=0' ;;
    pfv) add "$a"; var 'D9MT_TEX_PFV=1' ;;
    barrier-all) add "$a"; var 'D9MT_PASS_BARRIER=all' ;;
    clear-keep) add "$a"; var 'D9MT_CLEAR_DISCARD=0' ;;
    gpu-old) for s in pfv barrier-all clear-keep; do add "$s"; done
      var 'D9MT_TEX_PFV=1'; var 'D9MT_PASS_BARRIER=all'; var 'D9MT_CLEAR_DISCARD=0' ;;
    vsync-off) add "$a"; case "$config" in *presentInterval*) ;; *) config="${config:+$config;}d3d9.presentInterval=0" ;; esac ;;
    repro) add "$a"; case "$config" in *reproducible*) ;; *) config="${config:+$config;}d3d9.reproducibleCommandStream=True" ;; esac ;;
    cap=*|dxvkcap=*)
      n=${a#*=}
      case "$n" in ''|*[!0-9]*) echo "$a: a frame rate, 20 to 1000" >&2; exit 2 ;; esac
      [ "$n" -ge 20 ] && [ "$n" -le 1000 ] || { echo "$a: a frame rate, 20 to 1000" >&2; exit 2; }
      add "$a"
      case "$a" in
        cap=*) var "D9MT_FPS_CAP=$n" ;;
        *) case "$config" in *maxFrameRate*) ;; *) config="${config:+$config;}d3d9.maxFrameRate=$n" ;; esac ;;
      esac ;;
    cap-noalign) add "$a"; var 'D9MT_FPS_CAP_ALIGN=0' ;;
    unwritten-off) add "$a"; var 'D9MT_UNWRITTEN_NULL=0' ;;
    pso-async) add "$a"; var 'D9MT_PSO_ASYNC_FLUSH=1' ;;
    flush-cap|flush-cap-off)
      v=$([ "$a" = flush-cap ] && echo 1 || echo 0)
      case "$vars" in *"D9MT_FLUSH_CAP=$((1 - v))"*) echo "flush-cap and flush-cap-off: only one of them" >&2; exit 2 ;; esac
      add "$a"; var "D9MT_FLUSH_CAP=$v" ;;
    compile-maxconc) add "$a"; var 'D9MT_COMPILE_MAXCONC=1' ;;
    cs-queue-wake) add "$a"; var 'D9MT_CS_QUEUE_WAKE=1' ;;
    cs-retry-append) add "$a"; var 'D9MT_CS_RETRY_APPEND=1' ;;
    cs-constants) add "$a"; var 'D9MT_CS_CONSTANTS=1' ;;
    bulk-null-table) add "$a"; var 'D9MT_BULK_NULL_TABLE=1' ;;
    release-array) add "$a"; var 'D9MT_RELEASE_ARRAY=1' ;;
    clear-visit-carry) add "$a"; var 'D9MT_CLEAR_VISIT_CARRY=1' ;;
    present-fold-resolve) add "$a"; var 'D9MT_PRESENT_FOLD_RESOLVE=1' ;;
    frame-lead=*)
      n=${a#*=}
      case "$n" in [1-3]) ;; *) echo "$a: a number of frames, 1 to 3" >&2; exit 2 ;; esac
      case "$vars" in *D9MT_LIMIT_FRAME_LEAD=$n*) ;; *D9MT_LIMIT_FRAME_LEAD=*) echo "Only one frame-lead=<n> at a time" >&2; exit 2 ;; esac
      add "$a"; var "D9MT_LIMIT_FRAME_LEAD=$n" ;;
    low-spin) add "$a"; var 'D9MT_LOW_SPIN=1' ;;
    promotion) add "$a"; var 'D9MT_PROMOTION=1' ;;
    present-deadline) add "$a"; var 'D9MT_PRESENT_DEADLINE=1' ;;
    exit-trace) add "$a"; var 'D9MT_EXIT_TRACE=1' ;;
    overlay) add "$a"; var 'D9MT_OVERLAY=1' ;;
    cold=*)
      n=${a#cold=}
      case "$n" in ''|*[!A-Za-z0-9._-]*|.*) echo "cold=<name>: letters, digits, . _ - only" >&2; exit 2 ;; esac
      [ "$n" != air-legacy ] || { echo "cold=air-legacy: that folder is the air-legacy switch's own, take another name" >&2; exit 2; }
      [ -z "$cold" ] || [ "$cold" = "$n" ] || { echo "Only one cold=<name> at a time" >&2; exit 2; }
      cold=$n; add "$a" ;;
    air-legacy) add "$a"; var 'D9MT_AIR_LEGACY=1'; legacy=1 ;;
    mullion-guard-static) add "$a"; var 'MULLION_D3D12_GUARD_STATIC_RANGES=1' ;;
    mullion-check-ranges) add "$a"; var 'MULLION_D3D12_CHECK_RANGES=1' ;;
    mullion-msaa-compress) add "$a"; var 'MULLION_TEX_MSAA_COMPRESSION=1' ;;
    mullion-present-off) add "$a"; var 'MULLION_PRESENT_THREAD=0' ;;
    mullion-async-archive-off) add "$a"; var 'MULLION_D3D12_ASYNC_ARCHIVE=0' ;;
    mullion-queue-residency-off) add "$a"; var 'MULLION_D3D12_QUEUE_RESIDENCY=0' ;;
    mullion-skip-read-barriers) add "$a"; var 'MULLION_D3D12_SKIP_READ_BARRIERS=1' ;;
    mullion-direct-present) add "$a"; var 'MULLION_D3D12_DIRECT_PRESENT=1' ;;
    *) echo "Unknown switch: $a" >&2; usage ;;
  esac
done
if [ -n "$cold" ] && [ -e "$COLD/$cold" ]; then
  echo "Note: $COLD/$cold was used before, so it is not cold any more (take a new name, or reset --clean)."
fi
# The run's own shader cache and pipeline archives: cold=<name>'s, else air-legacy's (kept from
# start to start, so no note for a folder that is there)
own=$cold
[ -n "$own" ] || [ -z "$legacy" ] || own=air-legacy

tmp="$FILE.new.$$"
{
  echo "# d9mt A/B switches for the next game starts, set by d9mt-ab.sh on $(date '+%Y-%m-%d %H:%M')."
  echo "# The env of a development build reads this file; d9mt-ab.sh reset removes it."
  echo "SWTOR_D9MT_AB=\"$names\""
  printf '%s' "$vars"
  [ -z "$config" ] || echo "DXVK_CONFIG=\"$config\""
  if [ -n "$own" ]; then
    echo "D9MT_AIR_CACHE=\"$COLD/$own/air-cache.sqlite3\""
    echo "D9MT_PSO_ARCHIVE_DIR=\"$COLD/$own/pso\""
  fi
} >"$tmp"
mv -f "$tmp" "$FILE"
status
echo "They take effect the next time the game starts."
