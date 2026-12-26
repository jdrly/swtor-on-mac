#!/bin/bash
# I use the same component checks, launcher stamp and signing path as a fresh build.
set -euo pipefail

target="/Applications/SWTOR on Mac.app"
dry=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --target) [ "$#" -ge 2 ] || exit 2; target=$2; shift ;;
    --target=*) target=${1#*=} ;;
    --identity) [ "$#" -ge 2 ] || exit 2; export SWTOR_ON_MAC_SIGN_IDENTITY=$2; shift ;;
    --identity=*) export SWTOR_ON_MAC_SIGN_IDENTITY=${1#*=} ;;
    --dry-run) dry=1 ;;
    --help|-h) echo "usage: $0 [--identity id] [--dry-run] [--target path.app]"; exit 0 ;;
    -*) echo "Unknown option. For local components set SWTOR_ON_MAC_COMPONENTS_DIR." >&2; exit 2 ;;
    *) target=$1 ;;
  esac
  shift
done
while [ "${target%/}" != "$target" ]; do target=${target%/}; done
[ -n "$target" ] || exit 2
case "$target" in /*) ;; *) target="$PWD/$target" ;; esac
cd "$(dirname "$0")/.."
src="dist/SWTOR on Mac.app"
[ -f "$target/Contents/Resources/app.properties" ] && [ -x "$target/Contents/MacOS/SWTORonMac" ] ||
  { echo "Missing target, run ./build.sh --install first" >&2; exit 1; }
if [ "$dry" = 1 ]; then echo "Would build with --fast --sign and restage $target"; exit 0; fi
./build.sh --fast --sign
if [ "$src" -ef "$target" ]; then exit 0; fi
work=$(mktemp -d "$target.restage.XXXXXX")
cleanup() {
  trap '' HUP INT TERM
  if [ -d "$work/previous.app" ] && [ ! -e "$target" ]; then
    mv "$work/previous.app" "$target" || { echo "I kept the previous app in $work" >&2; return 1; }
  fi
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
ditto "$src" "$work/new.app"
codesign --verify --deep --strict "$work/new.app"
mv "$target" "$work/previous.app"
mv "$work/new.app" "$target"
