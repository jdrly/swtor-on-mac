#!/bin/bash
# Fast local restaging of updated scripts and driver binaries into an installed macOS app bundle
# (default: /Applications/SWTOR on Mac.app), signing only changed Mach-Os plus the outer app
# with Developer ID + hardened runtime and verifying with codesign --verify --deep --strict.
# Strictly macOS /bin/bash 3.2 compatible.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
# shellcheck source=scripts/cache-env.sh
. scripts/cache-env.sh

TARGET="/Applications/SWTOR on Mac.app"
MULLION_DIR="${SWTOR_ON_MAC_MULLION_DIR:-}"
D9MT_DIR="$ROOT/prebuilt/d9mt"
IDENTITY="${SWTOR_ON_MAC_SIGN_IDENTITY:-Developer ID Application: Jan Drly (3JT82CY6ZK)}"
OPT_ADHOC=0
OPT_DRY_RUN=0

usage() {
  cat <<'EOF'
usage: scripts/restage-mac.sh [options] [target.app]
  --target <path>        Target .app bundle (default: /Applications/SWTOR on Mac.app)
  --mullion-dir <dir>    Restage local Mullion binaries from <dir> (development builds only)
  --d9mt-dir <dir>       Restage d9mt binaries from <dir> (default: prebuilt/d9mt)
  --identity <id>        Developer ID Application identity override
  --adhoc                Sign ad-hoc instead of Developer ID (explicit opt-in)
  --dry-run              Show what would be updated without modifying the target app
  -h, --help             Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --target) [ $# -ge 2 ] || { echo "--target needs a path" >&2; exit 2; }; TARGET=$2; shift 2 ;;
    --target=*) TARGET="${1#--target=}"; shift ;;
    --mullion-dir) [ $# -ge 2 ] || { echo "--mullion-dir needs a path" >&2; exit 2; }; MULLION_DIR=$2; shift 2 ;;
    --mullion-dir=*) MULLION_DIR="${1#--mullion-dir=}"; shift ;;
    --d9mt-dir) [ $# -ge 2 ] || { echo "--d9mt-dir needs a path" >&2; exit 2; }; D9MT_DIR=$2; shift 2 ;;
    --d9mt-dir=*) D9MT_DIR="${1#--d9mt-dir=}"; shift ;;
    --identity) [ $# -ge 2 ] || { echo "--identity needs a value" >&2; exit 2; }; IDENTITY=$2; shift 2 ;;
    --identity=*) IDENTITY="${1#--identity=}"; shift ;;
    --adhoc) OPT_ADHOC=1; shift ;;
    --dry-run) OPT_DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    *) TARGET=$1; shift ;;
  esac
done

[ -d "$TARGET" ] || { echo "Missing target app: $TARGET (run ./build.sh --install first)" >&2; exit 1; }
R="$TARGET/Contents/Resources"
[ -f "$R/app.properties" ] && [ -e "$TARGET/Contents/MacOS/SWTORonMac" ] ||
  { echo "Not a valid SWTOR on Mac app bundle: $TARGET" >&2; exit 1; }

CHANNEL="$(sed -n 's/^channel=//p' "$R/app.properties")"
ENT="$ROOT/src/entitlements"

SIGN_MODE=devid
if [ "$OPT_ADHOC" = 1 ] || [ "${SWTOR_ON_MAC_ADHOC:-0}" = 1 ]; then
  SIGN_MODE=adhoc
elif [ "$OPT_DRY_RUN" = 0 ]; then
  if ! command -v security >/dev/null 2>&1 || ! security find-identity -v -p codesigning 2>/dev/null | grep -Fq "$IDENTITY"; then
    echo "Signing identity not found in keychain: $IDENTITY (unlock keychain, set SWTOR_ON_MAC_SIGN_IDENTITY, or pass --adhoc)" >&2
    exit 1
  fi
fi

if [ -n "$MULLION_DIR" ]; then
  [ "$CHANNEL" != release ] || { echo "--mullion-dir / SWTOR_ON_MAC_MULLION_DIR is for development builds only" >&2; exit 1; }
  [ -d "$MULLION_DIR" ] || { echo "Missing Mullion dir: $MULLION_DIR" >&2; exit 1; }
fi

MULLION_FILES="$(sed -n '/^MULLION_FILES="/,/"$/p' src/som.sh | tr -d '"' | sed 's/^MULLION_FILES=//')"
STAMPS_DIR="$SWTOR_ON_MAC_CACHE_DIR/stamps"
TARGET_ABS="$(cd "$TARGET" && pwd -P)"
TARGET_ID="$(printf '%s' "$TARGET_ABS" | som_sha256_stdin | cut -c1-16)"
MACHO_FILE="$STAMPS_DIR/restage-$TARGET_ID.macho"

sign_item() {
  if [ "$SIGN_MODE" = devid ]; then
    codesign --force --timestamp --options runtime --sign "$IDENTITY" "$@"
  else
    codesign --force --sign - "$@"
  fi
}

sign_app() {
  if [ "$SIGN_MODE" = devid ]; then
    codesign --force --timestamp --options runtime --entitlements "$ENT/app.plist" --sign "$IDENTITY" "$TARGET"
  else
    codesign --force --sign - "$TARGET"
  fi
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

changed=0
changed_files=()
changed_machos=()

restage_file() {
  local mode=$1 src=$2 dst=$3 rel=$4
  [ -f "$src" ] || { echo "Missing source file: $src" >&2; exit 1; }
  if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
    return 0
  fi
  changed=1
  changed_files+=("$rel")
  if [ "$OPT_DRY_RUN" = 1 ]; then
    echo "[dry-run] update $rel"
  else
    mkdir -p "$(dirname "$dst")"
    install -m "$mode" "$src" "$dst"
  fi
}

restage_macho() {
  local src=$1 dst=$2 rel=$3
  [ -f "$src" ] || { echo "Missing Mach-O source: $src" >&2; exit 1; }
  if macho_unchanged "$rel" "$src" "$dst"; then
    return 0
  fi
  changed=1
  changed_files+=("$rel")
  changed_machos+=("$dst")
  if [ "$OPT_DRY_RUN" = 1 ]; then
    echo "[dry-run] update & re-sign $rel"
  else
    mkdir -p "$(dirname "$dst")"
    install -m 755 "$src" "$dst"
  fi
}

# (before anything of the target changes)
scripts/check-pe-arch.sh x86_64 "$D9MT_DIR/d3d9.dll" "$D9MT_DIR/winemetal.dll" \
  "$ROOT/prebuilt/winemac/x86_64-windows/winemac.drv" "$ROOT/prebuilt/d3dx9/d3dx9_43.dll" \
  ${MULLION_DIR:+"$MULLION_DIR/x86_64-windows/"*.dll}
scripts/check-pe-arch.sh i386 "$ROOT/prebuilt/winemac/i386-windows/winemac.drv"

# Scripts and config
restage_file 755 "$ROOT/src/som.sh" "$R/som.sh" "som.sh"
restage_file 755 "$ROOT/src/collect-logs.sh" "$R/collect-logs.sh" "collect-logs.sh"
restage_file 755 "$ROOT/scripts/session-report.sh" "$R/session-report.sh" "session-report.sh"
restage_file 644 "$ROOT/src/wine-wrapper.sh" "$R/wine-wrapper.sh" "wine-wrapper.sh"
restage_file 644 "$ROOT/src/dxvk.conf" "$R/dxvk.conf" "dxvk.conf"
if [ "$CHANNEL" = dev ]; then
  restage_file 755 "$ROOT/scripts/d9mt-ab.sh" "$R/d9mt-ab.sh" "d9mt-ab.sh"
fi

# d9mt binaries
restage_file 644 "$D9MT_DIR/d3d9.dll" "$R/d9mt/d3d9.dll" "d9mt/d3d9.dll"
restage_file 644 "$D9MT_DIR/winemetal.dll" "$R/d9mt/winemetal.dll" "d9mt/winemetal.dll"
restage_file 644 "$D9MT_DIR/VERSION" "$R/d9mt/VERSION" "d9mt/VERSION"
restage_macho "$D9MT_DIR/winemetal.so" "$R/d9mt/winemetal.so" "d9mt/winemetal.so"

# Wine driver binaries
restage_macho "$ROOT/prebuilt/winemac/winemac.so" "$R/wine/winemac.so" "wine/winemac.so"
restage_file 644 "$ROOT/prebuilt/winemac/x86_64-windows/winemac.drv" "$R/wine/x86_64-windows/winemac.drv" "wine/x86_64-windows/winemac.drv"
restage_file 644 "$ROOT/prebuilt/winemac/i386-windows/winemac.drv" "$R/wine/i386-windows/winemac.drv" "wine/i386-windows/winemac.drv"
restage_macho "$ROOT/prebuilt/ntdll/ntdll.so" "$R/wine/ntdll.so" "wine/ntdll.so"
restage_file 644 "$ROOT/prebuilt/d3dx9/d3dx9_43.dll" "$R/wine/x86_64-windows/d3dx9_43.dll" "wine/x86_64-windows/d3dx9_43.dll"

# Optional local Mullion override (development builds only)
if [ -n "$MULLION_DIR" ]; then
  for f in $MULLION_FILES VERSION; do
    [ -f "$MULLION_DIR/$f" ] || { echo "Missing $MULLION_DIR/$f" >&2; exit 1; }
  done
  for f in $MULLION_FILES; do
    case "$f" in
      *.so) restage_macho "$MULLION_DIR/$f" "$R/mullion/$f" "mullion/$f" ;;
      *) restage_file 644 "$MULLION_DIR/$f" "$R/mullion/$f" "mullion/$f" ;;
    esac
  done
  restage_file 644 "$MULLION_DIR/VERSION" "$R/mullion/VERSION" "mullion/VERSION"
  if [ "$OPT_DRY_RUN" = 0 ]; then
    tmp_local=$(mktemp "${TMPDIR:-/tmp}/som-restage-local.XXXXXX")
    # shellcheck disable=SC2086 # (MULLION_FILES holds paths)
    ( cd "$MULLION_DIR" && shasum -a 256 VERSION $MULLION_FILES | shasum -a 256 | cut -d' ' -f1 ) >"$tmp_local"
    if [ ! -f "$R/mullion/LOCAL" ] || ! cmp -s "$tmp_local" "$R/mullion/LOCAL"; then
      mv "$tmp_local" "$R/mullion/LOCAL"
      changed=1
    else
      rm -f "$tmp_local"
    fi
  else
    echo "[dry-run] update mullion/LOCAL"
  fi
fi

if [ -f "$R/VERSIONS" ]; then
  if tree=$(git -C "$ROOT" rev-parse -q --verify 'HEAD^{tree}' 2>/dev/null); then
    if [ -z "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ]; then SOURCE="$tree clean"; else SOURCE="$tree changed"; fi
  else
    SOURCE=unknown
  fi
  cur_source=$(sed -n 's/^source //p' "$R/VERSIONS")
  if [ "$cur_source" != "$SOURCE" ]; then
    changed=1
    changed_files+=("VERSIONS")
    if [ "$OPT_DRY_RUN" = 1 ]; then
      echo "[dry-run] update VERSIONS (source $SOURCE)"
    else
      tmp_vers=$(mktemp "${TMPDIR:-/tmp}/som-restage-vers.XXXXXX")
      awk -v s="source $SOURCE" '/^source / { print s; found = 1; next } { print } END { if (!found) print s }' "$R/VERSIONS" >"$tmp_vers"
      mv "$tmp_vers" "$R/VERSIONS"
    fi
  fi
fi

if [ "$OPT_DRY_RUN" = 1 ]; then
  echo "[dry-run] target=$TARGET channel=$CHANNEL sign=$SIGN_MODE changed=${#changed_files[@]} machos=${#changed_machos[@]}"
  exit 0
fi

if [ "$changed" = 1 ] || ! codesign --verify --deep --strict "$TARGET" 2>/dev/null; then
  for m in ${changed_machos[@]+"${changed_machos[@]}"}; do
    xattr -c "$m" 2>/dev/null || true
    sign_item "$m"
  done
  sign_app
  codesign --verify --deep --strict "$TARGET"
  mkdir -p "$STAMPS_DIR"
  {
    printf 'd9mt/winemetal.so %s %s\n' "$(som_sha256_file "$D9MT_DIR/winemetal.so")" "$(som_sha256_file "$R/d9mt/winemetal.so")"
    if [ -n "$MULLION_DIR" ] && [ -f "$MULLION_DIR/x86_64-unix/winemetal.so" ] && [ -f "$R/mullion/x86_64-unix/winemetal.so" ]; then
      printf 'mullion/x86_64-unix/winemetal.so %s %s\n' "$(som_sha256_file "$MULLION_DIR/x86_64-unix/winemetal.so")" "$(som_sha256_file "$R/mullion/x86_64-unix/winemetal.so")"
    fi
    printf 'wine/winemac.so %s %s\n' "$(som_sha256_file "$ROOT/prebuilt/winemac/winemac.so")" "$(som_sha256_file "$R/wine/winemac.so")"
    printf 'wine/ntdll.so %s %s\n' "$(som_sha256_file "$ROOT/prebuilt/ntdll/ntdll.so")" "$(som_sha256_file "$R/wine/ntdll.so")"
  } >"$MACHO_FILE"
  echo "Restaged $TARGET ($SIGN_MODE, ${#changed_files[@]} file(s), ${#changed_machos[@]} Mach-O re-signed)"
else
  echo "Up to date: $TARGET ($SIGN_MODE)"
fi
