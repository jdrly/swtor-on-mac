# shellcheck shell=bash
base_keys="renderer vsync metalfx retina native_fullscreen fps_limit fps_limit_battery game_mode metal_hud physical_keyboard mouse_look_speed debug_logging"
overlay_keys="overlay overlay_lines overlay_position overlay_x overlay_y"
unknown_settings=() unknown_overlay=() unknown_cursor=()

settings_defaults() {
  overlay=0 overlay_lines=fps,frametime,draws,version overlay_position=top-right overlay_x=0 overlay_y=0
  renderer=dx9 vsync=1 metalfx=off retina=1 native_fullscreen=1 fps_limit=0 fps_limit_battery=0
  game_mode=1 metal_hud=0 physical_keyboard=1 mouse_look_speed=1 cursor_size=1 debug_logging=0
  unknown_settings=() unknown_overlay=() unknown_cursor=()
}
settings_defaults

set_value() {
  local rest item seen=, coordinate='^[+-]?[0-9]{1,4}$'
  case "$1" in
    overlay_lines)
      rest=$2,
      while [ -n "$rest" ]; do
        item=${rest%%,*}
        case "$item" in fps|frametime|gpu|draws|cpu|switches|version) ;; *) return 1 ;; esac
        [[ $seen != *",$item,"* ]] || return 1
        seen=$seen$item,
        rest=${rest#*,}
      done
      overlay_lines=$2
      return ;;
    overlay_position)
      case "$2" in
        top-left|top-center|top-right|center-left|center|center-right|bottom-left|bottom-center|bottom-right) overlay_position=$2 ;;
        *) return 1 ;;
      esac
      return ;;
    overlay_x|overlay_y)
      [[ $2 =~ $coordinate ]] && [ "$2" -ge -4096 ] && [ "$2" -le 4096 ] || return 1
      rest=${2#[+-]}
      if [[ $2 = -* ]]; then printf -v "$1" '%d' "$((-10#$rest))"
      else printf -v "$1" '%d' "$((10#$rest))"; fi
      return ;;
  esac
  case "$1:$2" in
    renderer:dx9|renderer:dx12|fps_limit:0|fps_limit:30|fps_limit:40|fps_limit:60|fps_limit:120|\
    mouse_look_speed:0.5|mouse_look_speed:1|mouse_look_speed:1.5|mouse_look_speed:2|\
    cursor_size:1|cursor_size:1.5|cursor_size:2|\
    metalfx:off|metalfx:quality|metalfx:balanced|metalfx:performance|\
    vsync:[01]|retina:[01]|native_fullscreen:[01]|fps_limit_battery:[01]|game_mode:[01]|\
    metal_hud:[01]|overlay:[01]|physical_keyboard:[01]|debug_logging:[01]) printf -v "$1" '%s' "$2" ;;
    *) return 1 ;;
  esac
}

load_value() {
  case "$1:$2" in
    fps_limit:45) fps_limit=40 ;;
    metalfx:0) metalfx=off ;;
    metalfx:1) metalfx=balanced ;;
    *) set_value "$1" "$2" ;;
  esac
}

read_settings() {
  local file=$1 fields=$2 bucket=${3:-} line key seen=" " size=0
  local safe_unknown='^[A-Za-z0-9_]+=[A-Za-z0-9._,:-]*$'
  safe_path "$file"
  [ -f "$file" ] && [ -r "$file" ] || die "Cannot read settings"
  while IFS= read -r line; do
    key=${line%%=*}
    if [[ " $fields " = *" $key "* ]]; then
      load_value "$key" "${line#*=}" || die "Invalid settings"
    elif [[ $line =~ $safe_unknown ]]; then
      case "$bucket" in
        settings) unknown_settings+=("$line") ;;
        overlay) unknown_overlay+=("$line") ;;
        cursor) unknown_cursor+=("$line") ;;
      esac
    else
      die "Invalid settings"
    fi
    case "$seen" in *" $key "*) die "Duplicate setting" ;; esac
    seen="$seen$key "
    size=$((size + ${#line} + 1))
  done <"$file"
  for key in $fields; do
    [[ "$seen" = *" $key "* || "$key" = vsync ]] || die "Incomplete settings"
  done
  # Bash read can silently skip NULs or stop at a short read.
  [ "$size" -eq "$(wc -c <"$file")" ] || die "Incomplete settings"
}

settings_load() {
  unknown_settings=() unknown_overlay=() unknown_cursor=()
  read_settings "$SETTINGS" "$base_keys" settings
  safe_path "$OVERLAY_SETTINGS"
  if [ -e "$OVERLAY_SETTINGS" ]; then read_settings "$OVERLAY_SETTINGS" "$overlay_keys" overlay; fi
  safe_path "$CURSOR_SETTINGS"
  if [ -e "$CURSOR_SETTINGS" ]; then read_settings "$CURSOR_SETTINGS" cursor_size cursor; fi
}

settings_valid() {
  (
    trap - EXIT HUP TERM INT
    exec >/dev/null 2>&1
    if [ -e "$SETTINGS" ] || [ -L "$SETTINGS" ] || [ "${active:-}" = arm64 ]; then
      settings_load
    fi
  )
}

settings_backup_file() {
  local file=$1 stamp=$2 bak n=0
  safe_path "${file%/*}"
  [ -e "$file" ] || [ -L "$file" ] || return 0
  bak="$file.bak.$stamp"
  while [ -e "$bak" ] || [ -L "$bak" ]; do
    n=$((n + 1))
    bak="$file.bak.$stamp.$n"
  done
  safe_path "$bak"
  if [ -L "$file" ]; then
    mv "$file" "$bak"
    # shellcheck disable=SC2034 # undo reads both arrays.
    targets[changes]=$bak existed[changes]=0
    changes=$((changes + 1))
    return 0
  fi
  if [ -f "$file" ]; then
    if ln "$file" "$bak" 2>/dev/null; then
      # shellcheck disable=SC2034 # undo reads both arrays.
      targets[changes]=$bak existed[changes]=0
      changes=$((changes + 1))
    else
      cp -p "$file" "$WORK/bak.$changes" && replace "$bak" "$WORK/bak.$changes"
    fi
  else
    replace "$file"
    cp -RP "$WORK/old.$((changes - 1))" "$WORK/bak.$changes"
    replace "$bak" "$WORK/bak.$changes"
  fi
}

settings_file_valid() {
  local file=$1 fields=$2 bucket=$3
  (
    trap - EXIT HUP TERM INT
    exec >/dev/null 2>&1
    read_settings "$file" "$fields" "$bucket"
  )
}

settings_reset() {
  local stamp base_ok=0 overlay_ok=1 cursor_ok=1
  stamp=$(date +%Y%m%d-%H%M%S)
  if settings_file_valid "$SETTINGS" "$base_keys" settings; then base_ok=1; fi
  if [ -e "$OVERLAY_SETTINGS" ] || [ -L "$OVERLAY_SETTINGS" ]; then
    if ! settings_file_valid "$OVERLAY_SETTINGS" "$overlay_keys" overlay; then overlay_ok=0; fi
  fi
  if [ -e "$CURSOR_SETTINGS" ] || [ -L "$CURSOR_SETTINGS" ]; then
    if ! settings_file_valid "$CURSOR_SETTINGS" cursor_size cursor; then cursor_ok=0; fi
  fi
  settings_defaults
  if [ "$base_ok$overlay_ok$cursor_ok" = 111 ]; then
    settings_backup_file "$SETTINGS" "$stamp"
    settings_backup_file "$OVERLAY_SETTINGS" "$stamp"
    settings_backup_file "$CURSOR_SETTINGS" "$stamp"
  else
    if [ "$base_ok" = 1 ]; then
      read_settings "$SETTINGS" "$base_keys" settings
    else
      settings_backup_file "$SETTINGS" "$stamp"
    fi
    if [ -e "$OVERLAY_SETTINGS" ] || [ -L "$OVERLAY_SETTINGS" ]; then
      if [ "$overlay_ok" = 1 ]; then
        read_settings "$OVERLAY_SETTINGS" "$overlay_keys" overlay
      else
        settings_backup_file "$OVERLAY_SETTINGS" "$stamp"
      fi
    fi
    if [ -e "$CURSOR_SETTINGS" ] || [ -L "$CURSOR_SETTINGS" ]; then
      if [ "$cursor_ok" = 1 ]; then
        read_settings "$CURSOR_SETTINGS" cursor_size cursor
      else
        settings_backup_file "$CURSOR_SETTINGS" "$stamp"
      fi
    fi
  fi
  settings_write
}

settings_write() {
  local key
  {
    for key in $base_keys; do printf '%s=%s\n' "$key" "${!key}"; done
    if [ "${#unknown_settings[@]}" -gt 0 ]; then printf '%s\n' "${unknown_settings[@]}"; fi
  } >"$WORK/settings"
  replace "$SETTINGS" "$WORK/settings"
  # I keep the 12 keys older 0.3 builds require in the original file.
  {
    for key in $overlay_keys; do printf '%s=%s\n' "$key" "${!key}"; done
    if [ "${#unknown_overlay[@]}" -gt 0 ]; then printf '%s\n' "${unknown_overlay[@]}"; fi
  } >"$WORK/overlay"
  replace "$OVERLAY_SETTINGS" "$WORK/overlay"
  {
    printf 'cursor_size=%s\n' "$cursor_size"
    if [ "${#unknown_cursor[@]}" -gt 0 ]; then printf '%s\n' "${unknown_cursor[@]}"; fi
  } >"$WORK/cursor"
  replace "$CURSOR_SETTINGS" "$WORK/cursor"
}

settings_import_legacy() {
  local line key value dx12fps="" dx12hud="" file=$SOM/settings.conf
  safe_path "$file"
  [ -e "$file" ] || return 0
  [ -f "$file" ] && [ -r "$file" ] || die "Cannot read previous settings"
  while IFS= read -r line || [ -n "$line" ]; do
    value=${line#*=}
    case "$value" in on) value=1 ;; off) value=0 ;; esac
    case "${line%%=*}" in
      dx12) if [ "$value" = 1 ]; then renderer=dx12; else renderer=dx9; fi; continue ;;
      dx12fps) dx12fps=$value; continue ;;
      dx12.hud) dx12hud=$value; continue ;;
      overlaylines) key=overlay_lines ;;
      overlaypos) key=overlay_position ;;
      overlayoffset)
        if [[ $value = *,* ]]; then
          set_value overlay_x "${value%,*}" || true
          set_value overlay_y "${value#*,}" || true
        fi
        continue ;;
      vsync|retina|overlay|metalfx) key=${line%%=*} ;;
      nativefs) key=native_fullscreen ;;
      fpslimit) key=fps_limit ;;
      fpsbattery) key=fps_limit_battery ;;
      gamemode) key=game_mode ;;
      hud) key=metal_hud ;;
      physkeys) key=physical_keyboard ;;
      mousespeed) key=mouse_look_speed ;;
      cursorsize) key=cursor_size ;;
      debug) key=debug_logging ;;
      *) continue ;;
    esac
    load_value "$key" "$value" || continue
  done <"$file"
  if [ "$renderer" = dx12 ]; then
    load_value fps_limit "$dx12fps" || true
    set_value metal_hud "$dx12hud" || true
  fi
}

write_env() {
  local app
  app=$(sed -n 's/^app \([0-9A-Za-z.+-]\{1,40\}\)$/\1/p' "$BACKEND/../VERSIONS" || true)
  cat >"$WORK/env" <<EOF
FEX_HARDWARE_TSO=1
SWTOR_FPS_LIMIT=$fps_limit
MTL_HUD_ENABLED=$metal_hud
SWTOR_RENDERER=$renderer
SWTOR_VSYNC=$vsync
SWTOR_METALFX=$metalfx
SWTOR_NATIVE_FULLSCREEN=$native_fullscreen
SWTOR_FPS_LIMIT_BATTERY=$fps_limit_battery
SWTOR_GAME_MODE=$game_mode
SWTOR_MOUSE_LOOK_SPEED=$mouse_look_speed
SWTOR_DEBUG_LOGGING=$debug_logging
SWTOR_APP_VERSION=${app:-unknown}
EOF
  if [ "$overlay" = 1 ]; then
    echo "SWTOR_OVERLAY=$overlay_lines:$overlay_position:$overlay_x,$overlay_y" >>"$WORK/env"
  fi
  replace "$ENV_FILE" "$WORK/env"
}

# Wine regedit can exit zero on error. Check the saved values in user.reg,
# where HKCU is implicit and path separators are doubled.
mac_driver_matches() {
  awk '
    FNR == 1 { section = "" }
    /^\[/ {
      sub(/^\[HKEY_CURRENT_USER\\/, "[")
      sub(/\].*/, "]")
      gsub(/\\\\/, "\\")
      section = tolower($0)
    }
    /^"/ {
      key = section tolower($0)
      if (NR == FNR) needed[key] = 1
      else delete needed[key]
    }
    END { for (key in needed) exit 1 }
  ' "$WORK/mac-driver.reg" "$PREFIX/user.reg"
}

sync_mac_driver() {
  local reg=$PREFIX/mac-driver.reg user=$PREFIX/user.reg rc=0
  local retina_mode=n fullscreen=n keyboard=n filter=""
  if [ "$retina" = 1 ]; then retina_mode=y; fi
  if [ "$native_fullscreen" = 1 ]; then fullscreen=y; fi
  if [ "$physical_keyboard" = 1 ]; then keyboard=y; fi
  if [ "$cursor_size" != 1 ]; then filter=$'\n"CursorScaleFilter"="xbr"'; fi
  cat >"$WORK/mac-driver.reg" <<EOF
REGEDIT4

[HKEY_CURRENT_USER\Software\Wine\Mac Driver]
"RetinaMode"="$retina_mode"
"NativeFullscreen"="n"
"MonitorBelowHousing"="$fullscreen"
"PhysicalKeyboard"="$keyboard"

[HKEY_CURRENT_USER\Software\Wine\AppDefaults\swtor.exe\Mac Driver]
"NativeFullscreen"="$fullscreen"
"RawMouseWhenCursorHidden"="y"
"PhysicalKeyboard"="$keyboard"
"CursorScale"="$cursor_size"$filter

[HKEY_CURRENT_USER\Software\Wine\AppDefaults\swtor_RC2.exe\Mac Driver]
"NativeFullscreen"="$fullscreen"
"RawMouseWhenCursorHidden"="y"
"PhysicalKeyboard"="$keyboard"
"CursorScale"="$cursor_size"$filter
EOF
  safe_path "$reg"
  [ ! -e "$reg" ] || [ -f "$reg" ] || die "Invalid Mac driver settings"
  if [ -z "$ROOT" ] || [ -z "${SWTOR_ON_MAC_COMPONENT_SOURCE:-}" ]; then
    safe_path "$user"
    [ -s "$user" ] && [ -f "$user" ] || die "Incomplete prefix"
    if ! mac_driver_matches; then
      # Keep the original in the transaction. Wine can truncate a hard-linked hive in place.
      cp -p "$user" "$WORK/user.reg"
      replace "$user" "$WORK/user.reg"
      env -u WINE_COMPATDB_FILE WINE_COMPATDB='exe=*;emulate_modeset=false
exe=rundll32.exe;dll_overrides=mscoree=' \
        WINEPREFIX="$PREFIX" WINEDEBUG=-all FEX_HARDWARE_TSO=1 \
        "$RUNTIME/bin/wine" regedit /S - <"$WORK/mac-driver.reg" >/dev/null 2>&1 || rc=$?
      WINEPREFIX="$PREFIX" "$RUNTIME/bin/wineserver" -w >/dev/null 2>&1 || die "Wine did not finish"
      [ "$rc" = 0 ] && mac_driver_matches || die "Cannot apply Mac driver settings"
    fi
  fi
  if ! cmp -s "$WORK/mac-driver.reg" "$reg"; then replace "$reg" "$WORK/mac-driver.reg"; fi
}
