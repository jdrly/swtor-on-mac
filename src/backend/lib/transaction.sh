# shellcheck shell=bash
# shellcheck disable=SC2034 # Lock state is consumed by release.
WORK="" changes=0 committed=0 locked=0 reaping=0 legacy_locked=0 reported=0

# replace <destination> [staged item]. Keep the previous inode until commit.
# Hard-link files so replacing a live preloader never leaves an empty slot.
replace() {
  local dst=$1 old="$WORK/old.$changes"
  safe_path "$dst"
  targets[changes]=$dst
  if [ -e "$dst" ]; then
    existed[changes]=1
    changes=$((changes + 1))
    if [ -f "$dst" ] && [ -n "${2:-}" ]; then
      [ -f "$2" ] || die "Unexpected file in installation"
      ln "$dst" "$old"
    else
      [ -z "${2:-}" ] || { [ -d "$dst" ] && [ -d "$2" ]; } || die "Unexpected directory in installation"
      mv "$dst" "$old"
    fi
  else
    existed[changes]=0
    changes=$((changes + 1))
  fi
  if [ -n "${2:-}" ]; then mv -f "$2" "$dst"; fi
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
        mv "$dst" "$WORK/failed.$changes" || { failed=1; continue; }
      fi
      mv -f "$old" "$dst" || failed=1
    elif [ "${existed[changes]}" = 0 ] && [ -e "$dst" ]; then
      mv "$dst" "$WORK/failed.$changes" || failed=1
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
