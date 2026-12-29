# shellcheck shell=bash
# shellcheck disable=SC2154 # I load renderer, retina and native_fullscreen in settings.sh.
fit_screens() {
  osascript -l JavaScript <<'JXA'
ObjC.import('AppKit')
var screens = $.NSScreen.screens
var frame = $.NSWindow.frameRectForContentRectStyleMask($.NSMakeRect(0, 0, 100, 100),
    $.NSWindowStyleMaskTitled | $.NSWindowStyleMaskClosable |
    $.NSWindowStyleMaskMiniaturizable | $.NSWindowStyleMaskResizable)
var bar = frame.size.height - 100
function top(r) { return r.origin.y + r.size.height }
var mainTop = top(screens.firstObject.frame), entries = []
for (var i = 0; i < screens.count; i++) {
    var screen = screens.objectAtIndex(i), f = screen.frame, v = screen.visibleFrame
    entries.push([f.origin.x, mainTop - top(f), f.size.width, f.size.height,
                  v.origin.x, mainTop - top(v) + bar, v.size.width, v.size.height - bar,
                  screen.safeAreaInsets.top, top(f) - top(v), screen.backingScaleFactor].join(','))
}
entries.join(' ')
JXA
}

fit_window() (
  exec >/dev/null
  local users=$PREFIX/drive_c/users win_user="" profile rel=AppData/Local/SWTOR/swtor/settings
  local name=client_settings.ini ini backup state=$SOM/fit-$renderer reg="" last="" fitted screens mode tail_byte
  local log="$H/Library/Logs/SWTOR on Mac/fit-window.log" result="fitted already"
  if [ "$renderer" = dx12 ]; then name=client_settings_DX12.ini; fi
  resolve_win_user
  case "$win_user" in *..*) return 0 ;; esac
  ini=$users/$win_user/$rel/$name
  safe_path "$ini"
  if [ ! -e "$ini" ]; then
    ini=$users/crossover/$rel/$name
    for profile in "$users"/*; do
      case "${profile##*/}" in Public|crossover) continue ;; esac
      if [ -f "$profile/$rel/$name" ]; then ini=$profile/$rel/$name; break; fi
    done
    safe_path "$ini"
  fi
  [ -f "$ini" ] && [ -r "$ini" ] || return 0
  backup=$SOM/backup/$name
  safe_path "$backup"
  safe_path "$state"
  [ ! -e "$backup" ] || [ -f "$backup" ] || return 0
  [ ! -e "$state" ] || [ -f "$state" ] || return 0
  if [ "$#" -gt 0 ]; then screens="$*"
  elif [ -n "$ROOT" ]; then screens=${SWTOR_ON_MAC_TEST_SCREENS:-}
  elif [ "$(uname -s)" = Darwin ]; then
    IFS= read -r -t 3 screens < <(fit_screens) || return 0
  else return 0; fi
  [ -n "$screens" ] || return 0
  if [ "$renderer" = dx9 ] && [ "$native_fullscreen" = 1 ]; then
    safe_path "$PREFIX/system.reg"
    if [ -f "$PREFIX/system.reg" ]; then reg=$PREFIX/system.reg; fi
  fi
  tail_byte=$(tail -c 1 "$ini") || return 0
  if [ -f "$state" ]; then IFS= read -r last <"$state" || last=""; fi
  FIT_SCREENS=$screens FIT_REG=$reg FIT_STATE=$last FIT_OUTPUT=$WORK/fit.size \
    awk -v kind="$renderer" -v retina="$retina" -v native="$native_fullscreen" \
      -v nonl="${tail_byte:+1}" -f "$BACKEND/lib/fit_window.awk" "$ini" >"$WORK/fit.ini" || return 0
  [ -s "$WORK/fit.ini" ] && [ -s "$WORK/fit.size" ] || return 0
  if ! cmp -s "$ini" "$WORK/fit.ini"; then
    mode=$(stat -c %a "$ini" 2>/dev/null || stat -f %Lp "$ini") || return 0
    if [ ! -e "$backup" ]; then
      mkdir -p "${backup%/*}" && cp -p "$ini" "$WORK/fit.backup" &&
        ln "$WORK/fit.backup" "$backup" || return 0
    fi
    chmod "$mode" "$WORK/fit.ini" && mv -f "$WORK/fit.ini" "$ini" || return 0
    result=fitted
  fi
  fitted=$(<"$WORK/fit.size")
  mv -f "$WORK/fit.size" "$state" || return 0
  safe_path "$log"
  [ ! -e "$log" ] || [ -f "$log" ] || return 0
  mkdir -p "${log%/*}" && printf 'fit-window: %s %s %s\n' "$renderer" "$result" "$fitted" >"$WORK/fit.log" &&
    mv -f "$WORK/fit.log" "$log"
)
