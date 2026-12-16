#!/bin/bash
# Builds the Wine d3dx9_43.dll the app ships into prebuilt/d3dx9/ from the sources of the app's
# Wine engine (athei's wine-build cx-26.3.0-8, CrossOver 26.3 / Wine 11.0: athei/wine at the
# commit its release notes name), with these patches, in this order:
#   d3dx9-fixed-copies.patch          parameter values and shader constants of the common sizes
#                                     copied inline, not by a call into ucrtbase's memcpy
#   d3dx9-clean-constant-tables.patch a shader's constant walk skipped when none of its inputs
#                                     changed since its last upload (it would upload nothing)
#   d3dx9-counters.patch              a D3DX9-COUNTERS line a second with the effect paths' call
#                                     counts, off unless WINE_D3DX9_COUNTERS=1
#   d3dx9-equal-sets.patch            with WINE_D3DX9_SKIP_EQUAL_SETS=1, a setter that writes the
#                                     value a parameter already holds leaves it clean
#   d3dx9-scene-scale.patch           with D9MT_SCENE_SCALE, use the scene dimensions and texel
#                                     steps for matching single-sample backbuffer vectors,
#                                     disable shadow jitter and narrow the shadow filter
#   d3dx9_43.dll                the x86_64 PE DLL, without its debug info
#   COPYING.LIB, LICENSE        Wine's license texts (LGPL-2.1-or-later), from the same sources
#   VERSION                     what it was built from
# The installer puts it into its engine copy in place of the engine's own (kept as .stock).
# Only the x86_64 one: the engine's i386 d3dx9_43.dll is loaded by no process of the game.
#
# Built on Linux x86_64 (no Mac needed: d3dx9 is a PE DLL with no unix side) with the same
# llvm-mingw release as the engine (20261006, its Linux build), configured as the engine's PE
# side: configure finds llvm-mingw's x86_64-w64-mingw32-gcc and builds for the MSVC target
# (x86_64-windows), -g -O2. It builds the unpatched DLL too, and scripts/d3dx9-compare.py
# checks that it is the engine's in exports, imports and the code of every function (the
# toolchain is right), and that the patches change only the functions they name. The build
# paths are mapped to /wine and /wine-build and the link time stamp is 0, so the result does
# not depend on where or when it was built.
#
# The sources: .cache/ (sha256-checked), else $WINE_SRC_CACHE (default the copy in
# ~/Library/Application Support/swtor-mac-proper/source-cache: the commit is on no branch of
# athei/wine any more), else codeload.github.com. The engine (for its d3dx9_43.dll, the
# reference): .cache/, else $ENGINE_CACHE, else its download.
#
#   scripts/build-d3dx9.sh       work dir: $D3DX9_WORK (default /tmp/swtor-on-mac-d3dx9)
#
# Needs Linux x86_64 with a C compiler, make, flex, bison 3, python3, curl and xz.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
# shellcheck source=scripts/cache-env.sh
. scripts/cache-env.sh
OUT="$ROOT/prebuilt/d3dx9"
PATCHES="d3dx9-fixed-copies d3dx9-clean-constant-tables d3dx9-counters d3dx9-equal-sets d3dx9-scene-scale"
W="${D3DX9_WORK:-/tmp/swtor-on-mac-d3dx9}"
case "$W" in *" "*) echo "D3DX9_WORK must not contain spaces (Wine's makefiles break on them)" >&2; exit 1 ;; esac
[ "$(uname -s)-$(uname -m)" = Linux-x86_64 ] || { echo "Builds on Linux x86_64 (llvm-mingw's Linux build)" >&2; exit 1; }
mkdir -p "$W" && W="$(cd "$W" && pwd)"   # (absolute: the build runs in its subfolders)

# the same pins as scripts/build-winemac.sh (its llvm-mingw release, the Linux build of it)
WINE_COMMIT="$(sed -n 's/^WINE_COMMIT=//p' scripts/build-winemac.sh)"
WINE_SRC_SHA256="$(sed -n 's/^WINE_SRC_SHA256=//p' scripts/build-winemac.sh)"
WINE_SRC_URL=https://codeload.github.com/athei/wine/tar.gz/$WINE_COMMIT
WINE_SRC_CACHE="${WINE_SRC_CACHE:-$HOME/Library/Application Support/swtor-mac-proper/source-cache/athei-wine-${WINE_COMMIT:0:12}.tar.gz}"
MINGW_URL=https://github.com/mstorsjo/llvm-mingw/releases/download/20261006/llvm-mingw-20261006-ucrt-ubuntu-22.04-x86_64.tar.xz
MINGW_SHA256=5f9c6ed95b2d4bdb2869a488c5fd5857fbdabcf288a0aa3eb1da43f6a08d8ab4
grep -q "^MINGW_URL=.*/20261006/" scripts/build-winemac.sh ||
  { echo "scripts/build-winemac.sh pins another llvm-mingw release: pin its Linux build here too" >&2; exit 1; }
ENGINE_NAME="$(sed -n 's/^ENGINE_NAME=//p' src/som.sh)"
ENGINE_URL="$(sed -n 's/^ENGINE_URL=//p' src/som.sh)"
ENGINE_SHA256="$(sed -n 's/^ENGINE_SHA256=//p' src/som.sh)"
ENGINE_CACHE="${ENGINE_CACHE:-}"
ENGINE_D3DX9_SHA256="$(sed -n 's/^ENGINE_D3DX9_SHA256=//p' src/som.sh)"

sha256() { som_sha256_file "$1"; }

PRISTINE=$(som_ensure_wine_src "$WINE_COMMIT" "$WINE_SRC_URL" "$WINE_SRC_SHA256" "$WINE_SRC_CACHE" "$ROOT")
MINGW=$(som_ensure_llvm_mingw linux-x86_64 "$MINGW_URL" "$MINGW_SHA256" "$ROOT")
ENGINE_DIR=$(som_ensure_engine_extract "$ENGINE_URL" "$ENGINE_SHA256" "$ENGINE_CACHE" "$ROOT" wine/lib/wine/x86_64-windows/d3dx9_43.dll)
E="$ENGINE_DIR/lib/wine/x86_64-windows/d3dx9_43.dll"
[ "$(sha256 "$E")" = "$ENGINE_D3DX9_SHA256" ] ||
  { echo "The engine's d3dx9_43.dll is not the one src/som.sh expects (ENGINE_D3DX9_SHA256)" >&2; exit 1; }

patch_files=()
for p in $PATCHES; do patch_files+=("patches/$p.patch"); done
som_sync_patched_tree "$PRISTINE" "$W/src-patched" "$WINE_COMMIT" "${patch_files[@]}"

som_setup_ccache ""
# The cross tools by their target names come first, as shims into llvm-mingw (its wrappers
# find their clang next to themselves), so configure takes llvm-mingw's, as the engine's
# build did, and not a mingw-w64 gcc of the system; llvm-mingw's own bin goes last (its clang
# must not replace the host's).
rm -rf "$W/cross-bin" && mkdir "$W/cross-bin"
for t in "$MINGW/bin/"x86_64-w64-mingw32-*; do
  name="${t##*/}"
  case "$SOM_CCACHE:$name" in
    ccache:*-gcc|ccache:*-g++|ccache:*-clang|ccache:*-clang++)
      printf '#!/bin/sh\nexec ccache "%s" "$@"\n' "$t" >"$W/cross-bin/$name" ;;
    *)
      printf '#!/bin/sh\nexec "%s" "$@"\n' "$t" >"$W/cross-bin/$name" ;;
  esac
  chmod 755 "$W/cross-bin/$name"
done
PATH="$W/cross-bin:$PATH:$MINGW/bin"
export PATH
# reproducible: the link time stamp (lld) is 0
export SOURCE_DATE_EPOCH=0
without="--without-freetype --without-gnutls --without-sdl --without-unwind --without-opencl --without-alsa
  --without-capi --without-cups --without-dbus --without-ffmpeg --without-fontconfig --without-gettext
  --without-gphoto --without-gssapi --without-gstreamer --without-hwloc --without-inotify --without-krb5
  --without-netapi --without-oss --without-pcap --without-pcsclite --without-pulse --without-sane
  --without-udev --without-usb --without-v4l2 --without-vulkan --without-wayland --without-x"
for v in stock patched; do
  echo "[d3dx9] building $v (log: $W/build-$v/make.log)"
  if [ "$v" = stock ]; then src_dir="$PRISTINE"; else src_dir="$W/src-patched"; fi
  cfg_stamp="$WINE_COMMIT|$MINGW_SHA256|$SOM_CCACHE|$src_dir"
  if [ ! -f "$W/build-$v/Makefile" ] || [ "$(cat "$W/build-$v/.som-config-stamp" 2>/dev/null || true)" != "$cfg_stamp" ]; then
    rm -rf "$W/build-$v" && mkdir -p "$W/build-$v"
    # ($without: word splitting on purpose)
    # shellcheck disable=SC2086
    ( cd "$W/build-$v" &&
      "$src_dir/configure" --enable-archs=x86_64 --with-mingw $without \
        ${SOM_CCACHE:+CC="$SOM_CCACHE cc"} \
        x86_64_CFLAGS="-g -O2 -ffile-prefix-map=$src_dir=/wine -ffile-prefix-map=$W/build-$v=/wine-build" \
        >configure.log 2>&1 &&
      grep -qx 'x86_64_TARGET = x86_64-windows' Makefile &&
      grep -q '^x86_64_CC = x86_64-w64-mingw32-gcc' Makefile ) ||
      { if [ -f "$W/build-$v/configure.log" ]; then echo "--- build-$v/configure.log:"; tail -n 30 "$W/build-$v/configure.log"; fi
        grep '^x86_64_\(CC\|TARGET\) =' "$W/build-$v/Makefile" 2>/dev/null || true
        echo "Configuring the $v d3dx9_43.dll failed" >&2; exit 1; }
    printf '%s\n' "$cfg_stamp" >"$W/build-$v/.som-config-stamp"
  fi
  ( cd "$W/build-$v" && make -j4 dlls/d3dx9_43/x86_64-windows/d3dx9_43.dll >make.log 2>&1 ) ||
    { for f in configure.log make.log; do
        if [ -f "$W/build-$v/$f" ]; then echo "--- build-$v/$f:"; tail -n 30 "$W/build-$v/$f"; fi
      done
      grep '^x86_64_\(CC\|TARGET\) =' "$W/build-$v/Makefile" 2>/dev/null || true
      echo "Building the $v d3dx9_43.dll failed" >&2; exit 1; }
  install -m 644 "$W/build-$v/dlls/d3dx9_43/x86_64-windows/d3dx9_43.dll" "$W/d3dx9_43-$v.dll"
done

# Toolchain check (stock rebuild vs the engine's file) and the patches' footprint (patched vs stock)
python3 -I scripts/d3dx9-compare.py "$MINGW/bin" "$E" "$W/d3dx9_43-stock.dll" "$W/d3dx9_43-patched.dll"

rm -rf "$OUT" && mkdir -p "$OUT"
# without the debug info (the engine's has it: 2.3 MB of DWARF)
"$MINGW/bin/llvm-strip" --strip-debug -o "$OUT/d3dx9_43.dll" "$W/d3dx9_43-patched.dll"
chmod 644 "$OUT/d3dx9_43.dll"
cp "$PRISTINE/COPYING.LIB" "$PRISTINE/LICENSE" "$OUT/"
cat >"$OUT/VERSION" <<EOF
d3dx9_43.dll: Wine's d3dx9_43 (x86_64 PE) for the $ENGINE_NAME engine
sources: athei/wine $WINE_COMMIT (codeload tar.gz sha256 $WINE_SRC_SHA256)
built with llvm-mingw 20261006 (Linux) as the engine's PE side, -g -O2, debug info stripped; with it sha256 $(sha256 "$W/d3dx9_43-patched.dll")
patches, in this order:
$(for p in $PATCHES; do echo "  patches/$p.patch sha256 $(sha256 "patches/$p.patch")"; done)
EOF
echo "[d3dx9] prebuilt/d3dx9: $(cd "$OUT" && find . -type f | sed 's|^\./||' | sort | tr '\n' ' ')"
echo "[d3dx9] d3dx9_43.dll sha256 $(sha256 "$OUT/d3dx9_43.dll") (with debug info $(sha256 "$W/d3dx9_43-patched.dll"))"
