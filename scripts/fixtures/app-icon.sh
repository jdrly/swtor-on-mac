# shellcheck shell=bash
# Fixture group app-icon (scripts/test-fixtures.sh only): the game's icon and name in macOS's
# Game Mode banner, the Dock and Cmd+Tab, on a planted install with stand-in icons, a stand-in engine and
# stand-ins for lsregister and ps. Sourced; check and its counters come from lib.sh.
#
#   fx_app_icon <app> <folder> <test-app-icon.sh>

# fx_ai_som <som.sh arguments>: the staged som.sh on the planted install; FX_RC its exit status,
# $FX_AI_D/out.txt what it printed
fx_ai_som() {
  FX_RC=0
  PATH="$FX_AI_D/bin:$PATH" SWTOR_ON_MAC_ROOT="$FX_AI_ROOT" SWTOR_ON_MAC_SETTLE=0 \
    /bin/bash "$FX_AI_D/res/som.sh" "$@" >"$FX_AI_D/out.txt" 2>&1 || FX_RC=$?
}
# fx_ai_lib <commands>: the same with som.sh's functions; $FX_AI_D/lib.log what they logged
fx_ai_lib() {
  FX_RC=0
  PATH="$FX_AI_D/bin:$PATH" SWTOR_ON_MAC_ROOT="$FX_AI_ROOT" \
    /bin/bash -c '. "$1/som-lib.sh"; RES=$1; LOGFILE=$2; load_settings; eval "$3"' - "$FX_AI_D/res" "$FX_AI_D/lib.log" "$1" >"$FX_AI_D/out.txt" 2>&1 || FX_RC=$?
}
# fx_ai_icon <icon file>: the bundle has that icon, and its Info.plist names it and the game
fx_ai_icon() {
  cmp -s "$1" "$FX_AI_C/Resources/app.icns" &&
    grep -qF '<key>CFBundleIconFile</key><string>app.icns</string>' "$FX_AI_C/Info.plist" &&
    grep -qF '<key>CFBundleDisplayName</key><string>Star Wars: The Old Republic</string>' "$FX_AI_C/Info.plist"
}
# fx_ai_old: the bundle as 0.1.17 made it
fx_ai_old() {
  rm -rf "$FX_AI_C/Resources"
  sed '/CFBundleIconFile/d; /CFBundleDisplayName/d' "$FX_AI_C/Info.plist" >"$FX_AI_D/plist"
  cp "$FX_AI_D/plist" "$FX_AI_C/Info.plist"
}
# fx_ai_start [program]: the game, or that program, started through the wrapper from an environment
# that has both variables already; prints "<program>|<SWTOR_APP_ICON>|<SWTOR_APP_NAME>" as it got them
fx_ai_start() {
  rm -f "$FX_AI_D/seen"
  SWTOR_ON_MAC_ROOT="$FX_AI_ROOT" SWTOR_ON_MAC_MACOS_VERSION=26.4 SWTOR_APP_ICON=stale SWTOR_APP_NAME=stale \
    "$FX_AI_D/launcher/bin/wine64-preloader" "$FX_AI_D/launcher/bin/wine64" "${1:-$FX_AI_D/game/swtor.exe}" >/dev/null 2>&1
  cat "$FX_AI_D/seen"
}

fx_app_icon() {
  local d=$2 decide=$3 res="$1/Contents/Resources" som bs own log gm dx want name="Star Wars: The Old Republic"
  mkdir -p "$d/bin" "$d/res/d9mt" "$d/root" "$d/launcher/bin" "$d/launcher/bin-real" "$d/game"
  FX_AI_D=$d FX_AI_ROOT="$(cd "$d/root" && pwd -P)"
  som="$FX_AI_ROOT/home/Library/Application Support/SWTOR on Mac"
  FX_AI_C="$som/gamemode/SWTOR.app/Contents"
  # shellcheck disable=SC2034 # (read in check's eval strings)
  log="$FX_AI_ROOT/home/Library/Logs/SWTOR on Mac/rehook.log"
  bs="$FX_AI_ROOT/Applications/Star Wars - The Old Republic.app/Contents/Resources/app.icns"
  own="$d/res/AppIcon.icns"
  cp "$res/som.sh" "$res/dxvk.conf" "$d/res/"
  cp "$res/d9mt/VERSION" "$d/res/d9mt/"
  sed '/^if ! load_settings; then$/,$d' "$res/som.sh" >"$d/res/som-lib.sh"
  echo "this app's icon" >"$own"
  mkdir -p "${bs%/*}" "$som/engine/bin" "$som/engine/lib/wine/x86_64-unix"
  echo "the official app's icon" >"$bs"
  echo '{}' >"$som/install-manifest.json"
  sed -n 's/^ENGINE_SHA256=//p' "$res/som.sh" >"$som/engine/.som-source"
  echo loader >"$som/engine/lib/wine/x86_64-unix/wine"
  printf '#!/bin/bash\necho "$*" >>%q\n' "$d/registered" >"$d/lsregister"
  chmod 755 "$d/lsregister"
  if [ "$(uname -s)" != Darwin ]; then   # (GNU cp has no -c, macOS's clone)
    printf '#!/bin/bash\n[ "$1" != -c ] || shift\nexec /bin/cp "$@"\n' >"$d/bin/cp"
    chmod 755 "$d/bin/cp"
  fi

  # Install's bundle
  fx_ai_lib 'write_env; install_gamemode'
  check "app-icon: install: the bundle has the official app's icon, named in its Info.plist ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_ai_icon "$bs"'
  check "app-icon: install: a sandbox's bundle isn't registered with LaunchServices" \
    eval 'grep -q "^+ mv .*/SWTOR.app$" "$d/lib.log" && ! grep -q lsregister "$d/lib.log"'
  SWTOR_ON_MAC_LSREGISTER="$d/lsregister" SWTOR_ON_MAC_DRY_RUN=1 fx_ai_lib install_gamemode
  check "app-icon: a dry run registers nothing ($FX_RC)" eval '[ "$FX_RC" = 0 ] && [ ! -e "$d/registered" ]'

  # The hook check on a bundle of 0.1.17 or older
  fx_ai_old
  check "app-icon: control: 0.1.17's bundle fails the icon check" eval '! fx_ai_icon "$bs"'
  printf '#!/bin/bash\necho "4242 %s/game/swtor.exe"\n' "$FX_AI_ROOT" >"$d/bin/ps"
  chmod 755 "$d/bin/ps"
  fx_ai_som rehook
  check "app-icon: rehook: left alone while the game runs ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ ! -e "$FX_AI_C/Resources" ] && [ ! -e "$som/.lock" ]'
  printf '#!/bin/bash\n' >"$d/bin/ps"
  SWTOR_ON_MAC_LSREGISTER="$d/lsregister" fx_ai_som rehook
  check "app-icon: rehook: makes it again with the icon and registers it once ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_ai_icon "$bs" && [ "$(cat "$d/registered")" = "-f $som/gamemode/SWTOR.app" ] && [ ! -e "$som/.lock" ]'
  SWTOR_ON_MAC_LSREGISTER="$d/lsregister" fx_ai_som rehook
  check "app-icon: rehook: a bundle with the icon is left as it is" eval '[ "$(wc -l <"$d/registered")" -eq 1 ]'
  fx_ai_old
  mv "$bs" "$d/bs.icns"
  fx_ai_som rehook
  check "app-icon: rehook: this app's icon when the official app has none, not registered in a sandbox ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_ai_icon "$own" && [ "$(grep -c "lsregister" "$log")" = 1 ]'
  fx_ai_old
  mv "$own" "$d/own.icns"
  fx_ai_som rehook
  check "app-icon: rehook: a failed copy keeps the old bundle and is only logged ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$FX_AI_C/MacOS/swtor.exe" "$som/engine/lib/wine/x86_64-unix/wine" && [ "$(ls -A "$som/gamemode")" = SWTOR.app ] && [ ! -e "$som/.lock" ] && grep -q "could not make the Game Mode bundle again" "$log"'
  chmod 000 "$som/gamemode"
  fx_ai_som rehook
  chmod 755 "$som/gamemode"
  check "app-icon: rehook: a cleanup that fails too neither stops it nor keeps the lock ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ ! -e "$som/.lock" ]'
  mv "$d/own.icns" "$own"
  mv "$d/bs.icns" "$bs"
  fx_ai_som rehook

  # The wrapper: SWTOR_APP_ICON and SWTOR_APP_NAME for the game only, whatever Game Mode and the renderer
  # (the loader differs from the bundle's: no Game Mode link in this Mac's own temporary folder)
  echo another >"$som/engine/lib/wine/x86_64-unix/wine"
  touch "$d/game/swtor.exe" "$d/game/swtor_RC2.exe"
  printf '#!/bin/bash\necho "${1##*/}|${SWTOR_APP_ICON-none}|${SWTOR_APP_NAME-none}" >%q\n' "$d/seen" >"$som/engine/bin/wine"
  printf '#!/bin/bash\ncase "$1" in --run-game) shift 3; exec "$@" ;; esac\nexit 0\n' >"$d/launcher/bin-real/hold-launcher"
  sed "s|@CONF@|$som/env|" "$res/wine-wrapper.sh" >"$d/launcher/bin/wine64-preloader"
  chmod 755 "$som/engine/bin/wine" "$d/launcher/bin-real/hold-launcher" "$d/launcher/bin/wine64-preloader"
  for gm in on off; do
    for dx in swtor.exe swtor_RC2.exe; do
      echo "gamemode=$gm" >"$som/settings.conf"
      fx_ai_lib write_env
      [ "$dx" = swtor.exe ] || printf 'SWTOR_DX12=1\nSWTOR_DX12_DRIVER=gptk\n' >>"$som/env"
      want="$dx|$FX_AI_C/Resources/app.icns|$name"
      check "app-icon: wrapper: $dx, Game Mode $gm: the bundle's icon and the game's name" test "$(fx_ai_start)" = "$want"
    done
  done
  fx_ai_old
  check "app-icon: wrapper: the official app's icon when the bundle has none" test "$(fx_ai_start)" = "swtor_RC2.exe|$bs|$name"
  rm "$bs"
  check "app-icon: wrapper: no SWTOR_APP_ICON without either" test "$(fx_ai_start)" = "swtor_RC2.exe|none|$name"

  for dx in reg.exe wineboot.exe; do
    check "app-icon: wrapper: $dx gets neither" test "$(fx_ai_start "$dx")" = "$dx|none|none"
  done
  sed "s|@CONF@|$som/env|; s/^unset SWTOR_METALFX_HOST .*/&; export SWTOR_APP_NAME='$name'/" "$res/wine-wrapper.sh" >"$d/launcher/bin/wine64-preloader"
  check "app-icon: control: a wrapper that names every Wine process fails that check" test "$(fx_ai_start reg.exe)" = "reg.exe|none|$name"

  check "app-icon: the Mac driver's icon and name, and the controls without their guards fail" "$decide"
}
