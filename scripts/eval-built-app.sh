#!/bin/bash
set -euo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd -P)
die() { echo "eval-built-app: $*" >&2; exit 1; }
usage() { die "usage: $0 [--skip-wine] [--allow-standin] [--mach9-dir DIR] <SWTOR on Mac.app>"; }

skip=0 allow=0 mock=""
while [ "$#" -gt 1 ]; do
  case "$1" in
    --skip-wine) skip=1 ;;
    --allow-standin) allow=1 ;;
    --mach9-dir) [ -n "$2" ] || usage; mock=$2; shift ;;
    *) usage ;;
  esac
  shift
done
[ "$#" = 1 ] && [ -d "$1/Contents" ] || usage
app=$(cd "$1" && pwd -P)
resources=$app/Contents/Resources
source=$resources/components-arm64
launcher=$app/Contents/MacOS/SWTORonMac
[ -f "$launcher" ] && [ -x "$launcher" ] || die "missing executable SWTORonMac"
python3 -I - "$app/Contents/Info.plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], 'rb') as f:
    version = plistlib.load(f).get('CFBundleShortVersionString')
if not isinstance(version, str) or not version.strip():
    sys.exit('missing CFBundleShortVersionString')
print('SWTOR on Mac', version)
PY
darwin=0
if [ "$(uname -s)" = Darwin ]; then
  darwin=1
  codesign --verify --deep --strict "$app"
  symbols=$(nm "$launcher") || die "cannot inspect launcher symbols"
  [[ $symbols != *SWTORModelTests* ]] || die "SWTORModelTests in launcher"
  echo "ok signature and launcher symbols"
else
  echo "SKIP signature and launcher symbols (macOS only)"
fi
if [ -e "$source/STANDIN" ]; then
  [ "$allow" = 1 ] || die "STANDIN components"
  [ "$skip" = 1 ] || [ -n "$mock" ] || die "use --skip-wine with STANDIN components"
  echo "SKIP engine and Objective-C metadata (STANDIN)"
fi
"$BASH" "$here/stage-components.sh" --verify-bundle "$source"
cmp -s "$source/VERSION" "$resources/prebuilt.lock" || die "installer lock differs from VERSION"
echo "ok component lock and manifest"
if [ "$skip" = 1 ]; then echo "SKIP Wine handshake (--skip-wine)"; exit 0; fi
[ "$darwin" = 1 ] || [ -n "$mock" ] || die "Wine requires macOS (use --skip-wine for static checks)"

# I bound cleanup too, even if a broken loader leaves a server behind.
bounded() {
  python3 -I - "$@" <<'PY'
import os, signal, subprocess, sys
def interrupted(sig, frame):
    sys.exit(128 + sig)

for sig in (signal.SIGHUP, signal.SIGINT, signal.SIGTERM):
    signal.signal(sig, interrupted)
p = subprocess.Popen(sys.argv[2:], stdin=subprocess.DEVNULL, start_new_session=True)
try:
    sys.exit(p.wait(timeout=int(sys.argv[1])))
except subprocess.TimeoutExpired:
    sys.exit('Wine timed out')
finally:
    if p.poll() is None:
        os.killpg(p.pid, signal.SIGKILL)
        p.wait()
PY
}
tmp=$(mktemp -d /tmp/som-eval.XXXXXX)
server=""
cleanup() {
  trap '' HUP INT TERM
  if [ -n "$server" ]; then bounded 5 "${isolated[@]}" "$server" -k >/dev/null 2>&1 || true; fi
  rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
tree=$tmp/engine
if [ -n "$mock" ]; then
  mkdir "$tree"
  echo "Using fixture wine.app from --mach9-dir"
  cp -RP "$mock/wine.app" "$tree/"
else
  # shellcheck source=scripts/cache-env.sh
  . "$here/cache-env.sh"
  HOME=$tmp TMPDIR=$tmp "$BASH" "$here/stage-components.sh" --mach9 "$source/VERSION" "$tmp/mach9"
  mv "$tmp/mach9/wine" "$tree"
fi
cd "$tmp"
runtime=$tree/wine.app/Contents/SharedSupport/wine
lib=$runtime/lib/wine
dst=$lib/dxgi/dxmt
# I only overlay a private copy. A linked directory must never redirect writes outside it.
python3 -I - "$tree" <<'PY'
import os, sys
tree = os.path.realpath(sys.argv[1])
if os.path.islink(sys.argv[1]):
    sys.exit('linked engine tree')
for root, dirs, files in os.walk(tree):
    for name in dirs + files:
        path = os.path.join(root, name)
        if os.path.islink(path) and not os.path.realpath(path).startswith(tree + '/'):
            sys.exit('link outside staged engine')
PY
# I mirror stage_components in src/backend/lib/components.sh, including the split Metal bridges.
rm -f "$dst/aarch64-unix/winemetal.so"
install -m 755 "$source/wine/ntdll/ntdll.so" "$source/wine/macdrv/winemac.so" \
  "$source/fex/aarch64-unix/libarm64ecfex.so" "$source/d9mt/aarch64-unix/d9mtmetal.so" "$lib/aarch64-unix/"
install -m 644 "$source/wine/d3dx9/d3dx9_43.dll" "$source/wine/kernel32/kernel32.dll" \
  "$source/fex/aarch64-windows/libarm64ecfex.dll" \
  "$source/d9mt/aarch64-windows/d9mtmetal.dll" "$lib/aarch64-windows/"
install -m 644 "$source/fex/aarch64-windows/libarm64ecfex.dll" "$lib/aarch64-windows/xtajit64.dll"
install -m 644 "$source/d9mt/aarch64-windows/d3d9.dll" "$tree/d3d9.dll"
install -m 755 "$source/mullion/aarch64-unix/winemetal.so" "$dst/aarch64-unix/"
for file in d3d12 d3d12core d3d11 d3d10core dxgi winemetal; do
  install -m 644 "$source/mullion/aarch64-windows/$file.dll" "$dst/aarch64-windows/"
done

wine=$runtime/bin/wine64
if [ ! -x "$wine" ]; then wine=$runtime/bin/wine; fi
[ -x "$wine" ] && [ -x "$runtime/bin/wineserver" ] || die "missing Wine loader or server"
mkdir -m 700 "$tmp/prefix"
isolated=(env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C HOME="$tmp" TMPDIR="$tmp"
  WINEPREFIX="$tmp/prefix" WINESERVER="$runtime/bin/wineserver" FEX_APP_DATA_LOCATION="$tmp/fex"
  'WINEDLLOVERRIDES=mscoree,mshtml,winecoreaudio.drv=')
server=$runtime/bin/wineserver
rc=0
bounded 60 "${isolated[@]}" "$wine" cmd /c exit 0 >"$tmp/output" 2>&1 || rc=$?
if grep -aiE 'version mismatch|dyld|Library not loaded|Symbol not found' "$tmp/output" >&2; then
  die "Wine handshake failed (exit $rc)"
elif [ "$rc" != 0 ]; then
  tail -n 10 "$tmp/output" >&2
  die "Wine handshake failed (exit $rc)"
fi
echo "ok Wine handshake"
