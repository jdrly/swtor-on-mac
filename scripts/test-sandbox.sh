#!/bin/bash
# I exercise the packaged installer against copies of the official loader and preloaders.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/fixtures/lib.sh
. scripts/fixtures/arm64.sh
. scripts/fixtures/job-sandbox.sh
if under_job_runner; then owned_path SANDBOX "${SANDBOX:-}" || exit 64; fi
backend=$(cd "${1:-dist/SWTOR on Mac.app}/Contents/Resources/backend" && pwd)/main.sh
name="Star Wars - The Old Republic"
official="/Applications/$name.app"
relative="Library/Application Support/com.broadsword.swtor/$name/swtor-precompiled/Libraries/Wine"
stock="$HOME/$relative"
[ -x "$backend" ] && [ -d "$official" ] && [ -x "$stock/bin/wine64" ] || { echo "Missing launcher or official install" >&2; exit 1; }
if [ -n "${SANDBOX:-}" ]; then mkdir "$SANDBOX"; else SANDBOX=$(mktemp -d); fi
SANDBOX=$(cd "$SANDBOX" && pwd -P)
H=$SANDBOX/home
SOM="$H/Library/Application Support/SWTOR on Mac"
LOGS="$H/Library/Logs/SWTOR on Mac"
BS_WINE=$H/$relative
app="$SANDBOX/Applications/$name.app"
fail=0
cleanup() {
  local rc=$?
  if under_job_runner; then job_sandbox_end "$rc"
  elif [ "$rc" = 0 ] && [ -z "${KEEP:-}" ]; then rm -rf "$SANDBOX"
  else echo "Sandbox kept at $SANDBOX"; fi
}
trap cleanup EXIT
mkdir -p "$app/Contents/MacOS" "$BS_WINE/bin" "$H/Library/Caches"
cp "$official/Contents/Info.plist" "$app/Contents/"
exe=$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")
case "$exe" in ''|*/*) exit 1 ;; esac
sandbox_launcher "$app/Contents/MacOS/$exe"
for b in wine64 wine-preloader wine64-preloader; do
  src=$stock/bin/$b
  if grep -Eq 'SWTOR_ON_MAC_(ARM64_)?WRAPPER' "$src"; then src=$stock/bin-real/$b; fi
  file -b "$src" | piped '^Mach-O'
  cp -p "$src" "$BS_WINE/bin/$b"
done
cp -R "$BS_WINE" "$SANDBOX/stock"
export HOME=$H SWTOR_ON_MAC_ROOT=$SANDBOX SWTOR_ON_MAC_SETTLE=0
unset SWTOR_ON_MAC_DRY_RUN SWTOR_ON_MAC_COMPONENT_SOURCE SWTOR_ON_MAC_TEST_MACOS_VERSION
for command in install prepare-play repair; do "$backend" "$command"; done
"$backend" settings-set cursor_size 1.5
"$backend" settings-set overlay 1
"$backend" prepare-play
[ "$(grep -Fxc '"CursorScale"="1.5"' "$SOM/prefix-arm64/user.reg")" = 2 ]
[ "$(grep -Fxc '"CursorScaleFilter"="xbr"' "$SOM/prefix-arm64/user.reg")" = 2 ]
grep -Fxq 'SWTOR_OVERLAY=fps,frametime,draws,version:top-right:0,0' "$SOM/env-arm64"

# I exercise the installed hook and log header with stand-ins for the session and Wine.
engine=$SOM/engine-arm64
loader=$engine/wine.app/Contents/SharedSupport/wine/bin/wine
rm "$engine/hold-launcher" "$loader"
fx_hold "$engine/hold-launcher"
ln -s /usr/bin/true "$loader"
"$BS_WINE/bin/wine-preloader" wine64 "$SANDBOX/swtor.exe"
grep -Fxq 'SWTOR on Mac cursor size: 1.5x' "$LOGS/wine.log"
grep -Fxq 'SWTOR on Mac overlay: fps,frametime,draws,version at top-right +0,+0' "$LOGS/wine.log"
"$backend" uninstall
diff -r "$SANDBOX/stock" "$BS_WINE"
[ ! -e "$SOM/engine-arm64" ] && [ -d "$SOM/prefix-arm64/drive_c" ]
