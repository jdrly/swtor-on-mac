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
# fx_ai_icon <icon file>: the bundle has that icon, and its Info.plist names it, the game and the
# new identifier
fx_ai_icon() {
  cmp -s "$1" "$FX_AI_C/Resources/app.icns" &&
    grep -qF '<key>CFBundleIconFile</key><string>app.icns</string>' "$FX_AI_C/Info.plist" &&
    grep -qF '<key>CFBundleDisplayName</key><string>Star Wars - The Old Republic</string>' "$FX_AI_C/Info.plist" &&
    grep -qF '<key>CFBundleIdentifier</key><string>cz.jandrly.swtoronmac.swtor</string>' "$FX_AI_C/Info.plist"
}
# fx_ai_old: the bundle as 0.1.17 made it, in place of the new one, named in env and by the
# wrapper's link; $FX_AI_D/env.want what env has to be after the repair
fx_ai_old() {
  rm -rf "$FX_AI_OLD"
  mv "${FX_AI_C%/Contents}" "$FX_AI_OLD"
  rm -rf "$FX_AI_OLD/Contents/Resources"
  sed '/CFBundleIconFile/d; /CFBundleDisplayName/d; s/swtoronmac\.swtor</swtoronmac.game</' "$FX_AI_OLD/Contents/Info.plist" >"$FX_AI_D/plist"
  cp "$FX_AI_D/plist" "$FX_AI_OLD/Contents/Info.plist"
  fx_ai_old_env
  mkdir -p "${FX_AI_LINK%/*}"
  ln -sf "$FX_AI_OLD/Contents/MacOS/swtor.exe" "$FX_AI_LINK"
}
fx_ai_old_env() {
  cp "$FX_AI_ENV" "$FX_AI_D/env.want"
  sed 's|/gamemode/Star Wars - The Old Republic\.app"|/gamemode/SWTOR.app"|' "$FX_AI_D/env.want" >"$FX_AI_ENV"
}
# fx_ai_old_kept: all of that is still there, and no new bundle
fx_ai_old_kept() {
  [ "$(ls -A "${FX_AI_OLD%/*}")" = SWTOR.app ] && grep -q '^SWTOR_GAMEMODE_APP=.*/gamemode/SWTOR\.app"$' "$FX_AI_ENV" &&
    [ -x "$FX_AI_OLD/Contents/MacOS/swtor.exe" ]
}
# fx_ai_moved: only the new bundle, env names it and is otherwise as it was, no link to the old one
fx_ai_moved() {
  [ "$(ls -A "${FX_AI_OLD%/*}")" = "Star Wars - The Old Republic.app" ] && cmp -s "$FX_AI_ENV" "$FX_AI_D/env.want" && [ ! -L "$FX_AI_LINK" ]
}
# fx_ai_start [program]: the game, or that program, started through the wrapper from an environment
# that has the variables already; prints "<program>|<SWTOR_APP_ICON>|<SWTOR_APP_NAME>|<SWTOR_APP_BUNDLE>|
# <SWTOR_APP_BUNDLE_ID>" (one line) as it got them
fx_ai_start() {
  rm -f "$FX_AI_D/seen"
  SWTOR_ON_MAC_ROOT="$FX_AI_ROOT" SWTOR_ON_MAC_MACOS_VERSION=26.4 SWTOR_APP_ICON=stale SWTOR_APP_NAME=stale \
    SWTOR_APP_BUNDLE=stale SWTOR_APP_BUNDLE_ID=stale \
    "$FX_AI_D/launcher/bin/wine64-preloader" "$FX_AI_D/launcher/bin/wine64" "${1:-$FX_AI_D/game/swtor.exe}" >/dev/null 2>&1
  cat "$FX_AI_D/seen"
}

fx_app_icon() {
  local d=$2 decide=$3 res="$1/Contents/Resources" som bs own log gm dx want name="Star Wars - The Old Republic"
  mkdir -p "$d/bin" "$d/res/d9mt" "$d/root" "$d/launcher/bin" "$d/launcher/bin-real" "$d/game"
  FX_AI_D=$d FX_AI_ROOT="$(cd "$d/root" && pwd -P)"
  som="$FX_AI_ROOT/home/Library/Application Support/SWTOR on Mac"
  FX_AI_C="$som/gamemode/Star Wars - The Old Republic.app/Contents" FX_AI_OLD="$som/gamemode/SWTOR.app" FX_AI_ENV="$som/env"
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
  chmod 755 "$som/engine/lib/wine/x86_64-unix/wine"
  printf '#!/bin/bash\necho "$*" >>%q\n' "$d/registered" >"$d/lsregister"
  chmod 755 "$d/lsregister"
  if [ "$(uname -s)" != Darwin ]; then   # (GNU cp has no -c, macOS's clone, and its stat another -f)
    printf '#!/bin/bash\n[ "$1" != -c ] || shift\nexec /bin/cp "$@"\n' >"$d/bin/cp"
    printf '#!/bin/bash\ncase "$2" in %%Fm) f=%%.9Y ;; %%i-%%z) f=%%i-%%s ;; *) exit 1 ;; esac\nexec /usr/bin/stat -c "$f" "$3"\n' >"$d/bin/stat"
    chmod 755 "$d/bin/cp" "$d/bin/stat"
  fi

  fx_ai_lib 'winetemp_link "$(engine_loader "$ENG")" wine'
  FX_AI_LINK=$(cat "$d/out.txt")
  check "app-icon: the wrapper's link would be in the sandbox" eval 'case "$FX_AI_LINK" in "$FX_AI_ROOT/usertmp/winetemp-"*/wine) ;; *) false ;; esac'

  # Install's bundle
  fx_ai_lib 'write_env; install_gamemode'
  check "app-icon: install: the bundle has the official app's icon, named in its Info.plist ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_ai_icon "$bs"'
  check "app-icon: install: a sandbox's bundle isn't registered with LaunchServices" \
    eval 'grep -q "^+ mv .*Republic.app$" "$d/lib.log" && ! grep -q lsregister "$d/lib.log"'
  SWTOR_ON_MAC_LSREGISTER="$d/lsregister" SWTOR_ON_MAC_DRY_RUN=1 fx_ai_lib install_gamemode
  check "app-icon: a dry run registers nothing ($FX_RC)" eval '[ "$FX_RC" = 0 ] && [ ! -e "$d/registered" ]'

  # The hook check on a bundle of 0.1.17 or older
  fx_ai_old
  check "app-icon: control: 0.1.17's bundle fails the icon check and the move's" eval '! fx_ai_icon "$bs" && ! fx_ai_moved && fx_ai_old_kept'
  fx_ai_lib write_env
  check "app-icon: a settings change before the repair keeps the old bundle in env ($FX_RC)" eval '[ "$FX_RC" = 0 ] && fx_ai_old_kept'
  printf '#!/bin/bash\necho "4242 %s/game/swtor.exe"\n' "$FX_AI_ROOT" >"$d/bin/ps"
  chmod 755 "$d/bin/ps"
  fx_ai_som rehook
  check "app-icon: rehook: left alone while the game runs ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_ai_old_kept && [ -L "$FX_AI_LINK" ] && [ ! -e "$som/.lock" ]'
  printf '#!/bin/bash\n' >"$d/bin/ps"
  SWTOR_ON_MAC_LSREGISTER="$d/lsregister" fx_ai_som rehook
  check "app-icon: rehook: makes the new one with the icon, registers it once and unregisters the old one ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_ai_icon "$bs" && [ "$(cat "$d/registered")" = "-f ${FX_AI_C%/Contents}
-u $FX_AI_OLD" ] && [ ! -e "$som/.lock" ]'
  check "app-icon: rehook: the old bundle and its link are gone, only that line of env changed" fx_ai_moved
  SWTOR_ON_MAC_LSREGISTER="$d/lsregister" fx_ai_som rehook
  check "app-icon: rehook: a bundle with the icon is left as it is" eval '[ "$(wc -l <"$d/registered")" -eq 2 ]'
  fx_ai_old_env
  SWTOR_ON_MAC_LSREGISTER="$d/lsregister" fx_ai_som rehook
  check "app-icon: rehook: env from before a failed Reinstall names the new bundle again, which stays ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_ai_moved && [ "$(wc -l <"$d/registered")" -eq 2 ]'
  rm -r "$FX_AI_C/Resources"
  fx_ai_som rehook
  check "app-icon: rehook: a new bundle that lost its icon gets it back ($FX_RC)" eval '[ "$FX_RC" = 0 ] && fx_ai_icon "$bs"'
  fx_ai_old
  printf '#!/bin/bash\nfor a; do :; done\ncase "$a" in */env) exit 1 ;; esac\nexec /bin/mv "$@"\n' >"$d/bin/mv"
  chmod 755 "$d/bin/mv"
  fx_ai_som rehook
  rm "$d/bin/mv"
  check "app-icon: rehook: the old bundle stays while env can't name the new one ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ -x "$FX_AI_OLD/Contents/MacOS/swtor.exe" ] && grep -q "/gamemode/SWTOR\.app\"" "$FX_AI_ENV" && [ ! -e "$som/.lock" ]'
  fx_ai_som rehook
  check "app-icon: rehook: the next check finishes that ($FX_RC)" eval '[ "$FX_RC" = 0 ] && fx_ai_icon "$bs" && fx_ai_moved'
  echo gamemode=off >"$som/settings.conf"
  fx_ai_lib write_env
  fx_ai_old
  fx_ai_som rehook
  check "app-icon: rehook: Game Mode stays off in env ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_ai_moved && grep -q "^#SWTOR_GAMEMODE_APP=.*Republic\.app\"" "$FX_AI_ENV"'
  rm "$som/settings.conf"
  fx_ai_lib write_env
  fx_ai_old
  mv "$bs" "$d/bs.icns"
  fx_ai_som rehook
  check "app-icon: rehook: this app's icon when the official app has none, not registered in a sandbox ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_ai_icon "$own" && [ "$(grep -c "lsregister" "$log")" = 2 ]'
  fx_ai_old
  mv "$own" "$d/own.icns"
  fx_ai_som rehook
  check "app-icon: rehook: a failed copy keeps the old bundle and is only logged ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_ai_old_kept && cmp -s "$FX_AI_OLD/Contents/MacOS/swtor.exe" "$som/engine/lib/wine/x86_64-unix/wine" && [ ! -e "$som/.lock" ] && grep -q "could not make the Game Mode bundle again" "$log"'
  chmod 000 "$som/gamemode"
  fx_ai_som rehook
  chmod 755 "$som/gamemode"
  check "app-icon: rehook: a cleanup that fails too neither stops it nor keeps the lock ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ ! -e "$som/.lock" ]'
  mv "$d/own.icns" "$own"
  mv "$d/bs.icns" "$bs"
  fx_ai_som rehook

  # The wrapper: SWTOR_APP_ICON, _NAME, _BUNDLE and _BUNDLE_ID for the game only, whatever Game Mode and the renderer
  # (the loader differs from the bundle's: no Game Mode link in this Mac's own temporary folder)
  echo another >"$som/engine/lib/wine/x86_64-unix/wine"
  touch "$d/game/swtor.exe" "$d/game/swtor_RC2.exe"
  printf '#!/bin/bash\necho "${1##*/}|${SWTOR_APP_ICON-none}|${SWTOR_APP_NAME-none}|${SWTOR_APP_BUNDLE-none}|${SWTOR_APP_BUNDLE_ID-none}" >%q\n' "$d/seen" >"$som/engine/bin/wine"
  printf '#!/bin/bash\ncase "$1" in --run-game) shift 3; exec "$@" ;; esac\nexit 0\n' >"$d/launcher/bin-real/hold-launcher"
  sed "s|@CONF@|$som/env|" "$res/wine-wrapper.sh" >"$d/launcher/bin/wine64-preloader"
  chmod 755 "$som/engine/bin/wine" "$d/launcher/bin-real/hold-launcher" "$d/launcher/bin/wine64-preloader"
  for gm in on off; do
    for dx in swtor.exe swtor_RC2.exe; do
      echo "gamemode=$gm" >"$som/settings.conf"
      fx_ai_lib write_env
      [ "$dx" = swtor.exe ] || printf 'SWTOR_DX12=1\nSWTOR_DX12_DRIVER=gptk\n' >>"$som/env"
      want="$dx|$FX_AI_C/Resources/app.icns|$name|${FX_AI_C%/Contents}|cz.jandrly.swtoronmac.swtor"
      check "app-icon: wrapper: $dx, Game Mode $gm: the bundle, its icon and the game's name" test "$(fx_ai_start)" = "$want"
    done
  done
  fx_ai_old
  check "app-icon: wrapper: the official app's icon and no bundle without the new one" test "$(fx_ai_start)" = "swtor_RC2.exe|$bs|$name|none|none"
  rm "$bs"
  check "app-icon: wrapper: no SWTOR_APP_ICON without either" test "$(fx_ai_start)" = "swtor_RC2.exe|none|$name|none|none"

  for dx in reg.exe wineboot.exe; do
    check "app-icon: wrapper: $dx gets none of them" test "$(fx_ai_start "$dx")" = "$dx|none|none|none|none"
  done
  sed "s|@CONF@|$som/env|; s/^unset SWTOR_METALFX_HOST .*/&; export SWTOR_APP_NAME='$name'/" "$res/wine-wrapper.sh" >"$d/launcher/bin/wine64-preloader"
  check "app-icon: control: a wrapper that names every Wine process fails that check" test "$(fx_ai_start reg.exe)" = "reg.exe|none|$name|none|none"

  check "app-icon: the Mac driver's icon and name, and the controls without their guards fail" "$decide"
}
