# shellcheck shell=bash

fx_kit_lock() {
  local d=$1 name src archive dir out rc
  local KIT_TAG KIT_VERSION KIT_URL KIT_SHA256
  KIT_TAG=$(sed -n "s/^KIT_TAG=//p" kit.lock)
  KIT_VERSION=$(sed -n "s/^KIT_VERSION=//p" kit.lock)
  KIT_URL=$(sed -n "s/^KIT_URL=//p" kit.lock)
  KIT_SHA256=$(sed -n "s/^KIT_SHA256=//p" kit.lock)
  check "kit-lock: tag and version" eval '[ "$KIT_TAG" = kit-v1.0.0 ] && [ "$KIT_VERSION" = 1.0.0 ]'
  check "kit-lock: SHA-256" grep -Eq '^[0-9a-f]{64}$' <<<"$KIT_SHA256"
  name="onmac-kit-$KIT_VERSION"
  check "kit-lock: release asset" test "$KIT_URL" = "https://github.com/jdrly/onmac-io/releases/download/$KIT_TAG/$name.tar.xz"

  src="$d/$name"
  archive="$d/cache/downloads/$name.tar.xz"
  dir="$d/cache/kit/$name"
  mkdir -p "$src/Resources/Fonts" "$src/Sources" "$d/scripts" "$d/cache/downloads"
  cp scripts/cache-env.sh scripts/release.sh "$d/scripts/"
  echo Base.swift >"$src/standalone-base-sources.list"
  echo Shell.swift >"$src/launcher-sources.list"
  echo MIT >"$src/LICENSE"
  echo font >"$src/Resources/Fonts/BarlowCondensed-Bold.ttf"
  echo base >"$src/Sources/Base.swift"
  echo shell >"$src/Sources/Shell.swift"
  (cd "$src" && shasum -a 256 LICENSE ./*.list Resources/Fonts/* Sources/* >MANIFEST.sha256)
  tar -cJf "$archive" -C "$d" "$name"
  sed "s/^KIT_SHA256=.*/KIT_SHA256=$(som_sha256_file "$archive")/" kit.lock >"$d/kit.lock"

  fx_kit_resolve() {
    rc=0
    out=$(SWTOR_ON_MAC_CACHE_DIR="$d/cache" SWTOR_ON_MAC_KIT_DIR="${1:-}" SWTOR_ON_MAC_LOCK_TIMEOUT=2 \
      /bin/bash -euc '. "$1/scripts/cache-env.sh"; som_ensure_kit' bash "$d" 2>"$d/errors") || rc=$?
  }

  fx_kit_resolve
  check "kit-lock: extract and verify the cached archive" eval '[ "$rc" = 0 ] && [ "$out" = "$dir" ] && cmp "$src/Sources/Shell.swift" "$dir/Sources/Shell.swift"'
  fx_kit_resolve
  check "kit-lock: verified cache hit" test "$out" = "$dir"
  echo changed >>"$dir/Sources/Shell.swift"
  fx_kit_resolve
  check "kit-lock: reject a changed source" test "$rc" != 0
  (cd "$dir" && shasum -a 256 LICENSE >MANIFEST.sha256)
  fx_kit_resolve
  check "kit-lock: reject a replacement manifest" test "$rc" != 0
  echo changed >>"$archive"
  fx_kit_resolve
  check "kit-lock: reject a changed archive before extraction" eval '[ "$rc" != 0 ] && grep -q "SHA-256 mismatch" "$d/errors"'

  echo changed >>"$src/LICENSE"
  fx_kit_resolve "$src"
  check "kit-lock: check an override manifest when present" test "$rc" != 0
  rm "$src/MANIFEST.sha256"
  fx_kit_resolve "$src"
  check "kit-lock: accept a checkout without a manifest" test "$out" = "$src"
  rm "$src/LICENSE"
  fx_kit_resolve "$src"
  check "kit-lock: reject an incomplete checkout" test "$rc" != 0
  rc=0
  SWTOR_ON_MAC_KIT_DIR="$src" "$d/scripts/release.sh" --no-release >"$d/errors" 2>&1 || rc=$?
  check "kit-lock: refuse overrides for releases" eval '[ "$rc" != 0 ] && grep -q SWTOR_ON_MAC_KIT_DIR "$d/errors"'
}
