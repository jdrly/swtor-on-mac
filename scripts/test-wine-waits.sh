#!/bin/bash
# test-wine-waits.sh: what the app's ntdll and Mac driver no longer wait or call the system for,
# without Wine or AppKit. Cuts the plain C between "begin" and "end" markers out of the patches
# and builds the tests against it:
#   scripts/msync-waits-test.c  patches/ntdll-msync-waits.patch: no wake is lost when a semaphore
#                               release leaves out its wake call (threads, two processes, a wait on
#                               two semaphores), and only a wait that sleeps reads the clock
#   scripts/raw-mouse-test.c    patches/winemac-swtor-mouse.patch: when SetCursorPos returns without
#                               the main thread, the RAWMOUSE line's numbers, GetCursorPos's
#                               coordinates off the main thread
# Then builds each with one thing broken at a time (-DSTUB_*), which must fail.
#
#   scripts/test-wine-waits.sh     CC: the C compiler (default clang)
#                                  SANITIZE=thread (or address,undefined): a sanitizer for the
#                                  runs that must pass
# Needs only a C compiler.
# Exit status: 0 all passed; 1 a check failed, or a stub passed; 70 the build failed.
set -u
cd "$(dirname "$0")/.." || exit 70
CC=${CC:-clang}
work=$(mktemp -d "${TMPDIR:-/tmp}/wine-waits.XXXXXX") || exit 70
trap 'rm -rf "$work"' EXIT

cut_block() { # <patch> <marker>
  awk -v m="$2" 'index($0, "+/* ---------- " m ": begin") == 1 { on = 1 }
    on { l = $0; sub(/^\+/, "", l); print l }
    index($0, "+/* ---------- " m ": end") == 1 { if (on) ended = 1; on = 0 }
    END { exit !ended }' "$1" ||
    { echo "the \"$2\" block is not in $1" >&2; exit 70; }
}
cut_block patches/ntdll-msync-waits.patch "msync waits" >"$work/msync_waits.h" || exit 70
{ cut_block patches/winemac-swtor-mouse.patch "raw mouse decisions" &&
  cut_block patches/winemac-swtor-mouse.patch "raw mouse statistics"; } >"$work/raw_mouse.h" || exit 70

run() { # <test> <name> <expect: pass|fail> [cflags...]
  local src=$1 name=$2 expect=$3 out
  shift 3
  "$CC" -std=gnu11 -O2 -Wall -Wextra -Werror -I"$work" "$@" -o "$work/$name" "scripts/$src.c" -lpthread -lm ||
    { echo "$name: build failed" >&2; exit 70; }
  if out=$("$work/$name" 2>&1); then
    if [ "$expect" = pass ]; then printf '%s\n' "$out" | tail -n 1
    else echo "control $name passed, but must fail" >&2; return 1; fi
  elif [ "$expect" = fail ] && grep -q '^FAIL ' <<<"$out"; then
    echo "control $name fails as it must ($(grep -m 1 '^FAIL ' <<<"$out"))"
  else printf '%s\n' "$name:" "$out" >&2; return 1; fi
}
rc=0
failed() { [ "$1" = 70 ] && exit 70; rc=1; }
controls() { # <test> <stub>...: side by side, as a lost wake is only a wait for the watchdog
  local src=$1 pids="" s p
  shift
  for s in "$@"; do
    ( trap - EXIT; run "$src" "$s" fail "-DSTUB_$s" -DWATCHDOG_S=2 ) & pids="$pids $!"
  done
  for p in $pids; do wait "$p" || failed $?; done
}
san=()
[ -z "${SANITIZE:-}" ] || san=(-g "-fsanitize=$SANITIZE")

( trap - EXIT; run msync-waits-test msync-waits pass ${san[@]+"${san[@]}"} ) || failed $?
( trap - EXIT; run raw-mouse-test raw-mouse pass ${san[@]+"${san[@]}"} ) || failed $?
controls msync-waits-test SKIP_SLEEPER_COUNT READ_SLEEPERS_FIRST IGNORE_REFCOUNT DROP_SERVER_MESSAGE
controls msync-waits-test ALWAYS_WAKE CLOCK_FIRST
controls raw-mouse-test ALWAYS_WAIT NEVER_CENTRED NO_TOP_OFFSET
exit "$rc"
