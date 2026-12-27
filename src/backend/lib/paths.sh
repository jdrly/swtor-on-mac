# shellcheck shell=bash
# shellcheck disable=SC2034 # Paths shared across backend modules.
ROOT=${SWTOR_ON_MAC_ROOT:-}
case "$ROOT" in
  '')
    H=${HOME:-}
    [ -n "$H" ] || die "HOME is not set" ;;
  /*) H=$ROOT/home ;;
  *) die "SWTOR_ON_MAC_ROOT must be an absolute path" ;;
esac
case "$H" in *[[:cntrl:]]*|*$'\342\200\250'*|*$'\342\200\251'*|*$'\302\205'*) die "Invalid home path" ;; esac
[ -z "$ROOT" ] || [ ! -L "$H" ] || die "Invalid sandbox home"

NAME="Star Wars - The Old Republic"
APP="$ROOT/Applications/$NAME.app"
WINE="$H/Library/Application Support/com.broadsword.swtor/$NAME/swtor-precompiled/Libraries/Wine"
BIN=$WINE/bin
REAL=$WINE/bin-real
SOM="$H/Library/Application Support/SWTOR on Mac"
CACHE="$H/Library/Caches/SWTOR on Mac/arm64"
ENGINE=$SOM/engine-arm64
RUNTIME=$ENGINE/wine.app/Contents/SharedSupport/wine
PREFIX=$SOM/prefix-arm64
SETTINGS=$SOM/settings-03.conf
OVERLAY_SETTINGS=$SOM/overlay-03.conf
CURSOR_SETTINGS=$SOM/cursor-03.conf
ENV_FILE=$SOM/env-arm64
MANIFEST=$SOM/manifest-arm64.sha256
GENERATION=$SOM/generation
STATE_IMPORT=$SOM/state-import-03
IDENTITY="$SOM/gamemode/$NAME.app"
LEGACY=$SOM/rollback-03
LOCK=$SOM/.op.lock
SOURCE=$BACKEND/../components-arm64
if [ -n "$ROOT" ]; then SOURCE=${SWTOR_ON_MAC_COMPONENT_SOURCE:-$SOURCE}; fi

safe_path() {
  local p=$1
  while [ -n "$p" ] && [ "$p" != "$H" ] && [ "$p" != "$ROOT" ]; do
    [ ! -L "$p" ] || die "Unexpected symbolic link"
    p=${p%/*}
  done
}
