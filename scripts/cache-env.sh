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
    if [ -s "$lockdir/pid" ]; then
      missing_ticks=0
      pid=$(cat "$lockdir/pid" 2>/dev/null || true)
      case "$pid" in
        '') ;;
        *[!0-9]*)
          if mkdir "$reapdir" 2>/dev/null; then
            if [ -s "$lockdir/pid" ]; then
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
          if [ -d "$lockdir" ] && [ ! -s "$lockdir/pid" ]; then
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

som_file_size() {
  if [ ! -f "$1" ]; then
    echo 0
    return 0
  fi
  if [ "$(uname -s)" = Darwin ]; then
    stat -f %z "$1" 2>/dev/null || echo 0
  else
    stat -c %s "$1" 2>/dev/null || echo 0
  fi
}

som_parse_content_total() {
  local hdr=$1 start=${2:-0}
  [ -s "$hdr" ] || { echo 0; return 0; }
  awk -v start="$start" '
    { sub(/\r$/, "") }
    /^HTTP\// { code = $2 + 0; cl = 0; cr = 0; next }
    /^[Cc][Oo][Nn][Tt][Ee][Nn][Tt]-[Rr][Aa][Nn][Gg][Ee]:/ {
      val = $0
      sub(/^.*\//, "", val)
      if (val ~ /^[0-9]+$/) cr = val + 0
      next
    }
    /^[Cc][Oo][Nn][Tt][Ee][Nn][Tt]-[Ll][Ee][Nn][Gg][Tt][Hh]:/ {
      if ($2 ~ /^[0-9]+$/) cl = $2 + 0
      next
    }
    END {
      if (code == 206 && cr > 0) print cr
      else if (code == 206 && cl > 0) print start + cl
      else if (code == 200 && cl > 0) print cl
      else print 0
    }
  ' "$hdr" 2>/dev/null || echo 0
}

som_fetch_fail() {
  local safe=$1 detail=${2:-$1}
  if [ -n "${SWTOR_ON_MAC_FETCH_ERROR:-}" ]; then
    printf '%s\n' "$safe" >"$SWTOR_ON_MAC_FETCH_ERROR"
  fi
  printf '%s\n' "$detail" >&2
  return 1
}

som_fetch_verified() (
  local url=$1 sha=$2
  local base dir file part got proto=${SWTOR_ON_MAC_FETCH_PROTOCOL:-0}
  local max_tries=${SWTOR_ON_MAC_FETCH_TRIES:-4} retry_delay=${SWTOR_ON_MAC_FETCH_RETRY_DELAY:-2}
  local connect_timeout=${SWTOR_ON_MAC_FETCH_CONNECT_TIMEOUT:-30}
  local speed_time=${SWTOR_ON_MAC_FETCH_SPEED_TIME:-30}
  local speed_limit=${SWTOR_ON_MAC_FETCH_SPEED_LIMIT:-1024}
  local try start_size had_part curl_rc curl_pid http cur total last_cur last_total magic err_msg
  case "$max_tries" in ''|0*|*[!0-9]*) max_tries=4 ;; esac
  case "$retry_delay" in ''|*[!0-9]*) retry_delay=2 ;; esac
  case "$connect_timeout" in ''|0*|*[!0-9]*) connect_timeout=30 ;; esac
  case "$speed_time" in ''|0*|*[!0-9]*) speed_time=30 ;; esac
  case "$speed_limit" in ''|0*|*[!0-9]*) speed_limit=1024 ;; esac
  base=$(basename "$url")
  dir=${3:-$SWTOR_ON_MAC_CACHE_DIR/downloads/$sha}
  file="$dir/$base"
  part="$dir/$base.$sha.part"
  if [ -L "$dir" ] || [ -L "$file" ] || [ -L "$part" ]; then
    som_fetch_fail "Invalid download cache path"
    return 1
  fi
  if [ -f "$file" ]; then
    [ "$proto" = 1 ] && printf '@fetch phase verifying\n' >&2
    got=$(som_sha256_file "$file") || { som_fetch_fail "Cannot verify cached download"; return 1; }
    if [ "$got" != "$sha" ]; then
      som_fetch_fail "Cached download checksum mismatch" "SHA-256 mismatch for $file (expected $sha, got ${got:-none})"
      return 1
    fi
    [ "$proto" = 1 ] && printf '@fetch cached\n' >&2
    printf '%s\n' "$file"
    return 0
  fi

  som_begin_staging "dl-$sha" || { som_fetch_fail "Download cache is busy"; return 1; }
  if [ -L "$dir" ] || [ -L "$file" ] || [ -L "$part" ]; then
    som_fetch_fail "Invalid download cache path"
    return 1
  fi
  if [ -f "$file" ]; then
    [ "$proto" = 1 ] && printf '@fetch phase verifying\n' >&2
    got=$(som_sha256_file "$file") || { som_fetch_fail "Cannot verify cached download"; return 1; }
    if [ "$got" != "$sha" ]; then
      som_fetch_fail "Cached download checksum mismatch" "SHA-256 mismatch for $file (expected $sha, got ${got:-none})"
      return 1
    fi
    [ "$proto" = 1 ] && printf '@fetch cached\n' >&2
    printf '%s\n' "$file"
    return 0
  fi

  mkdir -p "$dir" || { som_fetch_fail "Cannot prepare download folder"; return 1; }
  som_mktemp -d "$dir/.fetch.XXXXXX" || { som_fetch_fail "Cannot prepare download folder"; return 1; }

  # Reuse a complete partial left behind by an interrupted move before touching the network.
  if [ -f "$part" ] && [ -s "$part" ]; then
    [ "$proto" = 1 ] && printf '@fetch phase verifying\n' >&2
    got=$(som_sha256_file "$part" 2>/dev/null || true)
    if [ "$got" = "$sha" ]; then
      mv -f "$part" "$file" || { som_fetch_fail "Cannot finalize downloaded archive"; return 1; }
      [ "$proto" = 1 ] && printf '@fetch phase extracting\n' >&2
      printf '%s\n' "$file"
      return 0
    fi
  fi

  try=1
  while [ "$try" -le "$max_tries" ]; do
    if [ -L "$part" ] || { [ -e "$part" ] && [ ! -f "$part" ]; }; then
      som_fetch_fail "Invalid partial download path"
      return 1
    fi
    start_size=0
    had_part=0
    if [ -f "$part" ]; then
      start_size=$(som_file_size "$part")
      if [ "$start_size" -ge 6 ]; then
        case "$base" in
          *.tar.xz)
            magic=$(head -c 6 "$part" | od -An -tx1 | tr -d ' \n')
            if [ "$magic" != fd377a585a00 ]; then
              rm -f "$part"
              start_size=0
            fi ;;
        esac
      fi
      if [ "$start_size" -gt 0 ]; then had_part=1; fi
    fi

    : >"$som_part/hdr"
    : >"$som_part/http"
    : >"$som_part/err"
    curl_rc=0
    if [ "$proto" = 1 ]; then
      printf '@fetch phase downloading\n' >&2
      last_cur=-1 last_total=-1
      curl -fsSL --connect-timeout "$connect_timeout" --speed-time "$speed_time" --speed-limit "$speed_limit" \
        -C - -D "$som_part/hdr" -w '%{http_code}' -o "$part" "$url" >"$som_part/http" 2>"$som_part/err" &
      curl_pid=$!
      trap 'kill "$curl_pid" 2>/dev/null || true; exit 130' INT
      trap 'kill "$curl_pid" 2>/dev/null || true; exit 143' TERM
      while kill -0 "$curl_pid" 2>/dev/null; do
        cur=$(som_file_size "$part")
        total=$(som_parse_content_total "$som_part/hdr" "$start_size")
        if [ "$cur" != "$last_cur" ] || [ "$total" != "$last_total" ]; then
          printf '@fetch progress %s %s\n' "$cur" "$total" >&2
          last_cur=$cur last_total=$total
        fi
        sleep 0.25
      done
      wait "$curl_pid" || curl_rc=$?
      trap 'exit 130' INT
      trap 'exit 143' TERM
    else
      if [ "$try" = 1 ]; then echo "Downloading $url" >&2; fi
      curl -fL --progress-bar --connect-timeout "$connect_timeout" --speed-time "$speed_time" --speed-limit "$speed_limit" \
        -C - -D "$som_part/hdr" -w '%{http_code}' -o "$part" "$url" >"$som_part/http" || curl_rc=$?
    fi

    http=$(cat "$som_part/http" 2>/dev/null || true)
    if [ "$curl_rc" = 0 ]; then
      if [ "$proto" = 1 ]; then
        cur=$(som_file_size "$part")
        total=$(som_parse_content_total "$som_part/hdr" "$start_size")
        if [ "$total" -le 0 ]; then total=$cur; fi
        printf '@fetch progress %s %s\n' "$cur" "$total" >&2
        printf '@fetch phase verifying\n' >&2
      fi
      got=$(som_sha256_file "$part") || { som_fetch_fail "Cannot verify downloaded archive"; return 1; }
      if [ "$got" = "$sha" ]; then
        mv -f "$part" "$file" || { som_fetch_fail "Cannot finalize downloaded archive"; return 1; }
        [ "$proto" = 1 ] && printf '@fetch phase extracting\n' >&2
        printf '%s\n' "$file"
        return 0
      fi
      rm -f "$part"
      if [ "$had_part" = 1 ] && [ "$try" -lt "$max_tries" ]; then
        try=$((try + 1))
        continue
      fi
      som_fetch_fail "Download verification failed (checksum mismatch)" "SHA-256 mismatch for $url (expected $sha, got ${got:-none})"
      return 1
    fi

    if [ "$curl_rc" = 33 ] || [ "$http" = 416 ]; then
      rm -f "$part"
      if [ "$try" -lt "$max_tries" ]; then
        try=$((try + 1))
        continue
      fi
      som_fetch_fail "Download resume was rejected by the server"
      return 1
    fi

    if [ "$curl_rc" = 23 ]; then
      som_fetch_fail "Cannot write download (check disk space)"
      return 1
    fi

    if [ "$curl_rc" = 22 ]; then
      case "$http" in
        408|429|5[0-9][0-9]) ;;
        [0-9][0-9][0-9])
          som_fetch_fail "Download failed (HTTP $http)"
          return 1 ;;
      esac
    fi

    if [ "$try" -lt "$max_tries" ]; then
      if [ "$retry_delay" -gt 0 ]; then sleep "$retry_delay"; fi
      try=$((try + 1))
      continue
    fi

    case "$curl_rc" in
      6|7) err_msg="Cannot reach download server" ;;
      28)
        if grep -qi 'too slow' "$som_part/err" 2>/dev/null; then
          err_msg="Download stalled (connection too slow)"
        else
          err_msg="Download timed out"
        fi ;;
      18|52|56|92) err_msg="Download interrupted by network error" ;;
      22)
        case "$http" in
          [0-9][0-9][0-9]) err_msg="Download failed (HTTP $http)" ;;
          *) err_msg="Download failed (server error)" ;;
        esac ;;
      35|51|60) err_msg="Secure connection to download server failed" ;;
      *) err_msg="Download failed (network error $curl_rc)" ;;
    esac
    som_fetch_fail "$err_msg"
    return 1
  done
  som_fetch_fail "Download failed"
  return 1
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
  archive=$(som_fetch_verified "$KIT_URL" "$KIT_SHA256" "$SWTOR_ON_MAC_CACHE_DIR/downloads") || exit $?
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
  local ver=$1 url=$2 sha=$3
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
  txz=$(som_fetch_verified "$url" "$sha") || return $?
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

som_has_appicon() {
  local file
  for file in "$1/Assets.car" "$1/AppIcon.icns"; do
    [ -f "$file" ] && [ -s "$file" ] || return 1
  done
}

som_ensure_appicon() (
  local icon_src=$1 min_ver=$2 sdk=$3
  local key dir
  key=$({
    printf 'min=%s\nsdk=%s\n' "$min_ver" "$sdk"
    som_hash_tree "$icon_src"
  } | som_sha256_stdin | cut -c1-16)
  dir="$SWTOR_ON_MAC_CACHE_DIR/deps/appicon-$key"
  if som_has_appicon "$dir"; then
    printf '%s\n' "$dir"
    return 0
  fi
  som_begin_staging "dep-appicon-$key" || return 1
  if som_has_appicon "$dir"; then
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
  if ! som_has_appicon "$som_part"; then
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
    printf 'prewarm=%s\n' "$(som_sha256_file "${hold_src%/*}/prewarm.h")"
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
