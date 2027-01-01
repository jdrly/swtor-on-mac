#!/bin/bash
# Signs, notarizes and packages dist/SWTOR on Mac.app (run ./build.sh first), and prepares the
# update feed for Sparkle, as in SWGL on Mac:
#   release/<version>/SWTOR on Mac.app                   Developer ID, hardened runtime
#   release/<version>/SWTOR-on-Mac-<version>.dmg         signed, notarized, stapled
#   release/<version>/SWTOR-on-Mac-<version>-from-<old>.delta   delta updates from older versions
#   release/<version>/appcast.xml                       the legacy and current updates
#   release/<version>/RECEIPT                           the source tree and the files' hashes
#                                                       (scripts/release-receipt.sh; not --no-notarize)
#   release/updates/                                    DMGs of this and the 5 previous versions
# then, after scripts/release-receipt.sh verify against HEAD, creates a draft GitHub release
# v<version> at HEAD with the DMG, the deltas and appcast.xml.
# Publishing the draft makes the update live: the app reads
# https://github.com/jdrly/swtor-on-mac/releases/latest/download/appcast.xml.
#
# One notarization: submitting the disk image notarizes the app inside it too (Gatekeeper
# looks its ticket up online when the app is first opened); the ticket is stapled to the DMG.
#
# Needs the Developer ID Application identity in the keychain, a notarytool keychain profile
# (default swgl-notary: Jan's App Store Connect API key, the same team as SWGL on Mac;
# xcrun notarytool store-credentials <name> --key … --key-id … --issuer …), Sparkle's EdDSA
# key in the login keychain (Sparkle's generate_keys), gh logged in, and release notes in
# Markdown at release-notes/<version>.md (they go into the appcast and the GitHub release).
#
#   scripts/release.sh               draft the candidate prepared with --no-release
#   scripts/release.sh --sign-only   sign and verify only (for testing the signed app locally)
#   scripts/release.sh --no-notarize sign, package and build the feed, without notarizing or a
#                                    GitHub release (local dry runs and update tests)
#   scripts/release.sh --no-release  sign, notarize, staple and build the feed, without a GitHub
#                                    release (to look first)
#   scripts/release.sh --dev         X.Y.Z-dev.N and X.Y.Z-rc.N (build.sh): sign,
#                                    notarize and staple the DMG, then a GitHub pre-release with
#                                    the DMG only. No feed: releases/latest (the appcast every
#                                    install reads) stays on the last release.
#   scripts/release.sh --dev --no-release   the same without the pre-release
#
# Releases are built, checked and published on the maintainer's Mac (docs/building.md,
# *Releasing*; ADR 0007). CI builds no release and holds no signing material.
#
# Overrides: IDENTITY, NOTARY_PROFILE, or NOTARY_KEY/NOTARY_KEY_ID/NOTARY_ISSUER (an App Store
# Connect API key file instead of the keychain profile); RELEASE_DIR (default
# release), DOWNLOAD_URL_PREFIX (where the appcast points, default the version's GitHub
# release), ED_KEY_FILE (a private EdDSA key file instead of the keychain, for test keys),
# RELEASE_NOTES (the notes file).
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=scripts/cache-env.sh
. scripts/cache-env.sh
MODE="" DEV_NO_RELEASE=""
while [ "$#" -gt 0 ]; do
  case "$MODE$DEV_NO_RELEASE:$1" in
    :--sign-only|:--no-notarize|:--no-release|:--dev) MODE=$1 ;;
    --dev:--no-release) DEV_NO_RELEASE=1 ;;
    *) echo "Unknown or conflicting option: $1" >&2; exit 2 ;;
  esac
  shift
done
SRC="dist/SWTOR on Mac.app"
RELEASE_DIR="${RELEASE_DIR:-release}"
dev=0 version=""
case "$MODE" in
  --dev) dev=1 ;;
  --sign-only)
    version=$(plutil -extract CFBundleShortVersionString raw "$SRC/Contents/Info.plist")
    case "$version" in *-dev.*|*-rc.*) dev=1 ;; esac ;;
  "")
    VERSION=$(sed -n 's/^APP_VERSION=\${SWTOR_ON_MAC_VERSION:-\(.*\)}$/\1/p' build.sh)
    [[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){2,3}$ ]] || { echo "Expected a release version in build.sh" >&2; exit 1; }
    SRC="$RELEASE_DIR/$VERSION/SWTOR on Mac.app"
    [ -d "$SRC" ] || { echo "Missing prepared candidate: $SRC" >&2; exit 1; } ;;
esac
if [ "$dev" = 0 ] && [ -n "${SWTOR_ON_MAC_KIT_DIR:-}" ]; then
  echo "SWTOR_ON_MAC_KIT_DIR is for development builds only" >&2
  exit 1
fi
components="$SRC/Contents/Resources/components-arm64"
if [ "$dev" = 0 ] && [ -n "${SWTOR_ON_MAC_COMPONENTS_DIR:-}" ]; then
  echo "SWTOR_ON_MAC_COMPONENTS_DIR is for development builds only" >&2
  exit 1
fi
if [ -e "$components/STANDIN" ] || [ -L "$components/STANDIN" ] || [ "${SWTOR_ON_MAC_STANDIN:-0}" = 1 ]; then
  echo "Cannot sign STANDIN components" >&2
  exit 1
fi
if [ "$dev" = 0 ]; then
  scripts/stage-components.sh --verify-release "$components"
  cmp prebuilt.lock "${components%/*}/prebuilt.lock"
fi
IDENTITY="${IDENTITY:-Developer ID Application: Jan Drly (3JT82CY6ZK)}"
PROFILE="${NOTARY_PROFILE:-swgl-notary}"
REPO=jdrly/swtor-on-mac
ENT="$PWD/src/entitlements"
if [ -z "$version" ]; then version=$(plutil -extract CFBundleShortVersionString raw "$SRC/Contents/Info.plist"); fi
if [ -z "$MODE" ] && [ "$version" != "$VERSION" ]; then echo "Candidate version mismatch" >&2; exit 1; fi
VERSION=$version
# I keep both kinds of pre-release out of the feed.
case "$VERSION:$MODE" in
  *-dev.*:--dev|*-dev.*:--sign-only) label="development build" ;;
  *-rc.*:--dev|*-rc.*:--sign-only) label="release candidate" ;;
  *-*:*) echo "$VERSION is a pre-release: use --dev (or --sign-only)" >&2; exit 1 ;;
  *:--dev) echo "$VERSION is not a pre-release (X.Y.Z-dev.N or X.Y.Z-rc.N)" >&2; exit 1 ;;
esac
OUT="$RELEASE_DIR/$VERSION"
UPDATES="$RELEASE_DIR/updates"
APP="$OUT/SWTOR on Mac.app"
DMG="$OUT/SWTOR-on-Mac-$VERSION.dmg"
NOTES="${RELEASE_NOTES:-release-notes/$VERSION.md}"
URL_PREFIX="${DOWNLOAD_URL_PREFIX:-https://github.com/$REPO/releases/download/v$VERSION/}"
FW_REL="Contents/Frameworks/Sparkle.framework"
if [ -n "${NOTARY_KEY:-}" ]; then
  notary_auth=(--key "$NOTARY_KEY" --key-id "${NOTARY_KEY_ID:?}" --issuer "${NOTARY_ISSUER:?}")
else
  notary_auth=(--keychain-profile "$PROFILE")
fi

case "$MODE" in
  --no-notarize|--no-release)
    SPARKLE_VER="$(sed -n 's/^SPARKLE_VERSION=//p' build.sh)"
    SPARKLE_SHA="$(sed -n 's/^SPARKLE_SHA256=//p' build.sh)"
    SPARKLE_BIN="$(som_sparkle_dir "$SPARKLE_VER" "$SPARKLE_SHA")/bin"
    [ -x "$SPARKLE_BIN/generate_appcast" ] || { echo "Missing $SPARKLE_BIN; run ./build.sh" >&2; exit 1; } ;;
esac
if [ "$MODE" != --sign-only ]; then
  if [ ! -f "$NOTES" ]; then
    [ "$MODE" = --no-notarize ] || { echo "Missing release notes: $NOTES" >&2; exit 1; }
    echo "[release] note: no release notes ($NOTES)"
  fi
fi
# A release's notes in the format swonmac.com reads (release-notes/README.md): the title, then a
# one-sentence summary, and the Discord invite in Support.
case "$MODE" in
  ""|--no-release)
    . scripts/release-notes.sh
    check_release_notes_file "$NOTES" "$VERSION" ;;
esac
case "$MODE$DEV_NO_RELEASE" in
  ""|--dev)
    gh auth status >/dev/null 2>&1 || { echo "gh is not logged in" >&2; exit 1; }
    ! gh release view "v$VERSION" --repo "$REPO" >/dev/null 2>&1 || { echo "Release v$VERSION already exists" >&2; exit 1; } ;;
esac

sign() { codesign --force --timestamp --options runtime --sign "$IDENTITY" "$@"; }

# Submits $1 and polls Apple until it is processed (retrying through network errors, up to
# 3 hours); prints Apple's log and fails unless it was accepted.
notarize() {
  local id status="" deadline=$((SECONDS + 3 * 3600))
  id="$(xcrun notarytool submit "$1" "${notary_auth[@]}" --output-format json | plutil -extract id raw -)"
  echo "  submission $id"
  while [ "$SECONDS" -lt "$deadline" ]; do
    status="$(xcrun notarytool info "$id" "${notary_auth[@]}" --output-format json 2>/dev/null |
      plutil -extract status raw - 2>/dev/null || true)"
    case "$status" in Accepted|Invalid|Rejected) break ;; esac
    sleep 30
  done
  echo "  status: ${status:-unknown}"
  if [ "$status" != Accepted ]; then
    xcrun notarytool log "$id" "${notary_auth[@]}" >&2 || true
    exit 1
  fi
}

# Mounts disk image $1 read-only at directory $2.
attach() {
  # diskutil image (macOS 27) replaces the deprecated hdiutil attach.
  if diskutil image attach --readOnly --nobrowse --mountPoint "$2" "$1" >/dev/null 2>&1; then :
  else hdiutil attach -quiet -readonly -nobrowse -noverify -mountpoint "$2" "$1"; fi
}
detach() { hdiutil detach -quiet "$1" || hdiutil detach -quiet -force "$1"; }

# Copies, signs and packages the app into $DMG, and notarizes it unless --no-notarize.
package() {
  echo "[release] $VERSION: copying the app"
  rm -rf "$OUT"
  mkdir -p "$OUT"
  ditto "$SRC" "$APP"
  xattr -cr "$APP"

  echo "[release] signing nested code"
  local h fw stage
  for h in "$APP/Contents/Resources/helpers/"*; do sign --entitlements "$ENT/helpers.plist" "$h"; done
  while IFS= read -r -d '' h; do sign "$h"; done < <(find "$APP/Contents/Resources/components-arm64" -name '*.so' -print0)
  scripts/stage-components.sh --after-signing "$APP/Contents/Resources/components-arm64"
  fw="$APP/$FW_REL"
  sign "$fw/Versions/B/Autoupdate"
  sign "$fw/Versions/B/Updater.app"
  sign "$fw"
  sign --entitlements "$ENT/app.plist" "$APP"
  codesign --verify --strict --deep "$APP"
  echo "[release] signature verified: $(codesign -dvv "$APP" 2>&1 | grep -E '^Authority=Developer ID Application' | cut -d= -f2)"
  [ "$MODE" = --sign-only ] && exit 0

  echo "[release] building the disk image"
  stage="$OUT/dmg"
  mkdir -p "$stage"
  ditto "$APP" "$stage/SWTOR on Mac.app"
  ln -s /Applications "$stage/Applications"
  hdiutil create -quiet -volname "SWTOR on Mac $VERSION" -srcfolder "$stage" -fs HFS+ -format ULMO "$DMG"
  rm -rf "$stage"
  codesign --force --timestamp --sign "$IDENTITY" "$DMG"
  if [ "$MODE" = --no-notarize ]; then
    echo "[release] not notarized (--no-notarize)"
  else
    echo "[release] notarizing the disk image"
    notarize "$DMG"
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
    spctl --assess --type execute --verbose=2 "$APP"
  fi
}

# Rebuilding here would discard both the tested DMG and its gate results.
if [ -z "$MODE" ]; then
  head=$(git rev-parse HEAD)
  scripts/release-receipt.sh verify "$OUT" --commit "$head" --notes "$NOTES" \
    --require-gate launcher-renders --require-gate d9mt-hash-debug --require-gate migration \
    --require-gate rollback --require-gate game-identity
  grep -Fxq "version $VERSION" "$OUT/RECEIPT"
  swift scripts/check-appcast.swift "$OUT/appcast.xml" "$OUT" \
    "$(plutil -extract SUPublicEDKey raw src/Info.plist)" --allow-remote-legacy "$VERSION"
  git branch -r --contains "$head" | grep -q . || { echo "Push $head first" >&2; exit 1; }
  assets=()
  while read -r _ _ file; do assets+=("$OUT/$file"); done < <(grep '^file ' "$OUT/RECEIPT")
  gh release create "v$VERSION" --repo "$REPO" --draft --target "$head" --title "SWTOR on Mac $VERSION" \
    --notes-file "$NOTES" "${assets[@]}"
  exit 0
fi

package

case "$MODE" in
  --dev)
    scripts/release-receipt.sh write "$OUT" "$NOTES"
    if [ -n "$DEV_NO_RELEASE" ]; then
      echo "[release] $DMG ($(du -h "$DMG" | cut -f1)); no GitHub pre-release (--no-release)"
      exit 0
    fi
    # A pre-release never becomes releases/latest.
    echo "[release] creating the GitHub pre-release v$VERSION (DMG only, no feed)"
    # the tag goes on the commit this was built from (the dev branch), which must be pushed
    head=$(git rev-parse HEAD)
    git branch -r --contains "$head" | grep -q . || { echo "Push $head first" >&2; exit 1; }
    scripts/release-receipt.sh verify "$OUT" --commit "$head" --notes "$NOTES"
    gh release create "v$VERSION" --repo "$REPO" --prerelease --target "$head" \
      --title "SWTOR on Mac $VERSION ($label)" --notes-file "$NOTES" "$DMG"
    echo "[release] $DMG ($(du -h "$DMG" | cut -f1)); pre-release v$VERSION"
    exit 0 ;;
esac

# The update feed. release/updates keeps the DMGs of this and the 5 previous versions, the
# bases of the delta updates. generate_appcast runs on a copy of them, so the feed starts
# afresh every time and holds only this version (it would rewrite older entries' URLs to
# this release's).
echo "[release] building the update feed"
mkdir -p "$UPDATES"
rm -f "$UPDATES/${DMG##*/}"
cp -c "$DMG" "$UPDATES/"
kept=()
while IFS= read -r v; do kept+=("$v"); done < <(ls "$UPDATES" | sed -n 's/^SWTOR-on-Mac-\(.*\)\.dmg$/\1/p' | LC_ALL=C sort -V)
for ((i = 0; i < ${#kept[@]} - 6; i++)); do rm -f "$UPDATES/SWTOR-on-Mac-${kept[i]}.dmg"; done
feed="$OUT/feed"
rm -rf "$feed"
mkdir -p "$feed"
cp -c "$UPDATES"/SWTOR-on-Mac-*.dmg "$feed/"
[ -f "$NOTES" ] && cp "$NOTES" "$feed/SWTOR-on-Mac-$VERSION.md"
"$SPARKLE_BIN/generate_appcast" ${ED_KEY_FILE:+--ed-key-file "$ED_KEY_FILE"} \
  --maximum-versions 1 --maximum-deltas 5 --embed-release-notes \
  --download-url-prefix "$URL_PREFIX" "$feed"
# Deltas are named "SWTOR on Mac<new>-<old>.delta"; GitHub replaces spaces in asset names, so
# rename them and their URLs. (The appcast itself is not signed, so it may be edited.)
awk -f scripts/insert-legacy-item.awk release-notes/appcast-legacy-0.1.xml "$feed/appcast.xml" >"$OUT/appcast.xml"
deltas=()
for d in "$feed"/*.delta; do
  [ -e "$d" ] || continue
  pair="${d##*/SWTOR on Mac}"; pair="${pair%.delta}"   # <new>-<old>
  new="${pair%%-*}"; old="${pair#*-}"
  name="SWTOR-on-Mac-$new-from-$old.delta"
  mv "$d" "$OUT/$name"
  sed -i '' "s|SWTOR%20on%20Mac$new-$old\.delta\"|$name\"|" "$OUT/appcast.xml"
  deltas+=("$OUT/$name")
done
rm -rf "$feed"
xmllint --noout "$OUT/appcast.xml"
! grep -q 'SWTOR%20on%20Mac' "$OUT/appcast.xml" || { echo "appcast.xml still names unrenamed deltas" >&2; exit 1; }
echo "  $OUT/appcast.xml, ${#deltas[@]} delta(s)"

# Check the feed as Sparkle will: lengths and EdDSA signatures against the app's public key.
echo "[release] checking the update feed"
swift scripts/check-appcast.swift "$OUT/appcast.xml" "$OUT" \
  "$(plutil -extract SUPublicEDKey raw "$APP/Contents/Info.plist")" --allow-remote-legacy "$VERSION"
# Apply every delta to the app of its old version, which must give this version's app with
# a valid signature (BinaryDelta checks the result against the hash in the delta).
for d in ${deltas[@]+"${deltas[@]}"}; do
  old="${d##*-from-}"; old="${old%.delta}"
  mnt="$(mktemp -d)"; tmp="$(mktemp -d "$OUT/delta-check.XXXXXX")"
  attach "$UPDATES/SWTOR-on-Mac-$old.dmg" "$mnt"
  ok=1
  "$SPARKLE_BIN/BinaryDelta" apply "$mnt/SWTOR on Mac.app" "$tmp/SWTOR on Mac.app" "$d" >/dev/null &&
    codesign --verify --strict --deep "$tmp/SWTOR on Mac.app" &&
    [ "$(plutil -extract CFBundleShortVersionString raw "$tmp/SWTOR on Mac.app/Contents/Info.plist")" = "$VERSION" ] || ok=0
  detach "$mnt"
  rm -rf "$tmp" "$mnt"
  [ "$ok" = 1 ] || { echo "Delta ${d##*/} does not apply to $old" >&2; exit 1; }
  echo "  ${d##*/}: applies to $old, signature valid"
done

# The receipt of a release build: its source tree and the files' hashes (scripts/release-receipt.sh)
if [ "$MODE" = --no-release ]; then scripts/release-receipt.sh write "$OUT" "$NOTES"; fi
echo "[release] $DMG ($(du -h "$DMG" | cut -f1)); no GitHub release ($MODE)"
