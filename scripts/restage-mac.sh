#!/bin/bash
# I use the same component checks, launcher stamp and signing path as a fresh build.
set -euo pipefail
cd "$(dirname "$0")/.."
target="/Applications/SWTOR on Mac.app"
dry=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --target) target=$2; shift ;;
    --target=*) target=${1#*=} ;;
    --identity) export SWTOR_ON_MAC_SIGN_IDENTITY=$2; shift ;;
    --identity=*) export SWTOR_ON_MAC_SIGN_IDENTITY=${1#*=} ;;
    --dry-run) dry=1 ;;
    --help|-h) echo "usage: $0 [--identity id] [--dry-run] [--target path.app]"; exit 0 ;;
    -*) echo "Unknown option. For local components set SWTOR_ON_MAC_COMPONENTS_DIR." >&2; exit 2 ;;
    *) target=$1 ;;
  esac
  shift
done
src="dist/SWTOR on Mac.app"
[ -f "$target/Contents/Resources/app.properties" ] && [ -x "$target/Contents/MacOS/SWTORonMac" ] ||
  { echo "Missing target, run ./build.sh --install first" >&2; exit 1; }
if [ "$dry" = 1 ]; then echo "Would build with --fast --sign and restage $target"; exit 0; fi
./build.sh --fast --sign
if [ "$src" -ef "$target" ]; then exit 0; fi
work=$(mktemp -d "$target.restage.XXXXXX")
ditto "$src" "$work/new.app"
codesign --verify --deep --strict "$work/new.app"
mv "$target" "$work/previous.app"
mv "$work/new.app" "$target" || { mv "$work/previous.app" "$target"; exit 1; }
rm -rf "$work"
