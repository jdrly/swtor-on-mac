# shellcheck shell=bash
# shellcheck disable=SC2034 # Lock state is consumed by release.
WORK="" changes=0 committed=0 locked=0 legacy_locked=0 reported=0

# A cross-device mv can expose a partial preloader. Publish only verified
# copies, including during undo where errexit is off.
move_item() {
  local src=$1 dst=$2 devices
  devices=$(stat "$STAT_FORMAT" %d "$src" "${dst%/*}") || return 1
  if [ "${devices%%$'\n'*}" = "${devices##*$'\n'}" ]; then
    mv -f "$src" "$dst"
  else
    copy_across "$src" "$dst"
  fi
}

copy_across() (
  local src=$1 dst=$2 tmp=""
  # The parent handles cancellation after this move. Never interrupt undo.
  trap '' HUP INT TERM
  trap 'if [ -n "${tmp:-}" ]; then rm -rf "$tmp"; fi' EXIT
  if [ -d "$src" ]; then
    tmp=$(mktemp -d "${dst%/*}/.stage.XXXXXX") || exit 1
    cp -Rp "$src/." "$tmp" || exit 1
  else
    tmp=$(mktemp "${dst%/*}/.stage.XXXXXX") || exit 1
    cp -p "$src" "$tmp" && cmp -s "$src" "$tmp" || exit 1
  fi
  mv -f "$tmp" "$dst" || exit 1
  tmp=""
  rm -rf "$src"
)

replace() {
  local dst=$1 old="$WORK/old.$changes"
  safe_path "$dst"
  targets[changes]=$dst
  if [ -e "$dst" ]; then
    existed[changes]=1
    changes=$((changes + 1))
    if [ -f "$dst" ] && [ -n "${2:-}" ]; then
      [ -f "$2" ] || die "Unexpected file in installation"
      if ! ln "$dst" "$old" 2>/dev/null; then
        # A partial backup must never become eligible for undo.
        cp -p "$dst" "$old.tmp"
        cmp -s "$dst" "$old.tmp"
        mv -f "$old.tmp" "$old"
      fi
    else
      [ -z "${2:-}" ] || { [ -d "$dst" ] && [ -d "$2" ]; } || die "Unexpected directory in installation"
      move_item "$dst" "$old"
    fi
  else
    existed[changes]=0
    changes=$((changes + 1))
  fi
  if [ -n "${2:-}" ]; then move_item "$2" "$dst"; fi
}

ensure_dir() {
  safe_path "$1"
  if [ ! -d "$1" ]; then
    mkdir "$WORK/new-dir"
    replace "$1" "$WORK/new-dir"
  fi
}

undo() {
  local dst old failed=0
  while [ "$changes" -gt 0 ]; do
    changes=$((changes - 1))
    dst=${targets[changes]}
    old="$WORK/old.$changes"
    if [ -e "$old" ]; then
      if [ "$dst" -ef "$old" ]; then continue; fi
      if [ -d "$old" ] && [ -e "$dst" ]; then
        move_item "$dst" "$WORK/failed.$changes" || { failed=1; continue; }
      fi
      move_item "$old" "$dst" || failed=1
    elif [ "${existed[changes]}" = 0 ] && [ -e "$dst" ]; then
      move_item "$dst" "$WORK/failed.$changes" || failed=1
    fi
  done
  return "$failed"
}

finish() {
  local rc=$?
  trap '' HUP INT TERM
  set +e
  if [ "$committed" = 0 ] && ! undo; then
    proto_error "Restore failed. I kept the backups in ${WORK##*/}"
    reported=1
  elif [ -n "$WORK" ]; then
    rm -rf "$WORK"
  fi
  release
  if [ "$rc" != 0 ] && [ "$reported" = 0 ]; then proto_error "Operation failed"; fi
  exit "$rc"
}
