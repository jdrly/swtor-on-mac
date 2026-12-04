# shellcheck shell=bash
# Fixture group flushcap (scripts/test-fixtures.sh only): Settings' Fewer GPU Batches is gone
# (0.1.10). d9mt's swtor profile caps flushes itself since d9mt #222, so the app never sets
# D9MT_FLUSH_CAP; a development build's d9mt-ab.sh flush-cap-off stays the A/B switch (group
# d9mt-ab). On an install planted far enough for som.sh set, its settings.conf written by an older
# version with flushcap=on, without the official app, Wine or the engine:
# - som.sh settings doesn't list flushcap, and som.sh set flushcap is refused;
# - another setting's change rewrites settings.conf without flushcap and the env without
#   SWTOR_FLUSH_CAP, and goes through;
# - the wrapper neither reads SWTOR_FLUSH_CAP nor sets D9MT_FLUSH_CAP (a source check: the game's
#   start needs the engine; scripts/test-sandbox.sh's section 6b runs it on a stand-in).
# Sourced; check, piped and the counters come from lib.sh.
#
#   fx_flushcap <app> <wine-wrapper.sh> <folder>

# fx_fc_som <arguments>: the app's som.sh in the planted root; FX_RC its exit status,
# $FX_FC_D/out.txt what it printed
fx_fc_som() {
  FX_RC=0
  SWTOR_ON_MAC_ROOT="$FX_FC_D/root" /bin/bash "$FX_FC_SOMSH" "$@" >"$FX_FC_D/out.txt" 2>&1 || FX_RC=$?
}
# fx_fc_wrapper_clean <wine-wrapper.sh>: the file is there, and no line but a comment names
# SWTOR_FLUSH_CAP or D9MT_FLUSH_CAP
fx_fc_wrapper_clean() {
  local code
  [ -s "$1" ] && code=$(grep -v "^[[:space:]]*#" "$1") && [ -n "$code" ] &&
    ! printf '%s\n' "$code" | piped -e SWTOR_FLUSH_CAP -e D9MT_FLUSH_CAP
}

fx_flushcap() {
  local app=$1 wrapper=$2 d=$3 som
  FX_FC_D=$d FX_FC_SOMSH="$app/Contents/Resources/som.sh"
  som="$d/root/home/Library/Application Support/SWTOR on Mac"
  mkdir -p "$som/engine" "$som/prefix"
  echo '{}' >"$som/install-manifest.json"
  sed -n 's/^ENGINE_SHA256=//p' "$FX_FC_SOMSH" >"$som/engine/.som-source"
  : >"$som/prefix/user.reg"
  # (an older version's file: Debug Logging off, so no d9mt flags file is written)
  printf '# SWTOR on Mac settings\ndebug=off\nhud=on\nflushcap=on\n' >"$som/settings.conf"
  printf 'SWTOR_FLUSH_CAP=1\n' >"$som/env"

  fx_fc_som settings
  check "flushcap: som.sh settings doesn't list it ($FX_RC)" eval '[ "$FX_RC" = 0 ] && grep -qx hud=on "$d/out.txt" && ! grep -q "^flushcap=" "$d/out.txt"'
  SWTOR_ON_MAC_DRY_RUN=1 fx_fc_som set flushcap on
  check "flushcap: som.sh set flushcap on refused ($FX_RC)" eval '[ "$FX_RC" = 2 ] && grep -qx "@error Unknown setting: flushcap=on" "$d/out.txt"'
  fx_fc_som set hud off
  check "flushcap: another setting's change goes through over a settings.conf with flushcap=on ($FX_RC)" eval '[ "$FX_RC" = 0 ] && grep -q "^@done hud=off" "$d/out.txt" && grep -qx hud=off "$som/settings.conf"'
  check "flushcap: settings.conf rewritten without it" eval '! grep -q "^flushcap=" "$som/settings.conf"'
  check "flushcap: the env without SWTOR_FLUSH_CAP or D9MT_FLUSH_CAP" eval '[ -s "$som/env" ] && ! grep -q -e SWTOR_FLUSH_CAP -e D9MT_FLUSH_CAP "$som/env"'
  check "flushcap: the wrapper neither reads SWTOR_FLUSH_CAP nor sets D9MT_FLUSH_CAP (comments aside)" fx_fc_wrapper_clean "$wrapper"
  rm -rf "$d"
}
