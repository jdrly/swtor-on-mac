# shellcheck shell=bash
keys="renderer metalfx retina native_fullscreen fps_limit fps_limit_battery game_mode metal_hud physical_keyboard mouse_look_speed debug_logging"
renderer=dx9 metalfx=0 retina=1 native_fullscreen=1 fps_limit=0 fps_limit_battery=0
game_mode=1 metal_hud=0 physical_keyboard=1 mouse_look_speed=1 debug_logging=0

set_value() {
  case "$1:$2" in
    renderer:dx9|renderer:dx12|fps_limit:0|fps_limit:30|fps_limit:40|fps_limit:45|fps_limit:60|\
    mouse_look_speed:0.5|mouse_look_speed:1|mouse_look_speed:1.5|mouse_look_speed:2|\
    metalfx:[01]|retina:[01]|native_fullscreen:[01]|fps_limit_battery:[01]|game_mode:[01]|\
    metal_hud:[01]|physical_keyboard:[01]|debug_logging:[01]) printf -v "$1" '%s' "$2" ;;
    *) return 1 ;;
  esac
}

settings_load() {
  local line key seen=" " count=0 size=0
  safe_path "$SETTINGS"
  [ -f "$SETTINGS" ] && [ -r "$SETTINGS" ] || die "Cannot read settings"
  while IFS= read -r line; do
    key=${line%%=*}
    set_value "$key" "${line#*=}" || die "Invalid settings"
    case "$seen" in *" $key "*) die "Duplicate setting" ;; esac
    seen="$seen$key "
    count=$((count + 1))
    size=$((size + ${#line} + 1))
  done <"$SETTINGS"
  # Bash read can silently skip NULs or stop at a short read.
  [ "$count" = 11 ] && [ "$size" -eq "$(wc -c <"$SETTINGS")" ] || die "Incomplete settings"
}

settings_write() {
  local key
  for key in $keys; do printf '%s=%s\n' "$key" "${!key}"; done >"$WORK/settings"
  replace "$SETTINGS" "$WORK/settings"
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
      metalfx) key=metalfx; case "$value" in quality|balanced|performance) value=1 ;; esac ;;
      retina) key=retina ;;
      nativefs) key=native_fullscreen ;;
      fpslimit) key=fps_limit ;;
      fpsbattery) key=fps_limit_battery ;;
      gamemode) key=game_mode ;;
      hud) key=metal_hud ;;
      physkeys) key=physical_keyboard ;;
      mousespeed) key=mouse_look_speed ;;
      debug) key=debug_logging ;;
      *) continue ;;
    esac
    set_value "$key" "$value" || continue
  done <"$file"
  if [ "$renderer" = dx12 ]; then
    set_value fps_limit "$dx12fps" || true
    set_value metal_hud "$dx12hud" || true
  fi
}

# Paths are relative to SOM or CACHE. The wrapper expands them without a shell parser.
write_env() {
  cat >"$WORK/env" <<EOF
FEX_HARDWARE_TSO=1
D9MT_FPS_CAP=$fps_limit
D9MT_AIR_CACHE=d9mt/air-cache.sqlite3
D9MT_PSO_ARCHIVE_DIR=d9mt/pso
MTL_HUD_ENABLED=$metal_hud
WINE_MAC_APP_NAME=$NAME
WINE_MAC_APP_BUNDLE=gamemode/$NAME.app
WINE_MAC_APP_BUNDLE_ID=$BUNDLE_ID
WINE_MAC_APP_ICON=gamemode/$NAME.app/Contents/Resources/app.icns
SWTOR_RENDERER=$renderer
SWTOR_METALFX=$metalfx
SWTOR_RETINA=$retina
SWTOR_NATIVE_FULLSCREEN=$native_fullscreen
SWTOR_FPS_LIMIT_BATTERY=$fps_limit_battery
SWTOR_GAME_MODE=$game_mode
SWTOR_PHYSICAL_KEYBOARD=$physical_keyboard
SWTOR_MOUSE_LOOK_SPEED=$mouse_look_speed
SWTOR_DEBUG_LOGGING=$debug_logging
EOF
  replace "$ENV_FILE" "$WORK/env"
}
