#!/bin/bash
set -euo pipefail

out=${1:-.cache/launcher-kit-previews}
mkdir -p "$out"
out=$(cd "$out" && pwd -P)
cd "$(dirname "$0")/.."
app="dist/SWTOR on Mac.app/Contents/MacOS/SWTORonMac"
[ -x "$app" ] || ./build.sh
work=$(mktemp -d "${TMPDIR:-/var/tmp}/som-render.XXXXXX")
trap 'rm -rf "$work"' EXIT
"$app" --render "$work/previews"

for name in ready collecting ready-dx9 ready-dx12 install running settings-graphics settings-input settings-maintenance unsupported-macos min-ready; do
  [ -s "$work/previews/$name.png" ] || { echo "Missing $name.png" >&2; exit 1; }
done
cp "$work/previews/"*.png "$out/"
