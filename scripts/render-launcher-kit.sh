#!/bin/bash
set -euo pipefail

out=${1:-.cache/launcher-kit-previews}
mkdir -p "$out"
out=$(cd "$out" && pwd -P)
cd "$(dirname "$0")/.."
# shellcheck source=scripts/cache-env.sh
. scripts/cache-env.sh
kit=$(som_ensure_kit)
work=$(mktemp -d "${TMPDIR:-/var/tmp}/som-render.XXXXXX")
trap 'rm -rf "$work"' EXIT
resources="$work/Resources"
mkdir -p "$resources/Licenses" "$resources/Fonts" "$work/previews"
cp "$kit/Resources/Fonts/"BarlowCondensed-{Bold.ttf,OFL.txt} "$resources/Fonts/"
cp -R src/assets/launcher/Art "$resources/"
cp LICENSE "$resources/Licenses/SWTOR-on-Mac-LICENSE.txt"
cp "$kit/LICENSE" "$resources/Licenses/Launcher-Kit-LICENSE.txt"

sources=()
for list in standalone-base-sources.list launcher-sources.list; do
  while IFS= read -r file || [ -n "$file" ]; do
    sources+=("$kit/Sources/$file")
  done <"$kit/$list"
done
swiftc -j 4 -parse-as-library -target arm64-apple-macos15.0 \
  -strict-concurrency=complete -swift-version 6 -warnings-as-errors \
  "${sources[@]}" src/native/launcher/*.swift -o "$work/render"
ONMAC_KIT_RESOURCES="$resources" "$work/render" --render "$work/previews"

for name in ready-dx9 ready-dx12 install running settings-graphics settings-input settings-maintenance unsupported-macos min-ready; do
  [ -s "$work/previews/$name.png" ] || { echo "Missing $name.png" >&2; exit 1; }
done
cp "$work/previews/"*.png "$out/"
