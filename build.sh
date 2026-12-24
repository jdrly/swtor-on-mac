#!/bin/bash
# Builds "dist/SWTOR on Mac.app": a small SwiftUI app that installs SWTOR on Mac on top of the
# official SWTOR Mac app (see README.md). The app bundles only its own pieces:
#   Contents/MacOS/SWTORonMac          the window, menus, Settings and updates (src/native), arm64
#   Contents/Frameworks/Sparkle.framework  app updates (Sparkle 2, pinned below)
#   Contents/Resources/som.sh          install/uninstall/status/settings logic (src/som.sh)
#   Contents/Resources/collect-logs.sh "Collect Logs…" (src/collect-logs.sh)
#   Contents/Resources/session-report.sh  a game session in short (scripts/session-report.sh;
#                                      in Collect Logs, and for Terminal)
#   Contents/Resources/d9mt-ab.sh      development builds only: d9mt A/B switches for the next
#                                      game starts (scripts/d9mt-ab.sh)
#   Contents/Resources/wine-wrapper.sh the wrapper template installed into Broadsword's Wine
#   Contents/Resources/helpers/        hold-launcher, setsid-exec (universal)
#   Contents/Resources/d9mt/           prebuilt d9mt (scripts/build-d9mt.sh)
#   Contents/Resources/mullion/        pinned Mullion (DirectX 12 driver, src/som.sh MULLION_*;
#                                      SWTOR_ON_MAC_MULLION_DIR for local development builds)
#   Contents/Resources/wine/           Wine's Mac driver with the PhysicalKeyboard and raw
#                                      mouse-look options: winemac.so, x86_64-windows/ and
#                                      i386-windows/winemac.drv (scripts/build-winemac.sh,
#                                      patches/), for the engine; its ntdll.so with the
#                                      msync alert_fd fix (scripts/build-ntdll.sh); and its
#                                      x86_64-windows/d3dx9_43.dll with cheaper effect calls
#                                      (scripts/build-d3dx9.sh)
#   Contents/Resources/Licenses/       licenses of the app and the bundled components
# The Wine engine is not bundled: som.sh downloads it at install time from jdrly/wine-engine,
# the same file athei built and published before (CrossOver 26.3, the engine SWGL on Mac uses;
# pinned URL + sha256 in src/som.sh).
# Only the engine's Mac driver comes in a patched build of its own (Resources/wine).
#
# Built with the macOS 27 SDK (Xcode 27; the design follows the SDK the app links against)
# for macOS 26.0 and later.
#
#   ./build.sh                 build into dist/, ad-hoc signed (for CI & fixture tests)
#   ./build.sh --fast          restage only changed scripts/binaries when launcher stamp matches
#   ./build.sh --sign          sign with Developer ID + hardened runtime (fails if identity missing)
#   ./build.sh --adhoc         force ad-hoc signing (explicit opt-in)
#   ./build.sh --install       copy to /Applications (Developer ID signed unless --adhoc)
#   ./build.sh --stage-only <dir.app>
#                              only the parts nothing compiles or signs (stage_bundle), into a new
#                              folder: for the fixture groups on Linux, without Xcode. Fixture
#                              group stage holds it against the built app
#
# Flags are combinable (e.g. ./build.sh --fast --install).
#
# SWTOR_ON_MAC_COMPILE_ONLY=1 compiles the window (src/native) for the channel of
# SWTOR_ON_MAC_VERSION into .cache/compile-check and stops, without optimizing and with dist/ left
# as it is. Checks uses it to compile a development build's #if SWTOR_DEV code next to the
# release build.
#
# Signing for distribution (Developer ID, hardened runtime, notarization, DMG) is
# scripts/release.sh, which re-signs a copy of dist/ inside out.
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$PWD"
# shellcheck source=scripts/cache-env.sh
. scripts/cache-env.sh

OPT_FAST=0
OPT_SIGN=0
OPT_ADHOC=0
OPT_INSTALL=0
STAGE_ONLY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --fast) OPT_FAST=1 ;;
    --sign) OPT_SIGN=1 ;;
    --adhoc) OPT_ADHOC=1 ;;
    --install) OPT_INSTALL=1 ;;
    --stage-only)
      STAGE_ONLY=${2:-}
      case "$STAGE_ONLY" in *.app) ;; *) echo "--stage-only needs a folder named <name>.app" >&2; exit 2 ;; esac
      shift ;;
    -h|--help)
      echo "usage: $0 [--fast] [--sign|--adhoc] [--install] | --stage-only <dir.app>"
      exit 0 ;;
    *)
      echo "Unknown option: $1 (supported: --fast, --sign, --adhoc, --install, --stage-only)" >&2
      exit 2 ;;
  esac
  shift
done
if [ "$OPT_SIGN" = 1 ] && [ "$OPT_ADHOC" = 1 ]; then
  echo "--sign and --adhoc cannot be used together" >&2
  exit 2
fi
if [ -n "$STAGE_ONLY" ]; then
  if [ "$OPT_FAST$OPT_SIGN$OPT_ADHOC$OPT_INSTALL" != 0000 ]; then
    echo "--stage-only can't be combined with other options" >&2
    exit 2
  fi
  # (it is made anew: never over a built app, or over anything else)
  if [ -e "$STAGE_ONLY" ] && { [ ! -f "$STAGE_ONLY/Contents/Resources/som.sh" ] || [ -e "$STAGE_ONLY/Contents/MacOS" ]; }; then
    echo "$STAGE_ONLY exists and isn't a staged tree" >&2
    exit 2
  fi
  [ "$(uname -s)" = Darwin ] || PATH="$ROOT/scripts/shims:$PATH"
fi

# SWTOR_ON_MAC_VERSION overrides the version for test builds.
APP_VERSION=${SWTOR_ON_MAC_VERSION:-0.1.18.1}

# Development builds: a version with a prerelease suffix, X.Y.Z-dev.N. They are published only
# as GitHub pre-releases, never in the appcast. CFBundleShortVersionString is the version as is;
# CFBundleVersion (what Sparkle compares) is numeric and sorts above the previous release and
# below X.Y.Z: 0.0.6-dev.N -> 0.0.5.(1000+N), 0.1.0-dev.N -> 0.0.9999.(1000+N),
# 0.1.1-dev.N -> 0.1.0.(1000+N). Sparkle's standard comparator orders 0.0.5 < 0.0.5.1001 <
# 0.0.5.1002 < 0.0.6 (and 0.0.6 < 0.0.9999.1001 < 0.1.0 < 0.1.0.1001 < 0.1.1), so a dev build
# is never offered the previous release again and is offered the public X.Y.Z once that is
# out. Releases: CFBundleVersion = the version. Any other form (no dev number, two components, a
# zero-padded number, which bash would read as octal) stops the build: its CFBundleVersion would
# sort in the wrong place.
bundle_version() {
  local v=$1 d='(0|[1-9][0-9]*)' re core n x y z
  re="^$d\\.$d\\.$d(\\.$d|-dev\\.[1-9][0-9]*)?\$"
  if ! [[ $v =~ $re ]]; then
    echo "Unsupported version $v (X.Y.Z, X.Y.Z.W or X.Y.Z-dev.N with N from 1)" >&2; return 1
  fi
  case "$v" in
    *-dev.*) core=${v%%-*}; n=${v##*-dev.} ;;
    *) echo "$v"; return ;;
  esac
  IFS=. read -r x y z <<<"$core"
  if [ "$z" -gt 0 ]; then echo "$x.$y.$((z - 1)).$((1000 + n))"
  elif [ "$y" -gt 0 ]; then echo "$x.$((y - 1)).9999.$((1000 + n))"
  else echo "$((x - 1)).9999.9999.$((1000 + n))"; fi
}
BUNDLE_VERSION=$(bundle_version "$APP_VERSION")
case "$APP_VERSION" in *-*) CHANNEL=dev ;; *) CHANNEL=release ;; esac
APP_AUTHOR="Jan Drlý"
GITHUB_URL=https://github.com/jdrly
REPO_URL=https://github.com/jdrly/swtor-on-mac
MACOS_MIN=26.0
APP="$ROOT/dist/SWTOR on Mac.app"
ENT="$ROOT/src/entitlements"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
SIGN_IDENTITY="${SWTOR_ON_MAC_SIGN_IDENTITY:-Developer ID Application: Jan Drly (3JT82CY6ZK)}"

# Pinned dependencies. Bump the version and sha256 together.
SPARKLE_VERSION=2.10.0
SPARKLE_URL=https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz
SPARKLE_SHA256=c2bf58aa8387266ac179357b1415d6f2635f044da8be41042af32425dae6da0c

if [ -n "$STAGE_ONLY" ]; then
  sdk=none
else
  sdk="$(xcrun --sdk macosx --show-sdk-version)"
  case "$sdk" in 2[7-9]*|[3-9]*) ;; *) echo "Needs the macOS 27 SDK (Xcode 27); found $sdk" >&2; exit 1 ;; esac
fi

D9=prebuilt/d9mt
for f in d3d9.dll winemetal.dll winemetal.so VERSION LICENSE THIRD_PARTY_NOTICES.md bridge/COPYING.LIB; do
  [ -f "$D9/$f" ] || { echo "Missing $D9/$f; run scripts/build-d9mt.sh" >&2; exit 1; }
done
WM=prebuilt/winemac
WINEMAC_FILES="winemac.so x86_64-windows/winemac.drv i386-windows/winemac.drv"
WINEMAC_PATCHES="$(sed -n 's/^PATCHES="\(.*\)"$/\1/p' scripts/build-winemac.sh)"
for f in $WINEMAC_FILES VERSION COPYING.LIB LICENSE; do
  [ -f "$WM/$f" ] || { echo "Missing $WM/$f; run scripts/build-winemac.sh" >&2; exit 1; }
done
# the build must be of the patches as they are now
for p in $WINEMAC_PATCHES; do
  grep -q "patches/$p.patch sha256 $(som_sha256_file "patches/$p.patch")" "$WM/VERSION" ||
    { echo "$WM was not built from patches/$p.patch as it is now; run scripts/build-winemac.sh" >&2; exit 1; }
done
WINEMAC_COMMIT="$(sed -n 's/^WINE_COMMIT=//p' scripts/build-winemac.sh)"
NT=prebuilt/ntdll
NTDLL_PATCHES="$(sed -n 's/^PATCHES="\(.*\)"$/\1/p' scripts/build-ntdll.sh)"
[ -n "$NTDLL_PATCHES" ] || { echo "scripts/build-ntdll.sh names no PATCHES" >&2; exit 1; }
for f in ntdll.so VERSION COPYING.LIB LICENSE; do
  [ -f "$NT/$f" ] || { echo "Missing $NT/$f; run scripts/build-ntdll.sh" >&2; exit 1; }
done
for p in $NTDLL_PATCHES; do
  grep -q "patches/$p.patch sha256 $(som_sha256_file "patches/$p.patch")" "$NT/VERSION" ||
    { echo "$NT was not built from patches/$p.patch as it is now; run scripts/build-ntdll.sh" >&2; exit 1; }
done
DX=prebuilt/d3dx9
D3DX9_PATCHES="$(sed -n 's/^PATCHES="\(.*\)"$/\1/p' scripts/build-d3dx9.sh)"
[ -n "$D3DX9_PATCHES" ] || { echo "scripts/build-d3dx9.sh names no PATCHES" >&2; exit 1; }
for f in d3dx9_43.dll VERSION COPYING.LIB LICENSE; do
  [ -f "$DX/$f" ] || { echo "Missing $DX/$f; run scripts/build-d3dx9.sh" >&2; exit 1; }
done
for p in $D3DX9_PATCHES; do
  grep -q "patches/$p.patch sha256 $(som_sha256_file "patches/$p.patch")" "$DX/VERSION" ||
    { echo "$DX was not built from patches/$p.patch as it is now; run scripts/build-d3dx9.sh" >&2; exit 1; }
done

# Sparkle (app updates, as in SWGL on Mac): unpacked once into the shared host cache.
SPARKLE="$(som_ensure_sparkle "$SPARKLE_VERSION" "$SPARKLE_URL" "$SPARKLE_SHA256" "$ROOT")"

# The window's compiler flags. Development builds compile their dev-only UI (badge, About line,
# Settings texts and settings) in with SWTOR_DEV; a release binary has none of it.
dev_flags=(); [ "$CHANNEL" = release ] || dev_flags=(-D SWTOR_DEV)
swift_flags=(-parse-as-library ${dev_flags[@]+"${dev_flags[@]}"} -target "arm64-apple-macos$MACOS_MIN" -F "$SPARKLE" -framework Sparkle
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
if [ -n "${SWTOR_ON_MAC_COMPILE_ONLY:-}" ]; then
  rm -rf "$ROOT/.cache/compile-check" && mkdir -p "$ROOT/.cache/compile-check"
  swiftc "${swift_flags[@]}" -o "$ROOT/.cache/compile-check/SWTORonMac" src/native/*.swift
  echo "The window compiles ($CHANNEL channel, $APP_VERSION)"
  exit 0
fi

# Resolve signing mode:
# - --sign: Developer ID required (fails loudly if identity absent)
# - --adhoc or SWTOR_ON_MAC_ADHOC=1: ad-hoc signing
# - --install: Developer ID whenever identity is present; falls back to ad-hoc with notice only on CI
# - plain ./build.sh: ad-hoc by default (CI & fixture tests)
has_sign_identity() {
  security find-identity -v -p codesigning 2>/dev/null | grep -Fq "$SIGN_IDENTITY"
}

SIGN_MODE=adhoc
if [ "$OPT_SIGN" = 1 ]; then
  if ! has_sign_identity; then
    echo "Signing identity not found in keychain: $SIGN_IDENTITY" >&2
    exit 1
  fi
  SIGN_MODE=devid
elif [ "$OPT_ADHOC" = 1 ] || [ "${SWTOR_ON_MAC_ADHOC:-0}" = 1 ]; then
  SIGN_MODE=adhoc
  if [ "$OPT_INSTALL" = 1 ]; then
    echo "Notice: installing ad-hoc signed build (--adhoc / SWTOR_ON_MAC_ADHOC=1)" >&2
  fi
elif [ "$OPT_INSTALL" = 1 ]; then
  if has_sign_identity; then
    SIGN_MODE=devid
  elif [ -n "${CI:-}" ]; then
    SIGN_MODE=adhoc
    echo "Notice: signing identity '$SIGN_IDENTITY' not available on CI; falling back to ad-hoc signing" >&2
  else
    echo "Signing identity not found in keychain: $SIGN_IDENTITY (unlock keychain, set SWTOR_ON_MAC_SIGN_IDENTITY, or pass --adhoc)" >&2
    exit 1
  fi
fi

# Mullion (DirectX 12 driver, pinned in src/som.sh MULLION_*): downloaded and sha256-verified
# into the shared host cache, then bundled into Contents/Resources/mullion/ so the app is
# self-contained and signed/notarized as a unit. SWTOR_ON_MAC_MULLION_DIR points a development
# build at a local Mullion tree (refused for release builds).
MULLION_COMMIT="$(sed -n 's/^MULLION_COMMIT=//p' src/som.sh)"
MULLION_URL="$(sed -n 's/^MULLION_URL=//p' src/som.sh)"
MULLION_SHA256="$(sed -n 's/^MULLION_SHA256=//p' src/som.sh)"
MULLION_FILES="$(sed -n '/^MULLION_FILES="/,/"$/p' src/som.sh | tr -d '"' | sed 's/^MULLION_FILES=//')"
[ -n "$MULLION_COMMIT" ] && [ -n "$MULLION_URL" ] && [ -n "$MULLION_SHA256" ] && [ -n "$MULLION_FILES" ] ||
  { echo "src/som.sh is missing MULLION_* pin lines" >&2; exit 1; }
MULLION_LOCAL=""
if [ -n "${SWTOR_ON_MAC_MULLION_DIR:-}" ]; then
  [ "$CHANNEL" != release ] || { echo "SWTOR_ON_MAC_MULLION_DIR is for development builds only" >&2; exit 1; }
  [ -d "$SWTOR_ON_MAC_MULLION_DIR" ] || { echo "Missing SWTOR_ON_MAC_MULLION_DIR: $SWTOR_ON_MAC_MULLION_DIR" >&2; exit 1; }
  MULLION="$SWTOR_ON_MAC_MULLION_DIR"
  MULLION_LOCAL=1
  echo "Using local Mullion from $MULLION (development build)"
else
  MULLION="$(som_ensure_mullion "$MULLION_COMMIT" "$MULLION_URL" "$MULLION_SHA256" "$ROOT")"
fi
for f in $MULLION_FILES VERSION; do
  [ -f "$MULLION/$f" ] || { echo "Missing $MULLION/$f (Mullion)" >&2; exit 1; }
done
if [ -z "$MULLION_LOCAL" ]; then
  mullion_ver_commit="$(sed -n 's/^commit: //p' "$MULLION/VERSION" 2>/dev/null)"
  [ "$mullion_ver_commit" = "$MULLION_COMMIT" ] ||
    { echo "Mullion VERSION commit (${mullion_ver_commit:-none}) does not match MULLION_COMMIT ($MULLION_COMMIT)" >&2; exit 1; }
  for f in LICENSE LICENSE-LLVM.txt SOURCE; do
    [ -f "$MULLION/$f" ] || { echo "Missing $MULLION/$f (Mullion licenses)" >&2; exit 1; }
  done
  [ -d "$MULLION/licenses" ] || { echo "Missing $MULLION/licenses (Mullion licenses)" >&2; exit 1; }
fi

sign_item() {
  if [ "$SIGN_MODE" = devid ]; then
    codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$@"
  else
    codesign --force --sign - "$@"
  fi
}

sign_with_entitlements() {
  local ent=$1 target=$2
  if [ "$SIGN_MODE" = devid ]; then
    codesign --force --timestamp --options runtime --entitlements "$ent" --sign "$SIGN_IDENTITY" "$target"
  else
    codesign --force --sign - "$target"
  fi
}

STAGE_CHANGED=0

install_if_changed() {
  local mode=$1 src=$2 dst=$3
  [ -f "$src" ] || { echo "Missing source file: $src" >&2; return 1; }
  mkdir -p "$(dirname "$dst")"
  if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
    return 0
  fi
  install -m "$mode" "$src" "$dst"
  STAGE_CHANGED=1
}

write_file_if_changed() {
  local dst=$1 tmp=$2
  mkdir -p "$(dirname "$dst")"
  if [ -f "$dst" ] && cmp -s "$tmp" "$dst"; then
    rm -f "$tmp"
    return 0
  fi
  mv "$tmp" "$dst"
  STAGE_CHANGED=1
}

sync_dir_if_changed() {
  local src_dir=$1 dst_dir=$2 f rel
  [ -d "$src_dir" ] || { echo "Missing source directory: $src_dir" >&2; return 1; }
  mkdir -p "$dst_dir"
  while IFS= read -r f; do
    rel="${f#"$src_dir"/}"
    if [ ! -f "$dst_dir/$rel" ] || ! cmp -s "$f" "$dst_dir/$rel"; then
      mkdir -p "$dst_dir/$(dirname "$rel")"
      cp "$f" "$dst_dir/$rel"
      STAGE_CHANGED=1
    fi
  done < <(find "$src_dir" -type f | LC_ALL=C sort)
  while IFS= read -r f; do
    rel="${f#"$dst_dir"/}"
    if [ ! -f "$src_dir/$rel" ]; then
      rm -f "$f"
      STAGE_CHANGED=1
    fi
  done < <(find "$dst_dir" -type f | LC_ALL=C sort)
}

stage_licenses() {
  local L="$1" tmp_readme f p
  mkdir -p "$L/d9mt/bridge" "$L/sparkle" "$L/winemac" "$L/fonts" "$L/ntdll" "$L/d3dx9" "$L/mullion"
  install_if_changed 644 LICENSE "$L/SWTOR-on-Mac-LICENSE.txt"
  install_if_changed 644 THIRD_PARTY_NOTICES.md "$L/THIRD_PARTY_NOTICES.md"
  install_if_changed 644 "$D9/LICENSE" "$L/d9mt/LICENSE"
  install_if_changed 644 "$D9/THIRD_PARTY_NOTICES.md" "$L/d9mt/THIRD_PARTY_NOTICES.md"
  sync_dir_if_changed "$D9/LICENSES" "$L/d9mt/LICENSES"
  install_if_changed 644 "$D9/bridge/LICENSE" "$L/d9mt/bridge/LICENSE"
  install_if_changed 644 "$D9/bridge/COPYING.LIB" "$L/d9mt/bridge/COPYING.LIB"
  install_if_changed 644 "$SPARKLE/LICENSE" "$L/sparkle/LICENSE"
  install_if_changed 644 "$WM/COPYING.LIB" "$L/winemac/COPYING.LIB"
  install_if_changed 644 "$WM/LICENSE" "$L/winemac/LICENSE"
  install_if_changed 644 "$WM/VERSION" "$L/winemac/VERSION"
  for p in $WINEMAC_PATCHES; do
    install_if_changed 644 "patches/$p.patch" "$L/winemac/$p.patch"
  done
  install_if_changed 644 src/fonts/Unbounded-OFL.txt "$L/fonts/Unbounded-OFL.txt"
  install_if_changed 644 src/fonts/JetBrainsMono-OFL.txt "$L/fonts/JetBrainsMono-OFL.txt"
  install_if_changed 644 "$NT/COPYING.LIB" "$L/ntdll/COPYING.LIB"
  install_if_changed 644 "$NT/LICENSE" "$L/ntdll/LICENSE"
  install_if_changed 644 "$NT/VERSION" "$L/ntdll/VERSION"
  for p in $NTDLL_PATCHES; do
    install_if_changed 644 "patches/$p.patch" "$L/ntdll/$p.patch"
  done
  install_if_changed 644 "$DX/COPYING.LIB" "$L/d3dx9/COPYING.LIB"
  install_if_changed 644 "$DX/LICENSE" "$L/d3dx9/LICENSE"
  install_if_changed 644 "$DX/VERSION" "$L/d3dx9/VERSION"
  for p in $D3DX9_PATCHES; do
    install_if_changed 644 "patches/$p.patch" "$L/d3dx9/$p.patch"
  done
  for f in LICENSE LICENSE-LLVM.txt SOURCE VERSION; do
    if [ -f "$MULLION/$f" ]; then
      install_if_changed 644 "$MULLION/$f" "$L/mullion/$f"
    elif [ -e "$L/mullion/$f" ]; then
      rm -f "$L/mullion/$f"
      STAGE_CHANGED=1
    fi
  done
  if [ -d "$MULLION/licenses" ]; then
    sync_dir_if_changed "$MULLION/licenses" "$L/mullion/licenses"
  elif [ -d "$L/mullion/licenses" ]; then
    rm -rf "$L/mullion/licenses"
    STAGE_CHANGED=1
  fi
  tmp_readme=$(mktemp "${TMPDIR:-/tmp}/som-readme.XXXXXX")
  cat >"$tmp_readme" <<EOF
SWTOR on Mac $APP_VERSION - licenses

SWTOR on Mac's own code (the app, som.sh, collect-logs.sh, the Wine wrapper, hold-launcher,
setsid-exec): zlib license, see SWTOR-on-Mac-LICENSE.txt. What the app bundles and what it
downloads at install time: THIRD_PARTY_NOTICES.md.

d9mt ($(cat "$D9/VERSION")), https://github.com/jdrly/d9mt (based on neo773/d9mt-v2):
d3d9.dll is zlib/libpng (d9mt/LICENSE); the winemetal bridge (winemetal.so, winemetal.dll)
is derived from DXMT and licensed LGPL-2.1-or-later (d9mt/bridge/). Its complete source is
https://github.com/jdrly/d9mt/tree/$(cat "$D9/VERSION")/bridge. Other components and their
licenses: d9mt/THIRD_PARTY_NOTICES.md and d9mt/LICENSES/.

Mullion (${MULLION_COMMIT:0:7}), https://github.com/jdrly/mullion (fork of dttdrv/mullion, built
on DXMT, with LLVM and llvm-mingw's MinGW-w64 runtime): LGPL-2.1-or-later (DXMT's code from
releases up to v0.80 also MIT; LLVM Apache-2.0 WITH LLVM-exception; MinGW-w64 runtime ZPL-2.1 /
BSD / LGPL / public domain), see mullion/LICENSE, mullion/LICENSE-LLVM.txt, mullion/licenses/
and mullion/SOURCE.

Sparkle $SPARKLE_VERSION (app updates), https://sparkle-project.org: MIT-style license, see
sparkle/LICENSE.

Fonts/: Unbounded (https://github.com/googlefonts/unbounded) and JetBrains Mono
(https://github.com/JetBrains/JetBrainsMono), unmodified: SIL Open Font License 1.1, see
fonts/Unbounded-OFL.txt and fonts/JetBrainsMono-OFL.txt.

wine/: Wine's Mac driver (dlls/winemac.drv: winemac.so, the x86_64 unix side, and its PE sides
x86_64-windows/ and i386-windows/winemac.drv) from the sources of the app's Wine engine
(CodeWeavers' CrossOver 26.3 with athei's patches, athei/wine $WINEMAC_COMMIT), with the
patches in winemac/, applied in this order: $(echo $WINEMAC_PATCHES | sed 's/\([^ ]*\)/\1.patch/g; s/ /, /g')
(SWTOR on Mac's PhysicalKeyboard option, "Game keys by keyboard position"; SWGL on
Mac's two mouse-look patches, https://github.com/jdrly/swgl-on-mac; SWTOR on Mac's changes
to them, "Raw mouse-look"): LGPL-2.1-or-later, see winemac/COPYING.LIB and winemac/LICENSE.
wine/ntdll.so: Wine's ntdll (dlls/ntdll, the x86_64 unix side) from the same sources, with
the patches in ntdll/, applied in this order: $(echo $NTDLL_PATCHES | sed 's/\([^ ]*\)/\1.patch/g; s/ /, /g')
(a thread's exit no longer closes an unrelated file descriptor under msync; a fault on a
thread Wine didn't create ends the process instead of hanging it; the second after
OmniTroid/wine#8, https://github.com/OmniTroid/wine/pull/8): LGPL-2.1-or-later, see
ntdll/COPYING.LIB and ntdll/LICENSE; build script:
$REPO_URL/blob/v$APP_VERSION/scripts/build-ntdll.sh.
wine/x86_64-windows/d3dx9_43.dll: Wine's D3DX9 (dlls/d3dx9_43, the x86_64 PE side) from the
same sources, with the patches in d3dx9/, applied in this order: $(echo $D3DX9_PATCHES | sed 's/\([^ ]*\)/\1.patch/g; s/ /, /g')
(fixed-size copies in the effect setters and the constant store; no walk over a shader's
constants when nothing they read changed; a once-a-second count of the effect calls when
WINE_D3DX9_COUNTERS=1 is set): LGPL-2.1-or-later, see d3dx9/COPYING.LIB and d3dx9/LICENSE;
build script: $REPO_URL/blob/v$APP_VERSION/scripts/build-d3dx9.sh.
The patches are also in $REPO_URL/tree/v$APP_VERSION/patches; the
sources they apply to: https://github.com/athei/wine/tree/$WINEMAC_COMMIT, also as an archive
in https://github.com/jdrly/wine-engine/releases/tag/$(sed -n 's/^ENGINE_NAME=//p' src/som.sh)
(CodeWeavers' CrossOver sources: https://www.codeweavers.com/crossover/source); build script:
$REPO_URL/blob/v$APP_VERSION/scripts/build-winemac.sh.

Not included in this app: the Wine engine (CodeWeavers' CrossOver 26.3 sources with athei's
patches, Wine 11.0, LGPL-2.1-or-later; built by athei, who also bundled the components listed in
its release) is downloaded at install time from
https://github.com/jdrly/wine-engine/releases/tag/$(sed -n 's/^ENGINE_NAME=//p' src/som.sh),
with its source.
EOF
  write_file_if_changed "$L/README.txt" "$tmp_readme"
}

stage_metadata() {
  local R="$1" tmp_props tmp_vers tree SOURCE
  tmp_props=$(mktemp "${TMPDIR:-/tmp}/som-props.XXXXXX")
  printf 'version=%s\nbuild=%s\nchannel=%s\nauthor=%s\ngithub=%s\nrepo=%s\nfeed=%s\n' "$APP_VERSION" "$BUNDLE_VERSION" \
    "$CHANNEL" "$APP_AUTHOR" "$GITHUB_URL" "$REPO_URL" "$(plutil -extract SUFeedURL raw src/Info.plist)" >"$tmp_props"
  write_file_if_changed "$R/app.properties" "$tmp_props"

  if tree=$(git -C "$ROOT" rev-parse -q --verify 'HEAD^{tree}' 2>/dev/null); then
    if [ -z "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ]; then SOURCE="$tree clean"; else SOURCE="$tree changed"; fi
  else
    SOURCE=unknown
  fi
  tmp_vers=$(mktemp "${TMPDIR:-/tmp}/som-vers.XXXXXX")
  printf 'app %s\nd9mt %s\nmullion %s\nengine %s\nwinemac %s\nntdll %s\nd3dx9 %s\nsparkle %s\nsdk %s\nsource %s\n' "$APP_VERSION" "$(cat "$D9/VERSION")" \
    "$([ -n "$MULLION_LOCAL" ] && echo "local-$(cut -c1-12 "$R/mullion/LOCAL")" || echo "${MULLION_COMMIT:0:7}")" \
    "$(sed -n 's/^ENGINE_NAME=//p' src/som.sh)" \
    "$(for p in $WINEMAC_PATCHES; do printf '%s %s ' "${p#winemac-}" "$(som_sha256_file "patches/$p.patch" | cut -c1-12)"; done | sed 's/ $//')" \
    "$(for p in $NTDLL_PATCHES; do printf '%s %s ' "${p#ntdll-}" "$(som_sha256_file "patches/$p.patch" | cut -c1-12)"; done | sed 's/ $//')" \
    "$(for p in $D3DX9_PATCHES; do printf '%s %s ' "${p#d3dx9-}" "$(som_sha256_file "patches/$p.patch" | cut -c1-12)"; done | sed 's/ $//')" \
    "$SPARKLE_VERSION" "$sdk" "$SOURCE" >"$tmp_vers"
  write_file_if_changed "$R/VERSIONS" "$tmp_vers"
}

# stage_bundle <app folder>: everything of the app that nothing compiles or signs: Info.plist,
# the scripts, fonts, drivers and licenses. The full build and --stage-only both take it from here.
stage_bundle() {
  local app=$1 R="$1/Contents/Resources" f a mode
  mkdir -p "$R"
  sed -e "s/@VERSION@/$APP_VERSION/g" -e "s/@BUILD@/$BUNDLE_VERSION/g" -e "s/@CHANNEL@/$CHANNEL/g" \
    src/Info.plist >"$app/Contents/Info.plist"
  # Development builds: no automatic update checks (Sparkle's, and the wrapper's via som.sh);
  # SWTOR on Mac > Check for Updates… still works and offers only newer versions (see above).
  [ "$CHANNEL" = release ] || plutil -replace SUEnableAutomaticChecks -bool NO "$app/Contents/Info.plist"
  plutil -lint -s "$app/Contents/Info.plist"
  printf 'APPL????' >"$app/Contents/PkgInfo"

  install -m 755 src/som.sh "$R/som.sh"
  cp -R src/backend "$R/backend"
  install -m 755 src/collect-logs.sh "$R/collect-logs.sh"
  install -m 755 scripts/session-report.sh "$R/session-report.sh"
  # Development builds: d9mt's A/B switches for test sessions (only their env reads its file)
  [ "$CHANNEL" = release ] || install -m 755 scripts/d9mt-ab.sh "$R/d9mt-ab.sh"
  install -m 644 src/wine-wrapper.sh "$R/wine-wrapper.sh"
  # The site's typefaces (Brand.swift; Info.plist's ATSApplicationFontsPath registers them)
  mkdir -p "$R/Fonts"
  install -m 644 src/fonts/Unbounded-Variable.ttf src/fonts/JetBrainsMono-Variable.ttf "$R/Fonts/"
  install -m 644 src/dxvk.conf "$R/dxvk.conf"

  # d9mt: d3d9.dll for the app's prefix, the winemetal bridge for the app's engine copy
  mkdir -p "$R/d9mt"
  install -m 644 "$D9/d3d9.dll" "$R/d9mt/d3d9.dll"
  install -m 644 "$D9/winemetal.dll" "$R/d9mt/winemetal.dll"
  install -m 755 "$D9/winemetal.so" "$R/d9mt/winemetal.so"
  install -m 644 "$D9/VERSION" "$R/d9mt/VERSION"

  # Mullion (DirectX 12 driver, macOS 26.4+): installed into the engine's dxgi/dxmt tree when
  # DirectX 12 is on with a Mullion driver (som.sh install_mullion)
  mkdir -p "$R/mullion/x86_64-windows" "$R/mullion/x86_64-unix"
  for f in $MULLION_FILES; do
    case "$f" in *.so) mode=755 ;; *) mode=644 ;; esac
    install -m "$mode" "$MULLION/$f" "$R/mullion/$f"
  done
  install -m 644 "$MULLION/VERSION" "$R/mullion/VERSION"
  if [ -n "$MULLION_LOCAL" ]; then
    # shellcheck disable=SC2086 # (MULLION_FILES holds paths)
    ( cd "$MULLION" && shasum -a 256 VERSION $MULLION_FILES | shasum -a 256 | cut -d' ' -f1 ) >"$R/mullion/LOCAL"
  fi

  # Wine's Mac driver, ntdll.so, and d3dx9_43.dll
  mkdir -p "$R/wine/x86_64-windows" "$R/wine/i386-windows"
  install -m 755 "$WM/winemac.so" "$R/wine/winemac.so"
  for a in x86_64 i386; do
    install -m 644 "$WM/$a-windows/winemac.drv" "$R/wine/$a-windows/winemac.drv"
  done
  install -m 755 "$NT/ntdll.so" "$R/wine/ntdll.so"
  install -m 644 "$DX/d3dx9_43.dll" "$R/wine/x86_64-windows/d3dx9_43.dll"

  stage_licenses "$R/Licenses"
  stage_metadata "$R"
}

if [ -n "$STAGE_ONLY" ]; then
  rm -rf "$STAGE_ONLY"
  stage_bundle "$STAGE_ONLY"
  scripts/check-pe-arch.sh --app "$STAGE_ONLY"
  echo "Staged $STAGE_ONLY (nothing compiled or signed)"
  exit 0
fi

# Launcher stamp stored outside the .app bundle so binary-diff stays clean.
STAMPS_DIR="$SWTOR_ON_MAC_CACHE_DIR/stamps"
WORKTREE_ID="$(printf '%s' "$APP" | som_sha256_stdin | cut -c1-16)"
STAMP_FILE="$STAMPS_DIR/app-$WORKTREE_ID.stamp"
MACHO_FILE="$STAMPS_DIR/app-$WORKTREE_ID.macho"
swiftc_ver="$(swiftc --version 2>/dev/null | head -n 2)"
clang_ver="$(clang --version 2>/dev/null | head -n 2)"
LAUNCHER_STAMP=$({
  printf 'sparkle=%s:%s\nchannel=%s\napp_ver=%s\nbundle_ver=%s\nmin=%s\nsdk=%s\nsign=%s:%s\nswift=%s\nclang=%s\n' \
    "$SPARKLE_VERSION" "$SPARKLE_SHA256" "$CHANNEL" "$APP_VERSION" "$BUNDLE_VERSION" \
    "$MACOS_MIN" "$sdk" "$SIGN_MODE" "$([ "$SIGN_MODE" = devid ] && echo "$SIGN_IDENTITY" || echo adhoc)" \
    "$swiftc_ver" "$clang_ver"
  printf 'info=%s\n' "$(som_sha256_file src/Info.plist)"
  som_hash_tree src/native
  som_hash_tree src/AppIcon.icon
  som_hash_tree src/helpers
  som_hash_tree src/fonts
  som_hash_tree src/entitlements
} | som_sha256_stdin)

write_macho_sidecar() {
  local R="$1"
  mkdir -p "$STAMPS_DIR"
  {
    printf 'd9mt/winemetal.so %s %s\n' "$(som_sha256_file "$D9/winemetal.so")" "$(som_sha256_file "$R/d9mt/winemetal.so")"
    printf 'mullion/x86_64-unix/winemetal.so %s %s\n' "$(som_sha256_file "$MULLION/x86_64-unix/winemetal.so")" "$(som_sha256_file "$R/mullion/x86_64-unix/winemetal.so")"
    printf 'wine/winemac.so %s %s\n' "$(som_sha256_file "$WM/winemac.so")" "$(som_sha256_file "$R/wine/winemac.so")"
    printf 'wine/ntdll.so %s %s\n' "$(som_sha256_file "$NT/ntdll.so")" "$(som_sha256_file "$R/wine/ntdll.so")"
  } >"$MACHO_FILE"
}

macho_unchanged() {
  local rel=$1 src=$2 dst=$3 line rec_src rec_dst
  [ -f "$dst" ] && [ -f "$MACHO_FILE" ] || return 1
  line=$(awk -v k="$rel" '$1 == k { print $2, $3; exit }' "$MACHO_FILE")
  [ -n "$line" ] || return 1
  rec_src="${line%% *}"
  rec_dst="${line#* }"
  [ "$(som_sha256_file "$src")" = "$rec_src" ] && [ "$(som_sha256_file "$dst")" = "$rec_dst" ]
}

DO_FAST=0
if [ "$OPT_FAST" = 1 ]; then
  if [ -d "$APP" ] && [ -x "$APP/Contents/MacOS/SWTORonMac" ] &&
     [ -d "$APP/Contents/Frameworks/Sparkle.framework" ] &&
     [ -f "$APP/Contents/Resources/Assets.car" ] &&
     [ -f "$STAMP_FILE" ] && [ "$(cat "$STAMP_FILE" 2>/dev/null || true)" = "$LAUNCHER_STAMP" ]; then
    DO_FAST=1
  else
    echo "Fast restage: launcher stamp changed or dist/ missing; running full build"
  fi
fi

if [ "$DO_FAST" = 1 ]; then
  R="$APP/Contents/Resources"
  STAGE_CHANGED=0
  changed_machos=()

  install_if_changed 755 src/som.sh "$R/som.sh"
  if ! diff -qr src/backend "$R/backend" >/dev/null 2>&1 || [ ! -x "$R/backend/main.sh" ]; then
    rm -rf "$R/backend"
    cp -R src/backend "$R/backend"
    STAGE_CHANGED=1
  fi
  install_if_changed 755 src/collect-logs.sh "$R/collect-logs.sh"
  install_if_changed 755 scripts/session-report.sh "$R/session-report.sh"
  if [ "$CHANNEL" = release ]; then
    if [ -e "$R/d9mt-ab.sh" ]; then rm -f "$R/d9mt-ab.sh"; STAGE_CHANGED=1; fi
  else
    install_if_changed 755 scripts/d9mt-ab.sh "$R/d9mt-ab.sh"
  fi
  install_if_changed 644 src/wine-wrapper.sh "$R/wine-wrapper.sh"
  install_if_changed 644 src/dxvk.conf "$R/dxvk.conf"

  install_if_changed 644 "$D9/d3d9.dll" "$R/d9mt/d3d9.dll"
  install_if_changed 644 "$D9/winemetal.dll" "$R/d9mt/winemetal.dll"
  install_if_changed 644 "$D9/VERSION" "$R/d9mt/VERSION"
  if ! macho_unchanged "d9mt/winemetal.so" "$D9/winemetal.so" "$R/d9mt/winemetal.so"; then
    install -m 755 "$D9/winemetal.so" "$R/d9mt/winemetal.so"
    changed_machos+=("$R/d9mt/winemetal.so")
    STAGE_CHANGED=1
  fi

  for f in $MULLION_FILES; do
    case "$f" in
      *.so)
        if ! macho_unchanged "mullion/$f" "$MULLION/$f" "$R/mullion/$f"; then
          mkdir -p "$(dirname "$R/mullion/$f")"
          install -m 755 "$MULLION/$f" "$R/mullion/$f"
          changed_machos+=("$R/mullion/$f")
          STAGE_CHANGED=1
        fi ;;
      *)
        install_if_changed 644 "$MULLION/$f" "$R/mullion/$f" ;;
    esac
  done
  install_if_changed 644 "$MULLION/VERSION" "$R/mullion/VERSION"
  if [ -n "$MULLION_LOCAL" ]; then
    tmp_local=$(mktemp "${TMPDIR:-/tmp}/som-mlocal.XXXXXX")
    # shellcheck disable=SC2086 # (MULLION_FILES holds paths)
    ( cd "$MULLION" && shasum -a 256 VERSION $MULLION_FILES | shasum -a 256 | cut -d' ' -f1 ) >"$tmp_local"
    write_file_if_changed "$R/mullion/LOCAL" "$tmp_local"
  elif [ -e "$R/mullion/LOCAL" ]; then
    rm -f "$R/mullion/LOCAL"
    STAGE_CHANGED=1
  fi

  if ! macho_unchanged "wine/winemac.so" "$WM/winemac.so" "$R/wine/winemac.so"; then
    install -m 755 "$WM/winemac.so" "$R/wine/winemac.so"
    changed_machos+=("$R/wine/winemac.so")
    STAGE_CHANGED=1
  fi
  for a in x86_64 i386; do
    install_if_changed 644 "$WM/$a-windows/winemac.drv" "$R/wine/$a-windows/winemac.drv"
  done
  if ! macho_unchanged "wine/ntdll.so" "$NT/ntdll.so" "$R/wine/ntdll.so"; then
    install -m 755 "$NT/ntdll.so" "$R/wine/ntdll.so"
    changed_machos+=("$R/wine/ntdll.so")
    STAGE_CHANGED=1
  fi
  install_if_changed 644 "$DX/d3dx9_43.dll" "$R/wine/x86_64-windows/d3dx9_43.dll"

  stage_licenses "$R/Licenses"
  stage_metadata "$R"
  scripts/check-pe-arch.sh --app "$APP"

  if [ "$STAGE_CHANGED" = 1 ] || ! codesign --verify --deep --strict "$APP" 2>/dev/null; then
    for m in ${changed_machos[@]+"${changed_machos[@]}"}; do
      xattr -c "$m" 2>/dev/null || true
      sign_item "$m"
    done
    sign_with_entitlements "$ENT/app.plist" "$APP"
    codesign --verify --deep --strict "$APP"
    write_macho_sidecar "$R"
    echo "Restaged $APP (fast, $SIGN_MODE, ${#changed_machos[@]} Mach-O re-signed)"
  else
    echo "Up to date: $APP (fast, $SIGN_MODE)"
  fi
else
  echo "Assembling $APP"
  swift_bin="$(som_ensure_swift_binary "$ROOT/src/native" "$SPARKLE_VERSION" "$SPARKLE_SHA256" "$sdk" "${swift_flags[@]}")"
  helpers_dir="$(som_ensure_helpers "$ROOT/src/helpers/hold-launcher/hold_launcher.c" "$ROOT/src/helpers/setsid-exec/setsid_exec.c" "$MACOS_MIN" "$sdk")"
  icon_dir="$(som_ensure_appicon "$ROOT/src/AppIcon.icon" "$(plutil -extract LSMinimumSystemVersion raw src/Info.plist)" "$sdk")"

  rm -f "$STAMP_FILE" "$MACHO_FILE"
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  R="$APP/Contents/Resources"
  stage_bundle "$APP"

  install -m 755 "$swift_bin" "$APP/Contents/MacOS/SWTORonMac"
  # Sparkle without its XPC services (they are only for sandboxed apps); its license ships with it.
  mkdir -p "$APP/Contents/Frameworks"
  ditto "$SPARKLE/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
  rm -rf "$APP/Contents/Frameworks/Sparkle.framework/XPCServices" \
    "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices"

  # Helpers the wrapper runs from Broadsword's Wine/bin-real (cached universal binaries).
  mkdir -p "$R/helpers"
  install -m 755 "$helpers_dir/hold-launcher" "$R/helpers/hold-launcher"
  install -m 755 "$helpers_dir/setsid-exec" "$R/helpers/setsid-exec"

  # The Liquid Glass icon from Icon Composer's document (cached actool output).
  cp "$icon_dir/Assets.car" "$icon_dir/AppIcon.icns" "$R/"

  scripts/check-pe-arch.sh --app "$APP"
  xattr -cr "$APP"
  # Sign inside out (Developer ID + hardened runtime when --sign or --install; ad-hoc otherwise).
  for h in "$R/helpers/"*; do sign_with_entitlements "$ENT/helpers.plist" "$h"; done
  if [ "$SIGN_MODE" = devid ]; then
    sign_item "$R/d9mt/winemetal.so"
    sign_item "$R/mullion/x86_64-unix/winemetal.so"
    sign_item "$R/wine/winemac.so"
    sign_item "$R/wine/ntdll.so"
  else
    sign_item "$R/mullion/x86_64-unix/winemetal.so"
  fi
  fw="$APP/Contents/Frameworks/Sparkle.framework"
  for f in "$fw/Versions/B/Autoupdate" "$fw/Versions/B/Updater.app" "$fw"; do sign_item "$f"; done
  sign_with_entitlements "$ENT/app.plist" "$APP"
  codesign --verify --deep --strict "$APP"

  mkdir -p "$STAMPS_DIR"
  printf '%s\n' "$LAUNCHER_STAMP" >"$STAMP_FILE"
  write_macho_sidecar "$R"
  echo "Built $APP ($(du -sh "$APP" | cut -f1), $SIGN_MODE)"
fi

if [ "$OPT_INSTALL" = 1 ]; then
  rm -rf "/Applications/SWTOR on Mac.app"
  ditto "$APP" "/Applications/SWTOR on Mac.app"
  echo "Installed to /Applications/SWTOR on Mac.app"
fi
