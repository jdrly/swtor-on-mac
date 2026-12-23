#!/bin/bash
# Builds the Wine ntdll.so the app ships into prebuilt/ntdll/ from the sources of the app's Wine
# engine (athei's wine-build cx-26.3.0-8, CrossOver 26.3 / Wine 11.0: athei/wine at the commit
# its release notes name), with these patches, in this order:
#   ntdll-msync-alert-fd.patch  CodeWeavers' msync port keeps a thread's msync alert index in
#                               alert_fd, which pthread_exit_wrapper then close()s as if it were
#                               a file descriptor: every thread that did an alertable wait closes
#                               an unrelated fd when it exits (a file, another thread's wineserver
#                               pipe, a kqueue). With msync it leaves it alone (as athei's
#                               12927acab0 on another branch)
#   ntdll-foreign-thread-faults.patch
#                               a fault on a thread Wine didn't create (no TEB: a dispatch
#                               worker, Metal's completion queue) faulted again inside the signal
#                               handler, and the process hung with the fault lost. The handlers
#                               now give such a fault its default action and send it again, so
#                               it ends the process (OmniTroid/wine#8, ported)
#   ntdll-msync-waits.patch     a semaphore release called __ulock_wake with no thread asleep on
#                               the semaphore, and every wait read the clock. A release now skips
#                               the call when no thread of this process sleeps on it and no other
#                               process has it, and only a wait about to sleep on a relative
#                               timeout reads the clock for its deadline
#   ntdll.so                    the unix side of ntdll (x86_64), ad-hoc signed
#   COPYING.LIB, LICENSE        Wine's license texts (LGPL-2.1-or-later), from the same sources
#   VERSION                     what it was built from
# The installer puts it into its engine copy in place of the engine's own (kept as .stock).
#
# Configured as athei's build-wine.sh at cx-26.3.0-8 configures the engine (x86_64 host,
# i386+x86_64 PE with llvm-mingw, --with-unwind, CFLAGS without -O or -g: the engine's Wine is
# built unoptimized, macOS 26.0 minimum), against the macOS 26.5 SDK the engine was built with
# (the Command Line Tools' MacOSX26.5.sdk; a newer SDK has pipe2, which the engine's ntdll.so
# does not use), except that gnutls, SDL and freetype are left out (x86_64 Homebrew libraries
# athei's CI has; ntdll uses none of them). It builds the unpatched ntdll.so too, and
# scripts/ntdll-compare.py checks that it is the engine's in exports, imports, libraries and
# the code of every function (the toolchain is right), and that the patches change only
# pthread_exit_wrapper, the three fault handlers and msync's semaphore release and waits (with
# the patches' own functions). The
# files are not byte for byte the engine's: athei linked with Xcode 26's ld, which lays out a
# section and the stubs differently from the ld here.
#
# The sources: .cache/ (sha256-checked), else $WINE_SRC_CACHE (default the copy in
# ~/Library/Application Support/swtor-mac-proper/source-cache: the commit is on no branch of
# athei/wine any more), else codeload.github.com.
#
#   scripts/build-ntdll.sh       work dir: $NTDLL_WORK (default /tmp/swtor-on-mac-ntdll)
#
# Needs Xcode, the Command Line Tools with the macOS 26.5 SDK, Rosetta and Homebrew bison. The
# result does not depend on the work dir (no debug info; reproducible link).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
# shellcheck source=scripts/cache-env.sh
. scripts/cache-env.sh
OUT="$ROOT/prebuilt/ntdll"
PATCHES="ntdll-msync-alert-fd ntdll-foreign-thread-faults ntdll-msync-waits"
W="${NTDLL_WORK:-/tmp/swtor-on-mac-ntdll}"
case "$W" in *" "*) echo "NTDLL_WORK must not contain spaces (Wine's makefiles break on them)" >&2; exit 1 ;; esac
SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
[ -d "$SDK" ] || { echo "Needs the macOS 26.5 SDK at $SDK (the engine's; Command Line Tools)" >&2; exit 1; }

# the same pins as scripts/build-winemac.sh
WINE_COMMIT="$(sed -n 's/^WINE_COMMIT=//p' scripts/build-winemac.sh)"
WINE_SRC_SHA256="$(sed -n 's/^WINE_SRC_SHA256=//p' scripts/build-winemac.sh)"
WINE_SRC_URL=https://codeload.github.com/athei/wine/tar.gz/$WINE_COMMIT
WINE_SRC_CACHE="${WINE_SRC_CACHE:-$HOME/Library/Application Support/swtor-mac-proper/source-cache/athei-wine-${WINE_COMMIT:0:12}.tar.gz}"
MINGW_URL="$(sed -n 's/^MINGW_URL=//p' scripts/build-winemac.sh)"
MINGW_SHA256="$(sed -n 's/^MINGW_SHA256=//p' scripts/build-winemac.sh)"
ENGINE_NAME="$(sed -n 's/^ENGINE_NAME=//p' src/som.sh)"
ENGINE_URL="$(sed -n 's/^ENGINE_URL=//p' src/som.sh)"
ENGINE_SHA256="$(sed -n 's/^ENGINE_SHA256=//p' src/som.sh)"
ENGINE_NTDLL_SHA256="$(sed -n 's/^ENGINE_NTDLL_SHA256=//p' src/som.sh)"

PRISTINE=$(som_ensure_wine_src "$WINE_COMMIT" "$WINE_SRC_URL" "$WINE_SRC_SHA256" "$WINE_SRC_CACHE" "$ROOT")
MINGW=$(som_ensure_llvm_mingw macos "$MINGW_URL" "$MINGW_SHA256" "$ROOT")
ENGINE_DIR=$(som_ensure_engine_extract "$ENGINE_URL" "$ENGINE_SHA256" "" "$ROOT" wine/lib/wine/x86_64-unix/ntdll.so)
E="$ENGINE_DIR/lib/wine/x86_64-unix/ntdll.so"
[ "$(som_sha256_file "$E")" = "$ENGINE_NTDLL_SHA256" ] ||
  { echo "The engine's ntdll.so is not the one src/som.sh expects (ENGINE_NTDLL_SHA256)" >&2; exit 1; }

mkdir -p "$W"
patch_files=()
for p in $PATCHES; do patch_files+=("patches/$p.patch"); done
som_sync_patched_tree "$PRISTINE" "$W/src-patched" "$WINE_COMMIT" "${patch_files[@]}"

export MACOSX_DEPLOYMENT_TARGET=26.0 SDKROOT="$SDK"
export ZERO_AR_DATE=1 SOURCE_DATE_EPOCH=0
som_setup_ccache ""
rm -rf "$W/cross-bin" && mkdir "$W/cross-bin"
for t in "$MINGW/bin/"x86_64-w64-mingw32-* "$MINGW/bin/"i686-w64-mingw32-*; do
  name="${t##*/}"
  case "$SOM_CCACHE:$name" in
    ccache:*-gcc|ccache:*-g++|ccache:*-clang|ccache:*-clang++)
      printf '#!/bin/sh\nexec ccache "%s" "$@"\n' "$t" >"$W/cross-bin/$name" ;;
    *)
      printf '#!/bin/sh\nexec "%s" "$@"\n' "$t" >"$W/cross-bin/$name" ;;
  esac
  chmod 755 "$W/cross-bin/$name"
done
PATH="$W/cross-bin:$(brew --prefix bison)/bin:$PATH:$MINGW/bin"   # flex: /usr/bin's
export PATH
NCPU="$(sysctl -n hw.ncpu)"
# athei's list, with gnutls, sdl (and freetype, which it leaves to configure) off
opts="--enable-archs=i386,x86_64 --with-coreaudio --with-mingw --with-opencl --with-unwind
  --without-gnutls --without-sdl --without-freetype
  --without-alsa --without-capi --without-cups --without-dbus --without-ffmpeg --without-fontconfig
  --without-gettext --without-gphoto --without-gssapi --without-gstreamer --without-hwloc
  --without-inotify --without-krb5 --without-netapi --without-oss --without-pcap --without-pcsclite
  --without-pulse --without-sane --without-udev --without-usb --without-v4l2 --without-vulkan
  --without-wayland --without-x"
for v in stock patched; do
  echo "[ntdll] building $v (log: $W/build-$v/make.log)"
  if [ "$v" = stock ]; then src_dir="$PRISTINE"; else src_dir="$W/src-patched"; fi
  cfg_stamp="$WINE_COMMIT|$MINGW_SHA256|$SDK|$SOM_CCACHE|$src_dir"
  if [ ! -f "$W/build-$v/Makefile" ] || [ "$(cat "$W/build-$v/.som-config-stamp" 2>/dev/null || true)" != "$cfg_stamp" ]; then
    rm -rf "$W/build-$v" && mkdir -p "$W/build-$v"
    # ($opts: word splitting on purpose)
    # shellcheck disable=SC2086
    ( cd "$W/build-$v" &&
      arch -x86_64 "$src_dir/configure" $opts --host=x86_64-apple-darwin \
        CC="${SOM_CCACHE:+$SOM_CCACHE }clang -arch x86_64" CROSSCC="${SOM_CCACHE:+$SOM_CCACHE }clang -arch x86_64" CFLAGS="" \
        x86_64_CC="$W/cross-bin/x86_64-w64-mingw32-clang" i386_CC="$W/cross-bin/i686-w64-mingw32-clang" \
        >configure.log 2>&1 &&
      grep -qx '#define HAVE_LIBUNWIND 1' include/config.h && grep -qx '/\* #undef HAVE_PIPE2 \*/' include/config.h ) ||
      { tail -30 "$W/build-$v/configure.log" 2>/dev/null; exit 1; }
    printf '%s\n' "$cfg_stamp" >"$W/build-$v/.som-config-stamp"
  fi
  ( cd "$W/build-$v" && make -j"$NCPU" dlls/ntdll/ntdll.so >make.log 2>&1 ) ||
    { tail -30 "$W/build-$v/configure.log" "$W/build-$v/make.log" 2>/dev/null; exit 1; }
  install -m 755 "$W/build-$v/dlls/ntdll/ntdll.so" "$W/ntdll-$v.so"
done

# Toolchain check (stock rebuild vs the engine's file) and the patches' footprint (patched vs stock)
python3 -I scripts/ntdll-compare.py "$E" "$W/ntdll-stock.so" "$W/ntdll-patched.so"

rm -rf "$OUT" && mkdir -p "$OUT"
# with its symbols, as the engine's (crash reports name the functions); an ad-hoc signature
# (the release signs the app's copy with its Developer ID)
install -m 755 "$W/ntdll-patched.so" "$OUT/ntdll.so"
codesign --force --sign - "$OUT/ntdll.so" 2>/dev/null
cp "$PRISTINE/COPYING.LIB" "$PRISTINE/LICENSE" "$OUT/"
cat >"$OUT/VERSION" <<EOF
ntdll.so: Wine's ntdll (x86_64 unix side) for the $ENGINE_NAME engine
sources: athei/wine $WINE_COMMIT (codeload tar.gz sha256 $WINE_SRC_SHA256)
configured as the engine (athei/wine-build build-wine.sh), macOS 26.5 SDK, unsigned sha256 $(shasum -a 256 "$W/ntdll-patched.so" | cut -d' ' -f1)
patches, in this order:
$(for p in $PATCHES; do echo "  patches/$p.patch sha256 $(shasum -a 256 "patches/$p.patch" | cut -d' ' -f1)"; done)
EOF
echo "[ntdll] prebuilt/ntdll: $(cd "$OUT" && find . -type f | sed 's|^\./||' | sort | tr '\n' ' ')"
echo "[ntdll] ntdll.so sha256 $(shasum -a 256 "$OUT/ntdll.so" | cut -d' ' -f1) (unsigned $(shasum -a 256 "$W/ntdll-patched.so" | cut -d' ' -f1)), LC_UUID $(dwarfdump -u "$OUT/ntdll.so" | awk '{ print $2 }')"
