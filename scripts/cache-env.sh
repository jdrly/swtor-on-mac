# shellcheck shell=bash
# Shared host cache, atomic locking, verified downloads, content-stamped deps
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


som_cache_lock() {
  local name=$1 timeout=${2:-${SWTOR_ON_MAC_LOCK_TIMEOUT:-1800}}
  local safe locks_dir lockdir reapdir deadline pid missing_ticks=0 reap_ticks=0
  safe=$(printf '%s' "$name" | tr -c 'A-Za-z0-9._-' '_')
  locks_dir="$SWTOR_ON_MAC_CACHE_DIR/locks"
  lockdir="$locks_dir/$safe.lock"
  reapdir="$locks_dir/$safe.reap"
  mkdir -p "$locks_dir" || return 1
  deadline=$((SECONDS + timeout))
  # I use the child shell's parent PID because Bash 3.2 keeps $$ across subshells.
  som_holder=$(exec /bin/sh -c 'echo "$PPID"') || return 1
  while ! (trap '' INT TERM; exec mkdir "$lockdir") 2>/dev/null; do
    [ "${som_interrupted:-0}" = 0 ] || return 1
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
  if ! printf '%s\n' "$som_holder" >"$lockdir/pid.$som_holder" ||
     ! (trap '' INT TERM; exec mv -f "$lockdir/pid.$som_holder" "$lockdir/pid"); then
    rm -f "$lockdir/pid.$som_holder"
    rmdir "$lockdir" 2>/dev/null || true
    return 1
  fi
}

som_cache_unlock() {
  local name=$1 safe lockdir owner
  safe=$(printf '%s' "$name" | tr -c 'A-Za-z0-9._-' '_')
  lockdir="$SWTOR_ON_MAC_CACHE_DIR/locks/$safe.lock"
  if [ -f "$lockdir/pid" ] && IFS= read -r owner <"$lockdir/pid" &&
     [ -n "$owner" ] && [ "$owner" = "${som_holder:-}" ] &&
     [ "$owner" = "$(exec /bin/sh -c 'echo "$PPID"')" ]; then
    rm -rf "$lockdir" 2>/dev/null || true
  fi
}

# I call this in a script or a dedicated subshell. Bash 3.2 can unwind function
# locals before EXIT, so I keep the cleanup state in that shell.
som_begin_staging() {
  som_part="" som_lock_name="" som_interrupted=0
  trap 'trap "" INT TERM
        [ -z "$som_part" ] || rm -rf "$som_part" || true
        [ -z "$som_lock_name" ] || som_cache_unlock "$som_lock_name"' EXIT
  if [ -n "${1:-}" ]; then
    # I defer interruption until mkdir and PID publication agree on ownership.
    trap 'som_interrupted=130' INT
    trap 'som_interrupted=143' TERM
    if som_cache_lock "$1"; then som_lock_name=$1; fi
  fi
  trap 'exit 130' INT
  trap 'exit 143' TERM
  [ "$som_interrupted" = 0 ] || exit "$som_interrupted"
  [ -z "${1:-}" ] || [ -n "$som_lock_name" ]
}

som_mktemp() {
  # I let mktemp report the path even when Ctrl-C reaches the whole process group.
  som_part=$(trap '' INT TERM; exec mktemp "$@")
}

som_fetch_verified() (
  local url=$1 sha=$2 local_copy=${3:-} legacy_root=${4:-${ROOT:-}}
  local base dir file legacy got
  base=$(basename "$url")
  dir=${5:-$SWTOR_ON_MAC_CACHE_DIR/downloads/$sha}
  file="$dir/$base"
  if [ -f "$file" ]; then
    got=$(som_sha256_file "$file") || return 1
    [ "$got" = "$sha" ] || { echo "SHA-256 mismatch for $file (expected $sha, got ${got:-none})" >&2; return 1; }
    printf '%s\n' "$file"
    return 0
  fi

  som_begin_staging "dl-$sha" || return 1
  if [ -f "$file" ]; then
    got=$(som_sha256_file "$file") || return 1
    if [ "$got" != "$sha" ]; then
      echo "SHA-256 mismatch for $file (expected $sha, got ${got:-none})" >&2
      return 1
    fi
    printf '%s\n' "$file"
    return 0
  fi

  mkdir -p "$dir" || return 1
  som_part="$file.part.$som_holder"
  legacy=""
  if [ -n "$legacy_root" ] && [ -f "$legacy_root/.cache/$sha/$base" ]; then
    legacy="$legacy_root/.cache/$sha/$base"
  fi

  if [ -n "$legacy" ] && [ "$(som_sha256_file "$legacy" 2>/dev/null || true)" = "$sha" ]; then
    som_copy_file "$legacy" "$som_part" || return 1
  elif [ -n "$local_copy" ] && [ -f "$local_copy" ] && [ "$(som_sha256_file "$local_copy" 2>/dev/null || true)" = "$sha" ]; then
    echo "Using $local_copy" >&2
    som_copy_file "$local_copy" "$som_part" || return 1
  else
    echo "Downloading $url" >&2
    curl -fL --progress-bar -o "$som_part" "$url" || return 1
  fi

  got=$(som_sha256_file "$som_part") || return 1
  if [ "$got" != "$sha" ]; then
    echo "SHA-256 mismatch for $url (expected $sha, got ${got:-none})" >&2
    return 1
  fi
  mv "$som_part" "$file" || return 1
  som_part=""
  printf '%s\n' "$file"
)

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
  local dir name archive
  if [ -n "${SWTOR_ON_MAC_KIT_DIR:-}" ]; then
    som_verify_kit "$SWTOR_ON_MAC_KIT_DIR" || exit 1
    cd "$SWTOR_ON_MAC_KIT_DIR" && pwd -P
    exit $?
  fi

  local lock KIT_VERSION KIT_URL KIT_SHA256
  lock=$(dirname "${BASH_SOURCE[0]}")/../kit.lock
  KIT_VERSION=$(sed -n 's/^KIT_VERSION=//p' "$lock")
  KIT_URL=$(sed -n 's/^KIT_URL=//p' "$lock")
  KIT_SHA256=$(sed -n 's/^KIT_SHA256=//p' "$lock")
  [[ $KIT_VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $KIT_SHA256 =~ ^[0-9a-f]{64}$ ]] &&
    [ "$KIT_URL" = "https://github.com/jdrly/onmac-io/releases/download/kit-v$KIT_VERSION/onmac-kit-$KIT_VERSION.tar.xz" ] || exit 1
  name="onmac-kit-$KIT_VERSION"
  dir="$SWTOR_ON_MAC_CACHE_DIR/kit/$name"
  archive=$(som_fetch_verified "$KIT_URL" "$KIT_SHA256" "" "" "$SWTOR_ON_MAC_CACHE_DIR/downloads") || exit $?
  som_begin_staging "$name" || exit 1
  if [ -d "$dir" ]; then
    som_verify_kit "$dir" "$archive" || exit 1
  else
    mkdir -p "$SWTOR_ON_MAC_CACHE_DIR/kit" || exit 1
    som_mktemp -d "$dir.part.XXXXXX" || exit 1
    tar -xJf "$archive" -C "$som_part" || exit 1
    som_verify_kit "$som_part/$name" "$archive" || exit 1
    mv "$som_part/$name" "$dir" || exit 1
  fi
  printf '%s\n' "$dir"
)

som_sparkle_dir() {
  local ver=$1 sha=$2
  printf '%s/deps/sparkle-%s-%s\n' "$SWTOR_ON_MAC_CACHE_DIR" "$ver" "${sha:0:12}"
}

som_ensure_sparkle() (
  local ver=$1 url=$2 sha=$3 legacy_root=${4:-${ROOT:-}}
  local dir txz
  dir=$(som_sparkle_dir "$ver" "$sha")
  if [ -d "$dir/Sparkle.framework" ] && [ -x "$dir/bin/generate_appcast" ]; then
    printf '%s\n' "$dir"
    return 0
  fi
  som_begin_staging "dep-sparkle-$ver-${sha:0:12}" || return 1
  if [ -d "$dir/Sparkle.framework" ] && [ -x "$dir/bin/generate_appcast" ]; then
    printf '%s\n' "$dir"
    return 0
  fi
  txz=$(som_fetch_verified "$url" "$sha" "" "$legacy_root") || return $?
  mkdir -p "$SWTOR_ON_MAC_CACHE_DIR/deps" || return 1
  som_mktemp -d "$dir.part.XXXXXX" || return 1
  tar -xJf "$txz" -C "$som_part" || return 1
  rm -rf "$dir" && mv "$som_part" "$dir" || return 1
  som_part=""
  printf '%s\n' "$dir"
)

som_hash_tree() {
  local base=$1 f
  ( cd "$base" && LC_ALL=C find . -type f | LC_ALL=C sort | while IFS= read -r f; do
      printf '%s %s\n' "$f" "$(som_sha256_file "$f")"
    done )
}

som_ensure_appicon() (
  local icon_src=$1 min_ver=$2 sdk=$3
  local key dir
  key=$({
    printf 'min=%s\nsdk=%s\n' "$min_ver" "$sdk"
    som_hash_tree "$icon_src"
  } | som_sha256_stdin | cut -c1-16)
  dir="$SWTOR_ON_MAC_CACHE_DIR/deps/appicon-$key"
  if [ -f "$dir/Assets.car" ] && [ -f "$dir/AppIcon.icns" ]; then
    printf '%s\n' "$dir"
    return 0
  fi
  som_begin_staging "dep-appicon-$key" || return 1
  if [ -f "$dir/Assets.car" ] && [ -f "$dir/AppIcon.icns" ]; then
    printf '%s\n' "$dir"
    return 0
  fi
  mkdir -p "$SWTOR_ON_MAC_CACHE_DIR/deps" || return 1
  som_mktemp -d "$dir.part.XXXXXX" || return 1
  if ! xcrun actool "$icon_src" --compile "$som_part" --platform macosx \
      --minimum-deployment-target "$min_ver" \
      --app-icon AppIcon --output-partial-info-plist "$som_part/partial.plist" >"$som_part/actool.txt" 2>&1; then
    cat "$som_part/actool.txt" >&2
    return 1
  fi
  if [ ! -f "$som_part/Assets.car" ] || [ ! -f "$som_part/AppIcon.icns" ]; then
    cat "$som_part/actool.txt" >&2
    return 1
  fi
  rm -rf "$dir" && mv "$som_part" "$dir" || return 1
  som_part=""
  printf '%s\n' "$dir"
)

som_ensure_helpers() (
  local hold_src=$1 macos_min=$2 sdk=$3
  local clang_ver key dir
  clang_ver=$(clang --version 2>/dev/null | head -n 2)
  key=$({
    printf 'min=%s\nsdk=%s\nclang=%s\n' "$macos_min" "$sdk" "$clang_ver"
    printf 'hold=%s\n' "$(som_sha256_file "$hold_src")"
  } | som_sha256_stdin | cut -c1-16)
  dir="$SWTOR_ON_MAC_CACHE_DIR/deps/helpers-$key"
  if [ -x "$dir/hold-launcher" ]; then
    printf '%s\n' "$dir"
    return 0
  fi
  som_begin_staging "dep-helpers-$key" || return 1
  if [ -x "$dir/hold-launcher" ]; then
    printf '%s\n' "$dir"
    return 0
  fi
  mkdir -p "$SWTOR_ON_MAC_CACHE_DIR/deps" || return 1
  som_mktemp -d "$dir.part.XXXXXX" || return 1
  clang -O2 -arch x86_64 -arch arm64 -mmacosx-version-min="$macos_min" -o "$som_part/hold-launcher" "$hold_src" || return 1
  rm -rf "$dir" && mv "$som_part" "$dir" || return 1
  som_part=""
  printf '%s\n' "$dir"
)

som_ensure_swift_binary() (
  local native_dir=$1 sparkle_ver=$2 sparkle_sha=$3 sdk=$4
  shift 4
  local swift_ver key dir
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
  som_begin_staging "dep-swift-$key" || return 1
  if [ -x "$dir/SWTORonMac" ]; then
    printf '%s\n' "$dir/SWTORonMac"
    return 0
  fi
  mkdir -p "$SWTOR_ON_MAC_CACHE_DIR/deps" || return 1
  som_mktemp -d "$dir.part.XXXXXX" || return 1
  swiftc -O "$@" -o "$som_part/SWTORonMac" "$native_dir"/*.swift || return 1
  rm -rf "$dir" && mv "$som_part" "$dir" || return 1
  som_part=""
  printf '%s\n' "$dir/SWTORonMac"
)
