# shellcheck shell=bash
# Shared host cache, atomic locking, verified downloads, content-stamped deps, and ccache wiring
# for SWTOR on Mac build and test scripts. Sourced, never executed directly.
# Strictly macOS /bin/bash 3.2 compatible.

SWTOR_ON_MAC_CACHE_DIR="${SWTOR_ON_MAC_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/swtor-on-mac}"
export SWTOR_ON_MAC_CACHE_DIR

som_sha256_file() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | cut -d' ' -f1
  else
    sha256sum "$1" | cut -d' ' -f1
  fi
}

som_sha256_stdin() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 | cut -d' ' -f1
  else
    sha256sum | cut -d' ' -f1
  fi
}

som_copy_file() {
  local src=$1 dst=$2
  if cp -c "$src" "$dst" 2>/dev/null; then
    return 0
  fi
  cp "$src" "$dst"
}

som_copy_tree() {
  local src=$1 dst=$2
  if cp -c -R "$src" "$dst" 2>/dev/null; then
    return 0
  fi
  cp -R "$src" "$dst"
}

som_cache_lock() {
  local name=$1 timeout=${2:-${SWTOR_ON_MAC_LOCK_TIMEOUT:-1800}}
  local safe locks_dir lockdir reapdir deadline pid missing_ticks=0 reap_ticks=0
  safe=$(printf '%s' "$name" | tr -c 'A-Za-z0-9._-' '_')
  locks_dir="$SWTOR_ON_MAC_CACHE_DIR/locks"
  lockdir="$locks_dir/$safe.lock"
  reapdir="$locks_dir/$safe.reap"
  mkdir -p "$locks_dir" || return 1
  deadline=$((SECONDS + timeout))
  while ! mkdir "$lockdir" 2>/dev/null; do
    pid=""
    if [ -d "$reapdir" ]; then
      reap_ticks=$((reap_ticks + 1))
      if [ "$reap_ticks" -ge 25 ]; then
        rmdir "$reapdir" 2>/dev/null || rm -rf "$reapdir" 2>/dev/null || true
        reap_ticks=0
      fi
    else
      reap_ticks=0
    fi
    if [ -f "$lockdir/pid" ]; then
      missing_ticks=0
      pid=$(cat "$lockdir/pid" 2>/dev/null || true)
      case "$pid" in
        ''|*[!0-9]*)
          if mkdir "$reapdir" 2>/dev/null; then
            if [ -f "$lockdir/pid" ]; then
              pid=$(cat "$lockdir/pid" 2>/dev/null || true)
              case "$pid" in
                *[!0-9]*) rm -rf "$lockdir" 2>/dev/null || true ;;
              esac
            fi
            rmdir "$reapdir" 2>/dev/null || true
            continue
          fi ;;
        *)
          if ! ps -p "$pid" >/dev/null 2>&1; then
            if mkdir "$reapdir" 2>/dev/null; then
              pid=$(cat "$lockdir/pid" 2>/dev/null || true)
              if [ -n "$pid" ] && ! ps -p "$pid" >/dev/null 2>&1; then
                rm -rf "$lockdir" 2>/dev/null || true
              fi
              rmdir "$reapdir" 2>/dev/null || true
              continue
            fi
          fi ;;
      esac
    else
      missing_ticks=$((missing_ticks + 1))
      if [ "$missing_ticks" -ge 25 ]; then
        if mkdir "$reapdir" 2>/dev/null; then
          if [ -d "$lockdir" ] && [ ! -f "$lockdir/pid" ]; then
            rm -rf "$lockdir" 2>/dev/null || true
          fi
          rmdir "$reapdir" 2>/dev/null || true
          missing_ticks=0
          continue
        fi
      fi
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "Timed out after ${timeout}s waiting for cache lock $name (held by PID ${pid:-unknown})" >&2
      return 1
    fi
    sleep 0.2
  done
  printf '%s\n' "$$" >"$lockdir/pid.$$" && mv -f "$lockdir/pid.$$" "$lockdir/pid"
}

som_cache_unlock() {
  local name=$1 safe lockdir owner
  safe=$(printf '%s' "$name" | tr -c 'A-Za-z0-9._-' '_')
  lockdir="$SWTOR_ON_MAC_CACHE_DIR/locks/$safe.lock"
  if [ -d "$lockdir" ]; then
    owner=$(cat "$lockdir/pid" 2>/dev/null || true)
    if [ "$owner" = "$$" ] || [ -z "$owner" ]; then
      rm -rf "$lockdir" 2>/dev/null || true
    fi
  fi
}

som_fetch_verified() {
  local url=$1 sha=$2 local_copy=${3:-} legacy_root=${4:-${ROOT:-}}
  local base dir file legacy got part
  base=$(basename "$url")
  dir=${5:-$SWTOR_ON_MAC_CACHE_DIR/downloads/$sha}
  file="$dir/$base"
  if [ -f "$file" ]; then
    got=$(som_sha256_file "$file") || return 1
    [ "$got" = "$sha" ] || { echo "SHA-256 mismatch for $file (expected $sha, got ${got:-none})" >&2; return 1; }
    printf '%s\n' "$file"
    return 0
  fi

  som_cache_lock "dl-$sha" || return 1
  if [ -f "$file" ]; then
    got=$(som_sha256_file "$file") || { som_cache_unlock "dl-$sha"; return 1; }
    if [ "$got" != "$sha" ]; then
      echo "SHA-256 mismatch for $file (expected $sha, got ${got:-none})" >&2
      som_cache_unlock "dl-$sha"
      return 1
    fi
    som_cache_unlock "dl-$sha"
    printf '%s\n' "$file"
    return 0
  fi

  mkdir -p "$dir" || { som_cache_unlock "dl-$sha"; return 1; }
  part="$file.part.$$"
  legacy=""
  if [ -n "$legacy_root" ] && [ -f "$legacy_root/.cache/$sha/$base" ]; then
    legacy="$legacy_root/.cache/$sha/$base"
  fi

  if [ -n "$legacy" ] && [ "$(som_sha256_file "$legacy" 2>/dev/null || true)" = "$sha" ]; then
    som_copy_file "$legacy" "$part" || { rm -f "$part"; som_cache_unlock "dl-$sha"; return 1; }
  elif [ -n "$local_copy" ] && [ -f "$local_copy" ] && [ "$(som_sha256_file "$local_copy" 2>/dev/null || true)" = "$sha" ]; then
    echo "Using $local_copy" >&2
    som_copy_file "$local_copy" "$part" || { rm -f "$part"; som_cache_unlock "dl-$sha"; return 1; }
  else
    echo "Downloading $url" >&2
    curl -fL --progress-bar -o "$part" "$url" || { rm -f "$part"; som_cache_unlock "dl-$sha"; return 1; }
  fi

  got=$(som_sha256_file "$part") || { rm -f "$part"; som_cache_unlock "dl-$sha"; return 1; }
  if [ "$got" != "$sha" ]; then
    echo "SHA-256 mismatch for $url (expected $sha, got ${got:-none})" >&2
    rm -f "$part"
    som_cache_unlock "dl-$sha"
    return 1
  fi
  mv "$part" "$file" || { rm -f "$part"; som_cache_unlock "dl-$sha"; return 1; }
  som_cache_unlock "dl-$sha"
  printf '%s\n' "$file"
}

som_verify_kit() (
  local dir=$1 file
  for file in standalone-base-sources.list launcher-sources.list LICENSE Resources/Fonts/BarlowCondensed-Bold.ttf; do
    [ -f "$dir/$file" ] || { echo "Missing $dir/$file" >&2; exit 1; }
  done
  if [ -n "${2:-}" ]; then
    # A cached tree cannot vouch for itself. Compare its manifest with the pinned archive.
    tar -xJOf "$2" "${dir##*/}/MANIFEST.sha256" | cmp -s - "$dir/MANIFEST.sha256" ||
      { echo "Missing or changed MANIFEST.sha256 in $dir" >&2; exit 1; }
  elif [ ! -e "$dir/MANIFEST.sha256" ]; then
    exit 0
  fi
  cd "$dir" || exit 1
  if [ "$(uname -s)" = Darwin ]; then
    shasum -a 256 -c MANIFEST.sha256 >/dev/null
  else
    sha256sum -c MANIFEST.sha256 >/dev/null
  fi
)

som_ensure_kit() (
  local dir name archive part=""
  if [ -n "${SWTOR_ON_MAC_KIT_DIR:-}" ]; then
    som_verify_kit "$SWTOR_ON_MAC_KIT_DIR" || exit 1
    cd "$SWTOR_ON_MAC_KIT_DIR" && pwd -P
    exit $?
  fi

  # shellcheck source=kit.lock
  . "$(dirname "${BASH_SOURCE[0]}")/../kit.lock" || exit 1
  name="onmac-kit-$KIT_VERSION"
  dir="$SWTOR_ON_MAC_CACHE_DIR/kit/$name"
  archive=$(som_fetch_verified "$KIT_URL" "$KIT_SHA256" "" "" "$SWTOR_ON_MAC_CACHE_DIR/downloads") || exit 1
  som_cache_lock "$name" || exit 1
  trap '[ -z "$part" ] || rm -rf "$part"; som_cache_unlock "$name"' EXIT
  if [ -d "$dir" ]; then
    som_verify_kit "$dir" "$archive" || exit 1
  else
    mkdir -p "$SWTOR_ON_MAC_CACHE_DIR/kit" || exit 1
    part=$(mktemp -d "$dir.part.XXXXXX") || exit 1
    tar -xJf "$archive" -C "$part" || exit 1
    som_verify_kit "$part/$name" "$archive" || exit 1
    mv "$part/$name" "$dir" || exit 1
  fi
  printf '%s\n' "$dir"
)

som_sparkle_dir() {
  local ver=$1 sha=$2
  printf '%s/deps/sparkle-%s-%s\n' "$SWTOR_ON_MAC_CACHE_DIR" "$ver" "${sha:0:12}"
}

som_ensure_sparkle() {
  local ver=$1 url=$2 sha=$3 legacy_root=${4:-${ROOT:-}}
  local dir txz part
  dir=$(som_sparkle_dir "$ver" "$sha")
  if [ -d "$dir/Sparkle.framework" ] && [ -x "$dir/bin/generate_appcast" ]; then
    printf '%s\n' "$dir"
    return 0
  fi
  som_cache_lock "dep-sparkle-$ver-${sha:0:12}" || return 1
  if [ -d "$dir/Sparkle.framework" ] && [ -x "$dir/bin/generate_appcast" ]; then
    som_cache_unlock "dep-sparkle-$ver-${sha:0:12}"
    printf '%s\n' "$dir"
    return 0
  fi
  txz=$(som_fetch_verified "$url" "$sha" "" "$legacy_root") || { som_cache_unlock "dep-sparkle-$ver-${sha:0:12}"; return 1; }
  part="$dir.part.$$"
  rm -rf "$part" && mkdir -p "$part" || { som_cache_unlock "dep-sparkle-$ver-${sha:0:12}"; return 1; }
  tar -xJf "$txz" -C "$part" || { rm -rf "$part"; som_cache_unlock "dep-sparkle-$ver-${sha:0:12}"; return 1; }
  rm -rf "$dir" && mv "$part" "$dir" || { rm -rf "$part"; som_cache_unlock "dep-sparkle-$ver-${sha:0:12}"; return 1; }
  som_cache_unlock "dep-sparkle-$ver-${sha:0:12}"
  printf '%s\n' "$dir"
}

som_ensure_mullion() {
  local commit=$1 url=$2 sha=$3 legacy_root=${4:-${ROOT:-}}
  local dir txz part
  dir="$SWTOR_ON_MAC_CACHE_DIR/deps/mullion-$commit-${sha:0:12}"
  if [ -f "$dir/.ready" ] && [ -f "$dir/VERSION" ]; then
    printf '%s\n' "$dir"
    return 0
  fi
  som_cache_lock "dep-mullion-$commit-${sha:0:12}" || return 1
  if [ -f "$dir/.ready" ] && [ -f "$dir/VERSION" ]; then
    som_cache_unlock "dep-mullion-$commit-${sha:0:12}"
    printf '%s\n' "$dir"
    return 0
  fi
  txz=$(som_fetch_verified "$url" "$sha" "" "$legacy_root") || { som_cache_unlock "dep-mullion-$commit-${sha:0:12}"; return 1; }
  part="$dir.part.$$"
  rm -rf "$part" && mkdir -p "$part" || { som_cache_unlock "dep-mullion-$commit-${sha:0:12}"; return 1; }
  tar -xJf "$txz" -C "$part" || { rm -rf "$part"; som_cache_unlock "dep-mullion-$commit-${sha:0:12}"; return 1; }
  : >"$part/.ready"
  rm -rf "$dir" && mv "$part" "$dir" || { rm -rf "$part"; som_cache_unlock "dep-mullion-$commit-${sha:0:12}"; return 1; }
  som_cache_unlock "dep-mullion-$commit-${sha:0:12}"
  printf '%s\n' "$dir"
}

som_hash_tree() {
  local base=$1 f
  ( cd "$base" && LC_ALL=C find . -type f | LC_ALL=C sort | while IFS= read -r f; do
      printf '%s %s\n' "$f" "$(som_sha256_file "$f")"
    done )
}

som_ensure_appicon() {
  local icon_src=$1 min_ver=$2 sdk=$3
  local key dir part
  key=$({
    printf 'min=%s\nsdk=%s\n' "$min_ver" "$sdk"
    som_hash_tree "$icon_src"
  } | som_sha256_stdin | cut -c1-16)
  dir="$SWTOR_ON_MAC_CACHE_DIR/deps/appicon-$key"
  if [ -f "$dir/Assets.car" ] && [ -f "$dir/AppIcon.icns" ]; then
    printf '%s\n' "$dir"
    return 0
  fi
  som_cache_lock "dep-appicon-$key" || return 1
  if [ -f "$dir/Assets.car" ] && [ -f "$dir/AppIcon.icns" ]; then
    som_cache_unlock "dep-appicon-$key"
    printf '%s\n' "$dir"
    return 0
  fi
  part="$dir.part.$$"
  rm -rf "$part" && mkdir -p "$part" || { som_cache_unlock "dep-appicon-$key"; return 1; }
  if ! xcrun actool "$icon_src" --compile "$part" --platform macosx \
      --minimum-deployment-target "$min_ver" \
      --app-icon AppIcon --output-partial-info-plist "$part/partial.plist" >"$part/actool.txt" 2>&1; then
    cat "$part/actool.txt" >&2
    rm -rf "$part"
    som_cache_unlock "dep-appicon-$key"
    return 1
  fi
  if [ ! -f "$part/Assets.car" ] || [ ! -f "$part/AppIcon.icns" ]; then
    cat "$part/actool.txt" >&2
    rm -rf "$part"
    som_cache_unlock "dep-appicon-$key"
    return 1
  fi
  rm -rf "$dir" && mv "$part" "$dir" || { rm -rf "$part"; som_cache_unlock "dep-appicon-$key"; return 1; }
  som_cache_unlock "dep-appicon-$key"
  printf '%s\n' "$dir"
}

som_ensure_helpers() {
  local hold_src=$1 setsid_src=$2 macos_min=$3 sdk=$4
  local clang_ver key dir part
  clang_ver=$(clang --version 2>/dev/null | head -n 2)
  key=$({
    printf 'min=%s\nsdk=%s\nclang=%s\n' "$macos_min" "$sdk" "$clang_ver"
    printf 'hold=%s\n' "$(som_sha256_file "$hold_src")"
    printf 'setsid=%s\n' "$(som_sha256_file "$setsid_src")"
  } | som_sha256_stdin | cut -c1-16)
  dir="$SWTOR_ON_MAC_CACHE_DIR/deps/helpers-$key"
  if [ -x "$dir/hold-launcher" ] && [ -x "$dir/setsid-exec" ]; then
    printf '%s\n' "$dir"
    return 0
  fi
  som_cache_lock "dep-helpers-$key" || return 1
  if [ -x "$dir/hold-launcher" ] && [ -x "$dir/setsid-exec" ]; then
    som_cache_unlock "dep-helpers-$key"
    printf '%s\n' "$dir"
    return 0
  fi
  part="$dir.part.$$"
  rm -rf "$part" && mkdir -p "$part" || { som_cache_unlock "dep-helpers-$key"; return 1; }
  if ! clang -O2 -arch x86_64 -arch arm64 -mmacosx-version-min="$macos_min" -o "$part/hold-launcher" "$hold_src" ||
     ! clang -O2 -arch x86_64 -arch arm64 -mmacosx-version-min="$macos_min" -o "$part/setsid-exec" "$setsid_src"; then
    rm -rf "$part"
    som_cache_unlock "dep-helpers-$key"
    return 1
  fi
  rm -rf "$dir" && mv "$part" "$dir" || { rm -rf "$part"; som_cache_unlock "dep-helpers-$key"; return 1; }
  som_cache_unlock "dep-helpers-$key"
  printf '%s\n' "$dir"
}

som_ensure_swift_binary() {
  local native_dir=$1 sparkle_ver=$2 sparkle_sha=$3 sdk=$4
  shift 4
  local swift_ver key dir part
  swift_ver=$(swiftc --version 2>/dev/null | head -n 2)
  key=$({
    printf 'sparkle=%s:%s\nsdk=%s\nswift=%s\n' "$sparkle_ver" "$sparkle_sha" "$sdk" "$swift_ver"
    printf 'flag=%s\n' "$@"
    som_hash_tree "$native_dir"
    som_hash_tree "$KIT"
  } | som_sha256_stdin | cut -c1-16)
  dir="$SWTOR_ON_MAC_CACHE_DIR/deps/swift-$key"
  if [ -x "$dir/SWTORonMac" ]; then
    printf '%s\n' "$dir/SWTORonMac"
    return 0
  fi
  som_cache_lock "dep-swift-$key" || return 1
  if [ -x "$dir/SWTORonMac" ]; then
    som_cache_unlock "dep-swift-$key"
    printf '%s\n' "$dir/SWTORonMac"
    return 0
  fi
  part="$dir.part.$$"
  rm -rf "$part" && mkdir -p "$part" || { som_cache_unlock "dep-swift-$key"; return 1; }
  if ! swiftc -O "$@" -o "$part/SWTORonMac" "$native_dir"/*.swift; then
    rm -rf "$part"
    som_cache_unlock "dep-swift-$key"
    return 1
  fi
  rm -rf "$dir" && mv "$part" "$dir" || { rm -rf "$part"; som_cache_unlock "dep-swift-$key"; return 1; }
  som_cache_unlock "dep-swift-$key"
  printf '%s\n' "$dir/SWTORonMac"
}

som_ensure_wine_src() {
  local commit=$1 url=$2 sha=$3 local_copy=${4:-} legacy_root=${5:-${ROOT:-}}
  local dir tgz part
  dir="$SWTOR_ON_MAC_CACHE_DIR/deps/wine-src-$commit"
  if grep -qx "Wine version 11.0" "$dir/VERSION" 2>/dev/null; then
    printf '%s\n' "$dir"
    return 0
  fi
  som_cache_lock "dep-wine-src-$commit" || return 1
  if grep -qx "Wine version 11.0" "$dir/VERSION" 2>/dev/null; then
    som_cache_unlock "dep-wine-src-$commit"
    printf '%s\n' "$dir"
    return 0
  fi
  tgz=$(som_fetch_verified "$url" "$sha" "$local_copy" "$legacy_root") || { som_cache_unlock "dep-wine-src-$commit"; return 1; }
  part="$dir.part.$$"
  rm -rf "$part" && mkdir -p "$part" || { som_cache_unlock "dep-wine-src-$commit"; return 1; }
  echo "[cache] unpacking Wine sources ($commit)" >&2
  tar -xzf "$tgz" -C "$part" || { rm -rf "$part"; som_cache_unlock "dep-wine-src-$commit"; return 1; }
  rm -rf "$dir" && mv "$part/wine-$commit" "$dir" && rm -rf "$part" || { rm -rf "$part"; som_cache_unlock "dep-wine-src-$commit"; return 1; }
  grep -qx "Wine version 11.0" "$dir/VERSION" || { rm -rf "$dir"; som_cache_unlock "dep-wine-src-$commit"; return 1; }
  som_cache_unlock "dep-wine-src-$commit"
  printf '%s\n' "$dir"
}

som_ensure_llvm_mingw() {
  local os_tag=$1 url=$2 sha=$3 legacy_root=${4:-${ROOT:-}}
  local dir txz part
  dir="$SWTOR_ON_MAC_CACHE_DIR/deps/llvm-mingw-$os_tag-${sha:0:12}"
  if [ -x "$dir/bin/x86_64-w64-mingw32-clang" ]; then
    printf '%s\n' "$dir"
    return 0
  fi
  som_cache_lock "dep-llvm-mingw-$os_tag-${sha:0:12}" || return 1
  if [ -x "$dir/bin/x86_64-w64-mingw32-clang" ]; then
    som_cache_unlock "dep-llvm-mingw-$os_tag-${sha:0:12}"
    printf '%s\n' "$dir"
    return 0
  fi
  txz=$(som_fetch_verified "$url" "$sha" "" "$legacy_root") || { som_cache_unlock "dep-llvm-mingw-$os_tag-${sha:0:12}"; return 1; }
  part="$dir.part.$$"
  rm -rf "$part" && mkdir -p "$part" || { som_cache_unlock "dep-llvm-mingw-$os_tag-${sha:0:12}"; return 1; }
  echo "[cache] unpacking llvm-mingw ($os_tag)" >&2
  tar -xJf "$txz" -C "$part" --strip-components 1 || { rm -rf "$part"; som_cache_unlock "dep-llvm-mingw-$os_tag-${sha:0:12}"; return 1; }
  rm -rf "$dir" && mv "$part" "$dir" || { rm -rf "$part"; som_cache_unlock "dep-llvm-mingw-$os_tag-${sha:0:12}"; return 1; }
  som_cache_unlock "dep-llvm-mingw-$os_tag-${sha:0:12}"
  printf '%s\n' "$dir"
}

som_ensure_engine_extract() {
  local url=$1 sha=$2 local_copy=$3 legacy_root=$4
  shift 4
  local dir member rel missing=() txz part
  dir="$SWTOR_ON_MAC_CACHE_DIR/deps/engine-extract-${sha:0:12}"
  for member in "$@"; do
    rel="${member#wine/}"
    [ -f "$dir/$rel" ] || missing+=("$member")
  done
  if [ "${#missing[@]}" -eq 0 ]; then
    printf '%s\n' "$dir"
    return 0
  fi
  som_cache_lock "dep-engine-extract-${sha:0:12}" || return 1
  missing=()
  for member in "$@"; do
    rel="${member#wine/}"
    [ -f "$dir/$rel" ] || missing+=("$member")
  done
  if [ "${#missing[@]}" -eq 0 ]; then
    som_cache_unlock "dep-engine-extract-${sha:0:12}"
    printf '%s\n' "$dir"
    return 0
  fi
  txz=$(som_fetch_verified "$url" "$sha" "$local_copy" "$legacy_root") || { som_cache_unlock "dep-engine-extract-${sha:0:12}"; return 1; }
  part="$dir.part.$$"
  rm -rf "$part" && mkdir -p "$part" "$dir" || { som_cache_unlock "dep-engine-extract-${sha:0:12}"; return 1; }
  echo "[cache] unpacking engine members (${sha:0:12})" >&2
  tar -xJf "$txz" -C "$part" --strip-components 1 "${missing[@]}" || { rm -rf "$part"; som_cache_unlock "dep-engine-extract-${sha:0:12}"; return 1; }
  for member in "${missing[@]}"; do
    rel="${member#wine/}"
    mkdir -p "$dir/$(dirname "$rel")"
    mv -f "$part/$rel" "$dir/$rel" || { rm -rf "$part"; som_cache_unlock "dep-engine-extract-${sha:0:12}"; return 1; }
  done
  rm -rf "$part"
  som_cache_unlock "dep-engine-extract-${sha:0:12}"
  printf '%s\n' "$dir"
}

som_sync_patched_tree() {
  local pristine=$1 patched=$2 stamp_id=$3
  shift 3
  local p tmp touched all_files rel
  touched=$(
    for p in "$@"; do
      awk '/^(---|\+\+\+) [ab]\// { s = substr($0, 7); sub(/\t.*/, "", s); print s }' "$p"
    done | LC_ALL=C sort -u
  )
  if [ ! -d "$patched" ] || [ "$(cat "$patched/.som-pristine-id" 2>/dev/null || true)" != "$stamp_id" ]; then
    rm -rf "$patched"
    som_copy_tree "$pristine" "$patched"
    for p in "$@"; do
      patch -d "$patched" -p1 --quiet --posix <"$p"
    done
    printf '%s\n' "$stamp_id" >"$patched/.som-pristine-id"
    printf '%s\n' "$touched" >"$patched/.som-patched-files"
    return 0
  fi

  all_files=$({
    [ ! -f "$patched/.som-patched-files" ] || cat "$patched/.som-patched-files"
    printf '%s\n' "$touched"
  } | LC_ALL=C sort -u)

  tmp=$(mktemp -d "${TMPDIR:-/tmp}/som-patch.XXXXXX")
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    if [ -f "$pristine/$rel" ]; then
      mkdir -p "$tmp/$(dirname "$rel")"
      cp "$pristine/$rel" "$tmp/$rel"
    fi
  done <<<"$all_files"

  for p in "$@"; do
    if ! patch -d "$tmp" -p1 --quiet --posix <"$p"; then
      rm -rf "$tmp"
      return 1
    fi
  done

  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    if [ -f "$tmp/$rel" ]; then
      mkdir -p "$patched/$(dirname "$rel")"
      if [ ! -f "$patched/$rel" ] || ! cmp -s "$tmp/$rel" "$patched/$rel"; then
        cp "$tmp/$rel" "$patched/$rel"
      fi
    elif [ -e "$patched/$rel" ]; then
      rm -f "$patched/$rel"
    fi
  done <<<"$all_files"

  rm -rf "$tmp"
  printf '%s\n' "$touched" >"$patched/.som-patched-files"
}

som_setup_ccache() {
  local basedir=${1:-}
  SOM_CCACHE=""
  if [ -z "${CCACHE_DISABLE+x}" ] && [ "${SWTOR_ON_MAC_NO_CCACHE:-0}" != 1 ] && command -v ccache >/dev/null 2>&1; then
    export CCACHE_DIR="$SWTOR_ON_MAC_CACHE_DIR/ccache"
    export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-10G}"
    if [ -n "$basedir" ]; then
      export CCACHE_BASEDIR="$basedir"
    else
      unset CCACHE_BASEDIR
    fi
    export CCACHE_NOHASHDIR=true
    export CCACHE_SLOPPINESS=time_macros
    mkdir -p "$CCACHE_DIR"
    SOM_CCACHE=ccache
  fi
  export SOM_CCACHE
}

som_ensure_git_mirror() {
  local name=$1 remote=$2 commit=$3
  local mirror="$SWTOR_ON_MAC_CACHE_DIR/mirrors/$name.git" part
  if [ -d "$mirror" ] && git -C "$mirror" cat-file -e "$commit^{commit}" 2>/dev/null; then
    printf '%s\n' "$mirror"
    return 0
  fi
  som_cache_lock "mirror-$name" || return 1
  mkdir -p "$SWTOR_ON_MAC_CACHE_DIR/mirrors" || { som_cache_unlock "mirror-$name"; return 1; }
  if [ ! -d "$mirror" ]; then
    part="$mirror.part.$$"
    rm -rf "$part"
    if git clone --bare -q "$remote" "$part" 2>/dev/null; then
      mv "$part" "$mirror"
    else
      rm -rf "$part"
      som_cache_unlock "mirror-$name"
      return 1
    fi
  fi
  if ! git -C "$mirror" cat-file -e "$commit^{commit}" 2>/dev/null; then
    git -C "$mirror" fetch -q "$remote" '+refs/heads/*:refs/heads/*' '+refs/tags/*:refs/tags/*' 2>/dev/null ||
      git -C "$mirror" fetch -q "$remote" "$commit" 2>/dev/null || true
  fi
  som_cache_unlock "mirror-$name"
  printf '%s\n' "$mirror"
}
