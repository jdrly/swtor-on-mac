#!/bin/bash

fx_fetch_errors() {
  local som=$1 d=$2 mode rc tool log out cache
  cache="$d/home/Library/Caches/SWTOR on Mac/downloads"
  log="$d/home/Library/Logs/SWTOR on Mac/install.log"
  out="$d/out"
  mkdir -p "$d/bin" "$cache"
  cat >"$d/bin/stub" <<'STUB'
#!/bin/bash
case ${0##*/} in
  curl)
    echo attempt >>"$SWTOR_ON_MAC_ROOT/attempts"
    while [ "$1" != -o ]; do shift; done
    printf '\3757zXZ\000' >"$2"
    case $FAULT in
      removed) rm "$2" ;;
      unreadable) chmod 000 "$2" ;;
      head) echo html >"$2" ;;
    esac
    echo 200 ;;
  stat) echo "$SIZE" ;;
  head)
    if [ "$FAULT" = head ] && [ "$2" = 200 ]; then
      echo "head failed: $3" >&2; exit 1
    fi
    exec /usr/bin/head "$@" ;;
  shasum)
    case $FAULT in
      hash|cached) echo "shasum failed: $3" >&2; exit 1 ;;
      vanished) rm "$3" ;;
    esac
    echo "$PIN" ;;
  mv) echo "mv failed: $2" >&2; exit 1 ;;
esac
STUB
  chmod +x "$d/bin/stub"
  for tool in curl stat head shasum mv sleep; do ln -s stub "$d/bin/$tool"; done
  for mode in removed unreadable head hash cached vanished rename unexpected; do
    rm -rf "$cache"
    mkdir -p "$cache"
    rm -f "$log"
    : >"$d/attempts"
    case $mode in
      cached) touch "$cache/engine" ;;
      unexpected) rmdir "$cache"; touch "$cache" ;;
    esac
    rc=0
    PATH="$d/bin:$PATH" SWTOR_ON_MAC_ROOT="$d" SWTOR_ON_MAC_ENGINE_URL=http://127.0.0.1/engine \
      SIZE="$(sed -n 's/^ENGINE_SIZE=//p' "$som")" PIN="$(sed -n 's/^ENGINE_SHA256=//p' "$som")" \
      FAULT=$mode "$BASH" "$som" fetch-engine >"$out" 2>&1 || rc=$?
    check "download $mode: failed" test "$rc" -ne 0
    if [ "$mode" = unexpected ]; then
      check "download: unexpected failure records the line and command without arguments" \
        grep -Eq 'ERROR: fetch-engine .*line [1-9][0-9]*.*mkdir$' "$log"
      continue
    fi
    if [ "$mode" = cached ]; then
      check "download: cached file kept without downloading" eval '[ -f "$cache/engine" ] && [ ! -s "$d/attempts" ]'
    else
      check "download $mode: no retry or promotion" eval '[ "$(cat "$d/attempts")" = attempt ] && [ ! -e "$cache/engine" ]'
    fi
    check "download $mode: one logged error" test "$(grep -c 'ERROR:' "$log")" = 1
    case $mode in
      hash|cached) check "$mode: checksum tool failure" grep -q '^@error .*shasum' "$out" ;;
      rename) check "download: cannot save" grep -q '^@error .*save' "$out" ;;
      *) check "$mode: security guidance" grep -q '^@error .*exclusions.*downloads.*Application Support' "$out" ;;
    esac
    case $mode in
      head|hash|cached|rename)
        check "$mode: tool error logged without home path" eval 'grep -q "failed: .*engine" "$log" && ! grep -F "failed: $d" "$log"' ;;
    esac
  done

  sed '/^case "${1:-}" in$/,$d' "$som" >"$d/install.sh"
  cat >>"$d/install.sh" <<'INSTALL'
function preflight { :; }
function check_wrapper { :; }
function df { printf 'header\nvolume 0 0 3000000\n'; }
function unload_agent { false private-argument; }
cmd_install
INSTALL
  rc=0
  SWTOR_ON_MAC_ROOT="$d" "$BASH" "$d/install.sh" >"$out" 2>&1 || rc=$?
  check "install: unexpected failure keeps its status and releases the lock" \
    eval '[ "$rc" = 1 ] && [ ! -e "$d/home/Library/Application Support/SWTOR on Mac/.lock" ]'
  check "install: log the failing line and command without arguments" \
    grep -Eq 'ERROR: install .*line [1-9][0-9]*.*false$' "$log"
}
