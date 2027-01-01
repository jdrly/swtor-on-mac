#!/bin/bash
# SWTOR_ON_MAC_STANDIN=1 stages offline component fixtures for CI.
#   ./build.sh                 build into dist/, ad-hoc signed (for CI & fixture tests)
#   ./build.sh --fast          restage only changed scripts/binaries when launcher stamp matches
#   ./build.sh --test-model    run launcher tests against the resources in dist/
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
# SWTOR_ON_MAC_COMPILE_ONLY=1 checks the Swift sources without touching dist/.
#
# Signing for distribution (Developer ID, hardened runtime, notarization, DMG) is
# scripts/release.sh, which re-signs a copy of dist/ inside out.
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$PWD"
# shellcheck source=scripts/cache-env.sh
. scripts/cache-env.sh
som_begin_staging

OPT_FAST=0
OPT_SIGN=0
OPT_ADHOC=0
OPT_INSTALL=0
TEST_MODEL=0
STAGE_ONLY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --fast) OPT_FAST=1 ;;
    --sign) OPT_SIGN=1 ;;
    --adhoc) OPT_ADHOC=1 ;;
    --install) OPT_INSTALL=1 ;;
    --test-model) TEST_MODEL=1 ;;
    --stage-only)
      STAGE_ONLY=${2:-}
      case "$STAGE_ONLY" in *.app) ;; *) echo "--stage-only needs a folder named <name>.app" >&2; exit 2 ;; esac
      shift ;;
    -h|--help)
      echo "usage: $0 [--fast] [--sign|--adhoc] [--install] | --stage-only <dir.app> | --test-model"
      exit 0 ;;
    *)
      echo "Unknown option: $1 (supported: --fast, --sign, --adhoc, --install, --stage-only, --test-model)" >&2
      exit 2 ;;
  esac
  shift
done
if [ "$TEST_MODEL" = 1 ] && [ "$OPT_FAST$OPT_SIGN$OPT_ADHOC$OPT_INSTALL$STAGE_ONLY" != 0000 ]; then
  echo "--test-model can't be combined with other options" >&2; exit 2
fi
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
APP_VERSION=${SWTOR_ON_MAC_VERSION:-0.3.0-dev.1}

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
  if ! [[ $v =~ $re ]] || [[ $v = 0.0.0-dev.* ]]; then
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

# Sparkle (app updates, as in SWGL on Mac): unpacked once into the shared host cache.
SPARKLE="$(som_ensure_sparkle "$SPARKLE_VERSION" "$SPARKLE_URL" "$SPARKLE_SHA256")"

KIT="$(som_ensure_kit)"
if [ -z "$STAGE_ONLY" ]; then
  swift_flags=(-j 4 -parse-as-library -target arm64-apple-macos15.0
    -strict-concurrency=complete -swift-version 6 -warnings-as-errors
    -F "$SPARKLE" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
  for list in standalone-base-sources.list launcher-sources.list; do
    while IFS= read -r file || [ -n "$file" ]; do
      swift_flags+=("$KIT/Sources/$file")
    done <"$KIT/$list"
  done
  if [ "$TEST_MODEL" = 1 ]; then
    som_mktemp -d "${TMPDIR:-/tmp}/swtor-model.XXXXXX"
    contents="$som_part/SWTOR on Mac.app/Contents"
    mkdir -p "$contents/MacOS"
    cp "$APP/Contents/Info.plist" "$contents/"
    ln -s "$APP/Contents/Frameworks" "$APP/Contents/Resources" "$contents/"
    swiftc -O "${swift_flags[@]}" -D SWTOR_MODEL_TESTS -o "$contents/MacOS/SWTORonMac" \
      src/native/launcher/*.swift src/native/tests/SWTORModelTests.swift
    "$contents/MacOS/SWTORonMac" --test-model
    exit 0
  fi
  if [ -n "${SWTOR_ON_MAC_COMPILE_ONLY:-}" ]; then
    rm -rf "$ROOT/.cache/compile-check" && mkdir -p "$ROOT/.cache/compile-check"
    swiftc "${swift_flags[@]}" -o "$ROOT/.cache/compile-check/SWTORonMac" src/native/launcher/*.swift
    echo "The window compiles ($CHANNEL channel, $APP_VERSION)"
    exit 0
  fi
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

component_mode=--bundle
if [ "${SWTOR_ON_MAC_STANDIN:-0}" = 1 ]; then
  [ "$SIGN_MODE" = adhoc ] && [ "$OPT_INSTALL" = 0 ] || { echo "STANDIN is for fixtures only" >&2; exit 1; }
  component_mode=--standin
fi
if [ "$CHANNEL" = release ] && { [ "$component_mode" = --standin ] ||
  [ -n "${SWTOR_ON_MAC_COMPONENTS_DIR:-}${SWTOR_ON_MAC_KIT_DIR:-}" ]; }; then
  echo "Release builds require pinned components and Launcher Kit" >&2; exit 1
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
    chmod 644 "$dst"
    return 0
  fi
  chmod 644 "$tmp"
  mv "$tmp" "$dst"
  STAGE_CHANGED=1
}

stage_licenses() {
  local L=$1 notice
  install_if_changed 644 LICENSE "$L/SWTOR-on-Mac-LICENSE.txt"
  install_if_changed 644 THIRD_PARTY_NOTICES.md "$L/THIRD_PARTY_NOTICES.md"
  install_if_changed 644 "$SPARKLE/LICENSE" "$L/sparkle/LICENSE"
  install_if_changed 644 "$KIT/LICENSE" "$L/LICENSE-onmac-kit.txt"
  for notice in src/assets/launcher/Licenses/*.txt; do
    install_if_changed 644 "$notice" "$L/${notice##*/}"
  done
  install_if_changed 644 "$KIT/Resources/Fonts/BarlowCondensed-OFL.txt" "$L/BarlowCondensed-OFL.txt"
}

stage_metadata() {
  local R="$1" tree SOURCE
  som_mktemp "${TMPDIR:-/tmp}/som-props.XXXXXX"
  printf 'version=%s\nbuild=%s\nchannel=%s\n' "$APP_VERSION" "$BUNDLE_VERSION" "$CHANNEL" >"$som_part"
  write_file_if_changed "$R/app.properties" "$som_part"
  som_part=""

  if tree=$(git -C "$ROOT" rev-parse -q --verify 'HEAD^{tree}' 2>/dev/null); then
    if [ -z "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ]; then SOURCE="$tree clean"; else SOURCE="$tree changed"; fi
  else
    SOURCE=unknown
  fi
  som_mktemp "${TMPDIR:-/tmp}/som-vers.XXXXXX"
  printf 'app %s\ncomponents %s\nsparkle %s\nsdk %s\nsource %s\n' "$APP_VERSION" \
    "$(som_sha256_file "$R/prebuilt.lock")" "$SPARKLE_VERSION" "$sdk" "$SOURCE" >"$som_part"
  write_file_if_changed "$R/VERSIONS" "$som_part"
  som_part=""
}

# stage_bundle <app folder>: everything of the app that nothing compiles or signs: Info.plist,
# the scripts, fonts, drivers and licenses. The full build and --stage-only both take it from here.
stage_bundle() {
  local app=$1 R="$1/Contents/Resources"
  mkdir -p "$R"
  sed -e "s/@VERSION@/$APP_VERSION/g" -e "s/@BUILD@/$BUNDLE_VERSION/g" -e "s/@CHANNEL@/$CHANNEL/g" \
    src/Info.plist >"$app/Contents/Info.plist"
  # Development builds: no automatic update checks (Sparkle);
  # SWTOR on Mac > Check for Updates… still works and offers only newer versions (see above).
  [ "$CHANNEL" = release ] || plutil -replace SUEnableAutomaticChecks -bool NO "$app/Contents/Info.plist"
  plutil -lint -s "$app/Contents/Info.plist"
  printf 'APPL????' >"$app/Contents/PkgInfo"

  install -m 755 src/som-shim.sh "$R/som.sh"
  cp -R src/backend "$R/backend"
  install -m 755 src/collect-logs.sh "$R/collect-logs.sh"
  install -m 755 scripts/session-report.sh "$R/session-report.sh"
  mkdir -p "$R/scripts"
  install -m 755 scripts/stage-components.sh scripts/cache-env.sh "$R/scripts/"
  scripts/stage-components.sh "$component_mode" "$R/components-arm64"
  install -m 644 "$R/components-arm64/VERSION" "$R/prebuilt.lock"
  mkdir -p "$R/Fonts" "$R/Art"
  install -m 644 "$KIT/Resources/Fonts/BarlowCondensed-Bold.ttf" "$R/Fonts/"
  install -m 644 src/assets/launcher/Fonts/Inter.ttf "$R/Fonts/"
  install -m 644 src/assets/launcher/Icons/*.svg "$R/Art/"
  install -m 644 src/assets/launcher/Art/swtor-background.jpg src/assets/launcher/Art/wallpaper-*.jpg \
    src/assets/launcher/Art/swtor-logo.png "$R/Art/"
  stage_licenses "$R/Licenses"
  stage_metadata "$R"
}

if [ -n "$STAGE_ONLY" ]; then
  rm -rf "$STAGE_ONLY"
  stage_bundle "$STAGE_ONLY"
  echo "Staged $STAGE_ONLY (nothing compiled or signed)"
  exit 0
fi

# Launcher stamp stored outside the .app bundle so binary-diff stays clean.
STAMPS_DIR="$SWTOR_ON_MAC_CACHE_DIR/stamps"
WORKTREE_ID="$(printf '%s' "$APP" | som_sha256_stdin | cut -c1-16)"
STAMP_FILE="$STAMPS_DIR/app-$WORKTREE_ID.stamp"
swiftc_ver="$(swiftc --version 2>/dev/null | head -n 2)"
clang_ver="$(clang --version 2>/dev/null | head -n 2)"
LAUNCHER_STAMP=$({
  printf 'sparkle=%s:%s\nchannel=%s\napp_ver=%s\nbundle_ver=%s\nmin=%s\nsdk=%s\nsign=%s:%s\nswift=%s\nclang=%s\n' \
    "$SPARKLE_VERSION" "$SPARKLE_SHA256" "$CHANNEL" "$APP_VERSION" "$BUNDLE_VERSION" \
    "$MACOS_MIN" "$sdk" "$SIGN_MODE" "$([ "$SIGN_MODE" = devid ] && echo "$SIGN_IDENTITY" || echo adhoc)" \
    "$swiftc_ver" "$clang_ver"
  printf 'flag=%s\n' "${swift_flags[@]}"
  som_sha256_file build.sh
  som_sha256_file scripts/cache-env.sh
  printf 'info=%s\n' "$(som_sha256_file src/Info.plist)"
  som_hash_tree src/native
  som_hash_tree src/AppIcon.icon
  printf '%s\n' "$component_mode" "$(som_sha256_file prebuilt.lock)" "$(som_sha256_file scripts/stage-components.sh)"
  if [ -d src/d9mt ]; then som_hash_tree src/d9mt; fi
  if [ "$component_mode" = --bundle ] && [ -n "${SWTOR_ON_MAC_DX12_SEED:-}" ]; then
    [ ! -L "$SWTOR_ON_MAC_DX12_SEED" ] && [ -f "$SWTOR_ON_MAC_DX12_SEED" ] || exit 1
    som_sha256_file "$SWTOR_ON_MAC_DX12_SEED"
  fi
  if [ -n "${SWTOR_ON_MAC_COMPONENTS_DIR:-}" ]; then som_hash_tree "$SWTOR_ON_MAC_COMPONENTS_DIR"; fi
  som_hash_tree src/helpers
  som_hash_tree src/assets/launcher
  som_hash_tree "$KIT"
  som_hash_tree src/entitlements
} | som_sha256_stdin)

dock_alternates=(revan malgus jadus)
has_launcher_icons() {
  local resources=$1 icon
  som_has_appicon "$resources" || return 1
  for icon in republic "${dock_alternates[@]}"; do
    [ -s "$resources/Art/dock-$icon.icns" ] || return 1
  done
}

DO_FAST=0
if [ "$OPT_FAST" = 1 ]; then
  if [ -d "$APP" ] && [ -x "$APP/Contents/MacOS/SWTORonMac" ] &&
     [ -d "$APP/Contents/Frameworks/Sparkle.framework" ] &&
     has_launcher_icons "$APP/Contents/Resources" &&
     [ -f "$STAMP_FILE" ] && [ "$(cat "$STAMP_FILE" 2>/dev/null || true)" = "$LAUNCHER_STAMP" ]; then
    DO_FAST=1
  else
    echo "Fast restage: launcher stamp changed or dist/ missing; running full build"
  fi
fi

if [ "$DO_FAST" = 1 ]; then
  R="$APP/Contents/Resources"
  STAGE_CHANGED=0
  install_if_changed 755 scripts/cache-env.sh "$R/scripts/cache-env.sh"

  install_if_changed 755 src/som-shim.sh "$R/som.sh"
  if ! diff -qr src/backend "$R/backend" >/dev/null 2>&1 || [ ! -x "$R/backend/main.sh" ]; then
    rm -rf "$R/backend"
    cp -R src/backend "$R/backend"
    STAGE_CHANGED=1
  fi
  install_if_changed 755 src/collect-logs.sh "$R/collect-logs.sh"
  install_if_changed 755 scripts/session-report.sh "$R/session-report.sh"
  stage_licenses "$R/Licenses"
  stage_metadata "$R"
  if [ "$STAGE_CHANGED" = 1 ] || ! codesign --verify --deep --strict "$APP" 2>/dev/null; then
    sign_with_entitlements "$ENT/app.plist" "$APP"
    codesign --verify --deep --strict "$APP"
    echo "Restaged $APP (fast, $SIGN_MODE)"
  else
    echo "Up to date: $APP (fast, $SIGN_MODE)"
  fi
else
  echo "Assembling $APP"
  swift_bin="$(som_ensure_swift_binary "$ROOT/src/native/launcher" "$SPARKLE_VERSION" "$SPARKLE_SHA256" "$sdk" "${swift_flags[@]}")"
  helpers_dir="$(som_ensure_helpers "$ROOT/src/helpers/hold-launcher/hold_launcher.c" "$MACOS_MIN" "$sdk")"
  icon_min=$(plutil -extract LSMinimumSystemVersion raw src/Info.plist)
  icon_dir=$(som_ensure_appicon "$ROOT/src/AppIcon.icon" "$icon_min" "$sdk")
  dock_dirs=()
  for i in "${!dock_alternates[@]}"; do
    icon_src="$ROOT/src/assets/launcher/DockIcons/${dock_alternates[i]}/AppIcon.icon"
    dock_dirs[i]=$(som_ensure_appicon "$icon_src" "$icon_min" "$sdk")
  done

  rm -f "$STAMP_FILE"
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


  mkdir -p "$R/helpers"
  install -m 755 "$helpers_dir/hold-launcher" "$R/helpers/hold-launcher"

  # I keep only the default catalog so the alternates cannot replace the bundle icon.
  cp "$icon_dir/Assets.car" "$icon_dir/AppIcon.icns" "$R/"
  cp "$icon_dir/AppIcon.icns" "$R/Art/dock-republic.icns"
  for i in "${!dock_alternates[@]}"; do
    cp "${dock_dirs[i]}/AppIcon.icns" "$R/Art/dock-${dock_alternates[i]}.icns"
  done

  xattr -cr "$APP"
  # Sign inside out (Developer ID + hardened runtime when --sign or --install; ad-hoc otherwise).
  for h in "$R/helpers/"*; do sign_with_entitlements "$ENT/helpers.plist" "$h"; done
  if [ "$component_mode" != --standin ] && [ ! -e "$R/components-arm64/STANDIN" ]; then
    while IFS= read -r -d '' f; do sign_item "$f"; done < <(find "$R/components-arm64" -name '*.so' -print0)
    scripts/stage-components.sh --after-signing "$R/components-arm64"
  fi
  fw="$APP/Contents/Frameworks/Sparkle.framework"
  for f in "$fw/Versions/B/Autoupdate" "$fw/Versions/B/Updater.app" "$fw"; do sign_item "$f"; done
  sign_with_entitlements "$ENT/app.plist" "$APP"
  codesign --verify --deep --strict "$APP"

  mkdir -p "$STAMPS_DIR"
  printf '%s\n' "$LAUNCHER_STAMP" >"$STAMP_FILE"
  echo "Built $APP ($(du -sh "$APP" | cut -f1), $SIGN_MODE)"
fi

if [ "$OPT_INSTALL" = 1 ]; then
  rm -rf "/Applications/SWTOR on Mac.app"
  ditto "$APP" "/Applications/SWTOR on Mac.app"
  echo "Installed to /Applications/SWTOR on Mac.app"
fi
