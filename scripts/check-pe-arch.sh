#!/bin/bash
# Checks that Windows binaries (PE) have the architecture the game's Wine needs, so a 32-bit
# d3d9.dll can't ship again: the 64-bit swtor.exe then ends at once (Wine's exit status 53).
# Reads the COFF header's Machine field with od: no mingw or objdump, on macOS and Linux.
#
#   scripts/check-pe-arch.sh <x86_64|i386> <file>...
#   scripts/check-pe-arch.sh --app <path/to/SWTOR on Mac.app>    every PE the app bundles
#
# Exit status: 0 all as expected; 1 a file is missing, not a PE or of another architecture;
# 64 usage.
set -euo pipefail

usage() { echo "usage: $0 <x86_64|i386> <file>... | --app <app>" >&2; exit 64; }

# bytes <file> <offset> <count>: in decimal, on one line (nothing past the file's end)
bytes() { od -An -v -tu1 -j "$2" -N "$3" "$1" 2>/dev/null | tr -s ' \n' ' ' || true; }

# pe_machine <file>: its Machine field as 0x%04x; status 1 if it isn't a PE
pe_machine() {
  local a b c d e f
  read -r a b c d <<<"$(bytes "$1" 60 4)"
  [ -n "$d" ] || return 1
  read -r a b c d e f <<<"$(bytes "$1" $((a + b * 256 + c * 65536 + d * 16777216)) 6)"
  [ "$a $b $c $d" = "80 69 0 0" ] && [ -n "$f" ] || return 1
  printf '0x%04x\n' $((e + f * 256))
}

bad=0
# check_pe <x86_64|i386> <file>...
check_pe() {
  local arch=$1 want machine f
  shift
  case "$arch" in x86_64) want=0x8664 ;; i386) want=0x014c ;; *) usage ;; esac
  for f in "$@"; do
    if [ ! -f "$f" ]; then
      echo "PE architecture: missing $f" >&2; bad=1
    elif ! machine=$(pe_machine "$f"); then
      echo "PE architecture: $f is not a PE file" >&2; bad=1
    elif [ "$machine" != "$want" ]; then
      case "$machine" in 0x8664) machine="x86_64 ($machine)" ;; 0x014c) machine="i386 ($machine)" ;; esac
      echo "PE architecture: $f is $machine, must be $arch ($want)" >&2; bad=1
    fi
  done
}

[ $# -ge 2 ] || usage
if [ "$1" = --app ]; then
  [ $# = 2 ] || usage
  R="$2/Contents/Resources"
  check_pe x86_64 "$R/d9mt/d3d9.dll" "$R/d9mt/winemetal.dll" "$R/wine/x86_64-windows/winemac.drv" \
    "$R/wine/x86_64-windows/d3dx9_43.dll" "$R/mullion/x86_64-windows/"*.dll
  check_pe i386 "$R/wine/i386-windows/winemac.drv"
else
  check_pe "$@"
fi
exit "$bad"
