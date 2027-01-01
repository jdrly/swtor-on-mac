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

STAT_FORMAT=-c
if [[ $OSTYPE = darwin* ]]; then STAT_FORMAT=-f; fi
WINE="" GAME="" resolved_root="" game_stop=""

safe_path() {
  local p=$1 stop=""
  case "$p" in
    "$WINE"|"$WINE"/*) stop=$resolved_root ;;
    "$GAME"|"$GAME"/*) stop=$game_stop ;;
  esac
  while [ -n "$p" ] && [ "$p" != "$H" ] && [ "$p" != "$ROOT" ]; do
    [ ! -L "$p" ] || die "Unexpected symbolic link"
    [ "$p" != "$stop" ] || break
    p=${p%/*}
  done
}

resolve_game_root() {
  local part real owner file game_root
  game_root="$H/Library/Application Support"
  safe_path "$game_root"
  for part in com.broadsword.swtor "$NAME" swtor-precompiled; do
    if [ "$part" = swtor-precompiled ]; then GAME=$game_root/game game_stop=$resolved_root; fi
    game_root=$game_root/$part
    [ -L "$game_root" ] || continue
    case "$game_root" in
      /Volumes/*) ;;
      *)
        owner=$(stat "$STAT_FORMAT" %u "$game_root" 2>/dev/null) || return 1
        [ "$owner" = "$EUID" ] || return 1 ;;
    esac
    # Keep trailing newlines in the directory name until I check for controls.
    real=$(cd -P "$game_root" 2>/dev/null && pwd -P && printf .) || return 1
    real=${real%$'\n.'}
    case "$real" in
      *[[:cntrl:]]*|*$'\342\200\250'*|*$'\342\200\251'*|*$'\302\205'*) return 1 ;;
    esac
    case "$(printf '%s/' "$real" | tr '[:upper:]' '[:lower:]')" in
      //|/system/*|/usr/*|/bin/*|/sbin/*|/etc/*|/var/*|/private/etc/*|/private/var/*|/library/*)
        # macOS can put the fixture sandbox under /private/var/folders.
        [ -n "$ROOT" ] && [[ $real = "$ROOT/"* ]] || return 1 ;;
    esac
    case "$real" in /Volumes/*) ;; *) [ -O "$real" ] || return 1 ;; esac
    [ -d "$real" ] && [ -r "$real" ] && [ -w "$real" ] && [ -x "$real" ] ||
      return 1
    game_root=$real resolved_root=$real
  done
  WINE=$game_root/Libraries/Wine
  BIN=$WINE/bin
  REAL=$WINE/bin-real
  # Generation detection reads the old wrappers before the hook check.
  safe_path "$BIN"
  safe_path "$REAL"
  for file in "$BIN"/* "$REAL"/* "$BIN"/.[!.]* "$REAL"/.[!.]* "$BIN"/..?* "$REAL"/..?*; do
    [ ! -L "$file" ] || return 1
  done
}

resolve_game_root || die "Unexpected symbolic link"
