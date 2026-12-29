#!/bin/bash
set -euo pipefail

out=${1:-}
case "$out" in ""|/*) ;; *) out="$PWD/$out" ;; esac
cd "$(dirname "$0")/.."
out=${out:-.cache/launcher-kit-previews}
mkdir -p "$out"
app="dist/SWTOR on Mac.app/Contents/MacOS/SWTORonMac"
[ -x "$app" ] || ./build.sh
work=$(mktemp -d "${TMPDIR:-/var/tmp}/som-render.XXXXXX")
trap 'rm -rf "$work"' EXIT
"$app" --render "$work/previews"

for name in scan missing retry installing installError legacy upgrade starting shaders minimumShaders blocked repair fixed broken \
            resetAsk reset rollbackAsk rollback uninstallAsk remove check offer update restart later updated current offline \
            legacyTools social legal patch launcher license runningSettings minimumGraphics ready collecting ready-dx9 ready-dx12 install running settings-graphics settings-input settings-maintenance unsupported-macos min-ready; do
  [ -s "$work/previews/$name.png" ] || { echo "Missing $name.png" >&2; exit 1; }
done
cp "$work/previews/"*.png "$out/"
