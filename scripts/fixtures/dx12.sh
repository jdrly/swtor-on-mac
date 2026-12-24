# shellcheck shell=bash
# DirectX 12 (experimental, macOS 26.4+) on a planted install: the app's som.sh as a
# development and as a release build (a copy with its app.properties) writes settings.conf, env
# and the prefix's user.reg, and the app's wrapper, reading that env, starts a stand-in engine
# whose bin/wine records the command and the environment it got. Also covers the macOS 26.4
# floor (26.3 refuses and falls back to DirectX 9; 26.4 and 27.0 work) and engine-update
# preservation of the dxgi/dxmt and dxgi/gptk trees. No Wine, no game, no official app.
# Fixture groups dx12 and dx12-app (scripts/test-fixtures.sh) and scripts/test-sandbox.sh's section 17.
# Sourced; check and its counters come from lib.sh.

# fx_dx12_res <dev|release>: the app's som.sh and the files it reads, with an app.properties of
# that channel, in $FX_DX12_D/<channel> (som.sh takes its Resources from its own folder)
fx_dx12_res() {
  local r="$FX_DX12_D/$1" res="$FX_DX12_APP/Contents/Resources"
  mkdir -p "$r/d9mt"
  cp "$res/som.sh" "$res/dxvk.conf" "$res/wine-wrapper.sh" "$r/"
  cp "$res/d9mt/VERSION" "$r/d9mt/"
  [ ! -d "$res/mullion" ] || cp -R "$res/mullion" "$r/"
  chmod 755 "$r/som.sh"
  printf 'version=0.0.0-fx.1\nchannel=%s\n' "$1" >"$r/app.properties"
}
# fx_dx12_som <dev|release> <som.sh arguments>: that build's som.sh on the planted install;
# FX_RC its exit status, $FX_DX12_D/out.txt what it printed
fx_dx12_som() {
  local c=$1; shift
  FX_RC=0
  SWTOR_ON_MAC_ROOT="$FX_DX12_D/root" "$FX_DX12_D/$c/som.sh" "$@" >"$FX_DX12_D/out.txt" 2>&1 || FX_RC=$?
}
# fx_dx12_reg <key under AppDefaults, as in user.reg> <value line>: the value is set there
fx_dx12_reg() {
  K="[Software\\\\Wine\\\\AppDefaults\\\\$1]" V="$2" awk 'BEGIN { k = ENVIRON["K"]; v = ENVIRON["V"] }
    index($0, "[") == 1 { inkey = (substr($0, 1, length(k)) == k && substr($0, length(k) + 1, 1) == " ") }
    inkey && $0 == v { found = 1 }
    END { exit !found }' "$FX_DX12_SOM/prefix/user.reg"
}
# fx_dx12_env <variable>: its value as the wrapper gets it from the planted env, or <unset>
fx_dx12_env() { ( set -a; . "$FX_DX12_SOM/env"; set +a; eval "printf '%s' \"\${$1-<unset>}\"" ); }
# fx_dx12_game <path to swtor.exe as the launcher gives it>: a game start through the wrapper
# (the launcher's command: Broadsword's bin/wine64, the game, its arguments with the account)
fx_dx12_game() {
  rm -f "$FX_DX12_W/args" "$FX_DX12_W/seen"
  "$FX_DX12_W/bin/wine64-preloader" "$FX_DX12_W/bin/wine64" "$1" -set username TESTACCOUNT -set password SECRETTOKEN \
    -set lang en-us @swtor_dual.icb >/dev/null 2>&1
}
# fx_dx12_seen <variable>: its value in the stand-in engine's last start, or <unset>
fx_dx12_seen() { sed -n "s/^$1=//p" "$FX_DX12_W/seen"; }

# fx_dx12 <app> <folder>
fx_dx12() {
  local d=$2 sha win unix logs
  FX_DX12_APP=$1 FX_DX12_D=$2
  FX_DX12_SOM="$d/root/home/Library/Application Support/SWTOR on Mac"
  FX_DX12_W="$d/launcher"
  logs="$d/root/home/Library/Logs/SWTOR on Mac"
  fx_dx12_res dev
  fx_dx12_res release
  # the planted install: its manifest, an engine som.sh takes for its own (.som-source) with a
  # stand-in bin/wine, and a prefix with swtor.exe's values in user.reg and the game in C:
  sha=$(sed -n 's/^ENGINE_SHA256=//p' "$d/dev/som.sh")
  mkdir -p "$FX_DX12_SOM/engine/bin" "$FX_DX12_SOM/prefix/dosdevices" "$FX_DX12_SOM/prefix/drive_c/swtor/retailclient" \
    "$d/unix/retailclient" "$FX_DX12_W/bin" "$FX_DX12_W/bin-real"
  echo '{"version": "0.0.0-fx.1", "settings_sets": "yes"}' >"$FX_DX12_SOM/install-manifest.json"
  echo "$sha" >"$FX_DX12_SOM/engine/.som-source"
  ln -s ../drive_c "$FX_DX12_SOM/prefix/dosdevices/c:"
  touch "$FX_DX12_SOM/prefix/drive_c/swtor/retailclient/swtor.exe" "$FX_DX12_SOM/prefix/drive_c/swtor/retailclient/swtor_RC2.exe" \
    "$d/unix/retailclient/swtor.exe" "$d/unix/retailclient/swtor_RC2.exe"
  cat >"$FX_DX12_SOM/prefix/user.reg" <<'REG'
WINE REGISTRY Version 2
;; All keys relative to \\User\\S-1-5-21-0-0-0-1000

#arch=win64

[Software\\Wine\\AppDefaults\\swtor.exe\\DllOverrides] 1763000000
#time=1dc54a1b2c3d4e5
"d3d9"="native,builtin"

[Software\\Wine\\AppDefaults\\swtor.exe\\Mac Driver] 1763000000
#time=1dc54a1b2c3d4e5
"NativeFullscreen"="n"
"PhysicalKeyboard"="n"
"RawMouseGameControllerScale"="1"
"RawMouseWhenCursorHidden"="y"
"ThreadCpuStats"="y"

[Software\\Wine\\AppDefaults\\swtor.exe\\X11 Driver] 1763000000
#time=1dc54a1b2c3d4e5
"GrabPointer"="n"

[Software\\Wine\\Mac Driver] 1763000000
#time=1dc54a1b2c3d4e5
"RetinaMode"="y"
REG
  cat >"$FX_DX12_SOM/engine/bin/wine" <<STUB
#!/bin/bash
printf '%s\n' "\$@" >"$FX_DX12_W/args"
printf 'WINEDLLOVERRIDES=%s\nD3DM_MTL4=%s\nMULLION_D3D12_METAL4=%s\nMULLION_LOG_PATH=%s\nMULLION_DIAG_PATH=%s\nCX_APPLEGPTK_LIBD3DSHARED_PATH=%s\n' "\${WINEDLLOVERRIDES-<unset>}" "\${D3DM_MTL4-<unset>}" \
  "\${MULLION_D3D12_METAL4-<unset>}" "\${MULLION_LOG_PATH-<unset>}" "\${MULLION_DIAG_PATH-<unset>}" "\${CX_APPLEGPTK_LIBD3DSHARED_PATH-<unset>}" >"$FX_DX12_W/seen"
printf 'MULLION_SESSION_HEADER=%s\nMULLION_STATS=%s\nMULLION_MEMSTATS=%s\nMULLION_CONFIG=%s\nMULLION_TRACE_DIR=%s\n' "\${MULLION_SESSION_HEADER-<unset>}" "\${MULLION_STATS-<unset>}" "\${MULLION_MEMSTATS-<unset>}" "\${MULLION_CONFIG-<unset>}" "\${MULLION_TRACE_DIR-<unset>}" >>"$FX_DX12_W/seen"
printf 'MULLION_SYNC_INTERVAL=%s\nMULLION_FPS_CAP=%s\nMULLION_PACE=%s\nMULLION_DISPLAY_SYNC=%s\nMULLION_LOG_LEVEL=%s\nMTL_HUD_ENABLED=%s\n' "\${MULLION_SYNC_INTERVAL-<unset>}" "\${MULLION_FPS_CAP-<unset>}" \
  "\${MULLION_PACE-<unset>}" "\${MULLION_DISPLAY_SYNC-<unset>}" "\${MULLION_LOG_LEVEL-<unset>}" "\${MTL_HUD_ENABLED-<unset>}" >>"$FX_DX12_W/seen"
STUB
  # (hold-launcher's stand-in: no Wine session to start; --run-game <log> <lang> <wine> <args>)
  printf '#!/bin/bash\ncase "$1" in --run-game) shift 3; exec "$@" ;; esac\nexit 0\n' >"$FX_DX12_W/bin-real/hold-launcher"
  chmod 755 "$FX_DX12_SOM/engine/bin/wine" "$FX_DX12_W/bin-real/hold-launcher"
  sed "s|@CONF@|$FX_DX12_SOM/env|" "$d/dev/wine-wrapper.sh" >"$FX_DX12_W/bin/wine64-preloader"
  chmod 755 "$FX_DX12_W/bin/wine64-preloader"
  win='C:\swtor\retailclient\swtor.exe' unix="$d/unix/retailclient/swtor.exe"

  # Off (the default): env and user.reg as without the setting, the game's command unchanged
  fx_dx12_som dev set hud off
  check "dx12: development build, DirectX 12 off by default, driver mullion-mtl3 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -qx dx12=off "$FX_DX12_SOM/settings.conf" && grep -qx dx12driver=mullion-mtl3 "$FX_DX12_SOM/settings.conf"'
  # (the checks below are D3DMetal's, from the engine; Mullion's are in dx12-mullion.sh)
  fx_dx12_som dev set dx12driver gptk
  # (the DirectX 9 set: d9mt's 60 fps cap and the Metal HUD, which a fallback to swtor.exe keeps)
  fx_dx12_som dev set fpslimit 60
  fx_dx12_som dev set hud on
  check "dx12: off: no swtor-dx12 rule, no SWTOR_DX12 lines in env" \
    eval '! grep -q -e swtor-dx12 -e SWTOR_DX12 "$FX_DX12_SOM/env"'
  cp "$FX_DX12_SOM/env" "$d/env.off"; cp "$FX_DX12_SOM/prefix/user.reg" "$d/user.reg.off"
  fx_dx12_game "$win"; cp "$FX_DX12_W/args" "$d/args.off"
  check "dx12: off: the game's command as the launcher gave it, d9mt's d3d9=n,b ($(fx_dx12_seen WINEDLLOVERRIDES))" \
    eval '[ "$(sed -n 1p "$d/args.off")" = "$win" ] && [ "$(sed -n 2p "$d/args.off")" = -set ] && [ "$(fx_dx12_seen WINEDLLOVERRIDES)" = d3d9=n,b ]'
  check "dx12: off: no DirectX 12 line in wine.log" eval '[ -s "$logs/wine.log" ] && ! grep -q "DirectX 12" "$logs/wine.log"'

  # On: the rule and the wrapper's switch in env, swtor_RC2.exe's values in user.reg
  fx_dx12_som dev set dx12 on
  check "dx12: set dx12 on ($FX_RC)" eval '[ "$FX_RC" = 0 ] && grep -qx dx12=on "$FX_DX12_SOM/settings.conf"'
  check "dx12: on: compatdb's swtor-dx12 rule gives swtor_RC2.exe D3DMetal's tree, after the exe=* rule" \
    eval '[ "$(fx_dx12_env WINE_COMPATDB)" = "$(printf "v=5\nname=swtor-on-mac;exe=*;dxgi=wined3d\nname=swtor-dx12;exe=swtor_RC2.exe;dxgi=gptk")" ]'
  check "dx12: on: SWTOR_DX12=1 and SWTOR_DX12_DRIVER=gptk for the wrapper" \
    eval '[ "$(fx_dx12_env SWTOR_DX12)/$(fx_dx12_env SWTOR_DX12_DRIVER)" = 1/gptk ]'
  # (swtor_RC2.exe gets the DirectX 12 set's: raw mouse-look and the other DX9-only settings
  # off; swtor.exe keeps the DirectX 9 set's; fixture group settings-sets checks the sets)
  check "dx12: on: swtor_RC2.exe gets the DirectX 12 set's Mac driver values (its DX9-only ones off) and GrabPointer" \
    eval 'fx_dx12_reg "swtor_RC2.exe\\\\Mac Driver" "\"NativeFullscreen\"=\"n\"" && fx_dx12_reg "swtor_RC2.exe\\\\Mac Driver" "\"PhysicalKeyboard\"=\"n\"" && fx_dx12_reg "swtor_RC2.exe\\\\Mac Driver" "\"RawMouseWhenCursorHidden\"=\"n\"" && fx_dx12_reg "swtor_RC2.exe\\\\Mac Driver" "\"RawMouseGameControllerScale\"=\"1\"" && fx_dx12_reg "swtor_RC2.exe\\\\Mac Driver" "\"ThreadCpuStats\"=\"y\"" && fx_dx12_reg "swtor_RC2.exe\\\\X11 Driver" "\"GrabPointer\"=\"n\"" && fx_dx12_reg "swtor.exe\\\\Mac Driver" "\"RawMouseWhenCursorHidden\"=\"y\""'
  check "dx12: on: swtor_RC2.exe gets Wine's builtin d3d9, swtor.exe keeps d9mt's native,builtin" \
    eval 'fx_dx12_reg "swtor_RC2.exe\\\\DllOverrides" "\"d3d9\"=\"builtin\"" && fx_dx12_reg "swtor.exe\\\\DllOverrides" "\"d3d9\"=\"native,builtin\""'

  # The wrapper with DirectX 12 on: swtor_RC2.exe, every other argument as it was
  fx_dx12_game "$win"
  check "dx12: on: the game's command with C:\\...\\swtor_RC2.exe, every other argument unchanged" \
    eval '[ "$(sed -n 1p "$FX_DX12_W/args")" = "C:\\swtor\\retailclient\\swtor_RC2.exe" ] && [ "$(sed 1d "$FX_DX12_W/args")" = "$(sed 1d "$d/args.off")" ]'
  check "dx12: on: Wine's builtin d3d9 for it (d3d9=b), no Metal 3 switch ($(fx_dx12_seen WINEDLLOVERRIDES), $(fx_dx12_seen D3DM_MTL4))" \
    eval '[ "$(fx_dx12_seen WINEDLLOVERRIDES)/$(fx_dx12_seen D3DM_MTL4)" = "d3d9=b/<unset>" ]'
  check "dx12: on: wine.log names the client, the driver, its tree and the engine's D3DMetal (no Info.plist planted: unknown)" \
    grep -qx "SWTOR on Mac DirectX 12: swtor_RC2.exe, driver gptk (dxgi=gptk), D3DMetal unknown (the engine's)" "$logs/wine.log"
  check "dx12: on: effective-env.txt has the game's d3d9=b" grep -qx WINEDLLOVERRIDES=d3d9=b "$logs/effective-env.txt"
  # (the DirectX 12 set's HUD: off, as the DirectX 9 set had it at the file's first write; the
  # DirectX 9 set's hud=on since is its own)
  check "dx12: on: wine.log names the DirectX 12 set, no d9mt frame rate limit (a DirectX 9 setting), the DirectX 12 set's HUD (off)" \
    eval 'grep -qx "SWTOR on Mac settings set: DirectX 12'"'"'s" "$logs/wine.log" && ! grep -q "SWTOR on Mac frame rate limit" "$logs/wine.log" && [ "$(fx_dx12_seen MTL_HUD_ENABLED)" = "<unset>" ]'
  fx_dx12_som dev set hud on
  fx_dx12_game "$win"
  check "dx12: on, the DirectX 12 set's HUD on: swtor_RC2.exe gets it, both sets keep their own lines ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_dx12_seen MTL_HUD_ENABLED)" = 1 ] && grep -qx hud=on "$FX_DX12_SOM/settings.conf" && grep -qx dx12.hud=on "$FX_DX12_SOM/settings.conf"'
  fx_dx12_som dev set hud off
  fx_dx12_game "$unix"
  check "dx12: on: a Unix path to swtor.exe works the same" \
    eval '[ "$(sed -n 1p "$FX_DX12_W/args")" = "$d/unix/retailclient/swtor_RC2.exe" ] && [ "$(fx_dx12_seen WINEDLLOVERRIDES)" = d3d9=b ]'
  rm -f "$FX_DX12_W/args"
  "$FX_DX12_W/bin/wine64-preloader" "$FX_DX12_W/bin/wine64" 'C:\windows\system32\reg.exe' query 'HKCU\Software' >/dev/null 2>&1
  check "dx12: on: another Wine start is left alone (its command, d3d9=n,b, no Metal 3 switch)" \
    eval '[ "$(sed -n 1p "$FX_DX12_W/args")" = "C:\\windows\\system32\\reg.exe" ] && [ "$(fx_dx12_seen WINEDLLOVERRIDES)/$(fx_dx12_seen D3DM_MTL4)" = "d3d9=n,b/<unset>" ]'

  # D3DMetal on Metal 3
  fx_dx12_som dev set dx12driver gptk-mtl3
  fx_dx12_game "$win"
  check "dx12: driver gptk-mtl3: D3DM_MTL4=0 for the game, the same tree, named in wine.log ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_dx12_seen D3DM_MTL4)" = 0 ] && grep -qx "SWTOR on Mac DirectX 12: swtor_RC2.exe, driver gptk-mtl3 (dxgi=gptk), D3DM_MTL4=0, D3DMetal unknown (the engine'"'"'s)" "$logs/wine.log"'
  fx_dx12_som dev set dx12driver vulkan
  check "dx12: an unknown driver is refused, the setting kept ($FX_RC)" eval '[ "$FX_RC" = 2 ] && grep -qx dx12driver=gptk-mtl3 "$FX_DX12_SOM/settings.conf"'
  fx_dx12_som dev set dx12driver gptk

  # D3DMetal imported by som.sh dx12-gptk (its record planted; the import itself is fixture group
  # dx12-gptk's): the game's ntdll gets the import's libd3dshared, nothing else does
  mkdir -p "$FX_DX12_SOM/engine/lib/external/gptk-import"
  printf 'version=4.0b3\nimage=Evaluation environment for Windows games 4.0 beta 3\nadded=d3d12core\n' >"$FX_DX12_SOM/engine/lib/external/gptk-import/IMPORTED"
  fx_dx12_som dev set dx12driver gptk
  fx_dx12_game "$win"
  check "dx12: imported D3DMetal: the game gets CX_APPLEGPTK_LIBD3DSHARED_PATH to the import's libd3dshared, wine.log names its version ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_dx12_seen CX_APPLEGPTK_LIBD3DSHARED_PATH)" = "$FX_DX12_SOM/engine/lib/external/gptk-import/libd3dshared.dylib" ] && grep -qx "SWTOR on Mac DirectX 12: swtor_RC2.exe, driver gptk (dxgi=gptk), D3DMetal 4.0b3 (imported: Evaluation environment for Windows games 4.0 beta 3)" "$logs/wine.log"'
  "$FX_DX12_W/bin/wine64-preloader" "$FX_DX12_W/bin/wine64" 'C:\windows\system32\reg.exe' query 'HKCU\Software' >/dev/null 2>&1
  check "dx12: imported D3DMetal: another Wine start keeps lib/external's libd3dshared (no CX_APPLEGPTK_LIBD3DSHARED_PATH)" \
    test "$(fx_dx12_seen CX_APPLEGPTK_LIBD3DSHARED_PATH)" = "<unset>"
  mv "$FX_DX12_SOM/prefix/drive_c/swtor/retailclient/swtor_RC2.exe" "$d/swtor_RC2.exe"
  fx_dx12_game "$win"
  check "dx12: imported D3DMetal, no swtor_RC2.exe: swtor.exe keeps lib/external's libd3dshared too" \
    eval 'cmp -s "$FX_DX12_W/args" "$d/args.off" && [ "$(fx_dx12_seen CX_APPLEGPTK_LIBD3DSHARED_PATH)" = "<unset>" ]'
  mv "$d/swtor_RC2.exe" "$FX_DX12_SOM/prefix/drive_c/swtor/retailclient/swtor_RC2.exe"
  rm -rf "$FX_DX12_SOM/engine/lib/external/gptk-import"
  fx_dx12_som dev set dx12driver gptk
  check "dx12: without an import: no SWTOR_DX12_LIBD3DSHARED in env ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_dx12_env SWTOR_DX12_LIBD3DSHARED)" = "<unset>" ]'
  # DirectX 12's game window fitted to its screen (fx_dx12_fit, below)
  fx_dx12_fit "$d"

  # No swtor_RC2.exe next to swtor.exe: swtor.exe as always, and said so
  rm "$FX_DX12_SOM/prefix/drive_c/swtor/retailclient/swtor_RC2.exe"
  fx_dx12_game "$win"
  check "dx12: no swtor_RC2.exe: swtor.exe's command byte for byte, d3d9=n,b" \
    eval 'cmp -s "$FX_DX12_W/args" "$d/args.off" && [ "$(fx_dx12_seen WINEDLLOVERRIDES)" = d3d9=n,b ]'
  check "dx12: no swtor_RC2.exe: swtor.exe with the DirectX 9 set (its 60 fps cap and HUD), wine.log says it fell back" \
    eval 'grep -qx "SWTOR on Mac settings set: DirectX 9'"'"'s (DirectX 12 is on, but swtor.exe runs: fell back)" "$logs/wine.log" && grep -qx "SWTOR on Mac frame rate limit: 60 fps" "$logs/wine.log" && [ "$(fx_dx12_seen MTL_HUD_ENABLED)" = 1 ]'
  check "dx12: no swtor_RC2.exe: said in wine.log and hold.log" \
    eval 'grep -qx "SWTOR on Mac DirectX 12: swtor_RC2.exe not found next to swtor.exe: starting swtor.exe" "$logs/wine.log" && grep -q "DirectX 12: swtor_RC2.exe not found next to swtor.exe: starting swtor.exe$" "$logs/hold.log"'
  touch "$FX_DX12_SOM/prefix/drive_c/swtor/retailclient/swtor_RC2.exe"
  check "dx12: no account, token or folder of the game in the logs" \
    eval '! grep -rq -e TESTACCOUNT -e SECRETTOKEN -e retailclient "$logs"'

  # Off again: env and user.reg as before it was on
  fx_dx12_som dev set dx12 off
  check "dx12: set dx12 off: env byte for byte as before it was on ($FX_RC)" eval '[ "$FX_RC" = 0 ] && cmp -s "$d/env.off" "$FX_DX12_SOM/env"'
  check "dx12: set dx12 off: user.reg byte for byte as before (swtor_RC2.exe's keys gone)" cmp -s "$d/user.reg.off" "$FX_DX12_SOM/prefix/user.reg"
  fx_dx12_game "$win"
  check "dx12: off again: swtor.exe's command byte for byte" cmp -s "$FX_DX12_W/args" "$d/args.off"

  # Release build on macOS 26.4+: DirectX 12 works in release builds too (off by default, experimental),
  # locked to Mullion (Metal 3) with no driver selection, even when settings.conf carries over another
  # driver from a development build (settings.conf currently has dx12driver=gptk).
  local rel_mfiles rel_f rel_mid rel_t="$FX_DX12_SOM/engine/lib/wine/dxgi/dxmt"
  rel_mfiles=$(sed -n '/^MULLION_FILES="/,/"$/p' "$d/release/som.sh" | tr -d '"' | sed 's/^MULLION_FILES=//')
  rm -rf "$d/release/mullion"
  mkdir -p "$d/release/mullion/x86_64-windows" "$d/release/mullion/x86_64-unix" "$rel_t/x86_64-windows" "$rel_t/x86_64-unix" \
    "$FX_DX12_SOM/prefix/drive_c/windows/system32"
  for rel_f in $rel_mfiles; do
    echo "stand-in $rel_f" >"$d/release/mullion/$rel_f"
    cp "$d/release/mullion/$rel_f" "$rel_t/$rel_f"
  done
  printf 'v0.5-alpha.3-1-g1111111\ncommit: %s\ncodegen: airconv 103\n' "$(sed -n 's/^MULLION_COMMIT=//p' "$d/release/som.sh")" >"$d/release/mullion/VERSION"
  rel_mid="bundle-$(for rel_f in VERSION $rel_mfiles; do printf '%s  %s\n' "$(shasum -a 256 "$d/release/mullion/$rel_f" | cut -d' ' -f1)" "$rel_f"; done | shasum -a 256 | cut -d' ' -f1)"
  printf '%s\nv0.5-alpha.3-1-g1111111, codegen airconv 103\n' "$rel_mid" >"$rel_t/.mullion"
  cp "$d/release/mullion/x86_64-windows/d3d12core.dll" "$FX_DX12_SOM/prefix/drive_c/windows/system32/d3d12core.dll"
  SWTOR_ON_MAC_MACOS_VERSION=26.4 fx_dx12_som release set dx12driver gptk
  check "dx12: release build refuses set dx12driver ($FX_RC)" \
    eval '[ "$FX_RC" = 1 ] && grep -q "^@error DirectX 12 Driver selection is in development builds only; releases use Mullion (Metal 3)" "$d/out.txt"'
  SWTOR_ON_MAC_MACOS_VERSION=26.4 fx_dx12_som release set dx12driver mullion
  check "dx12: release build refuses set dx12driver mullion ($FX_RC)" \
    eval '[ "$FX_RC" = 1 ] && grep -q "^@error DirectX 12 Driver selection is in development builds only; releases use Mullion (Metal 3)" "$d/out.txt"'
  SWTOR_ON_MAC_MACOS_VERSION=26.4 fx_dx12_som release settings
  check "dx12: release build reports effective dx12driver=mullion-mtl3 even with carried-over dx12driver=gptk ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -qx dx12driver=mullion-mtl3 "$d/out.txt" && grep -qx dx12driver=gptk "$FX_DX12_SOM/settings.conf"'
  SWTOR_ON_MAC_MACOS_VERSION=26.4 fx_dx12_som release set dx12 on
  check "dx12: release build on macOS 26.4 with carried-over dx12driver=gptk: set dx12 on forces mullion-mtl3 and dxgi=dxmt ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -qx dx12=on "$FX_DX12_SOM/settings.conf" && [ "$(fx_dx12_env SWTOR_DX12)/$(fx_dx12_env SWTOR_DX12_DRIVER)" = 1/mullion-mtl3 ] && fx_dx12_env WINE_COMPATDB | piped -x "name=swtor-dx12;exe=swtor_RC2.exe;dxgi=dxmt"'
  SWTOR_ON_MAC_MACOS_VERSION=26.4 fx_dx12_game "$win"
  check "dx12: release build on macOS 26.4: starts swtor_RC2.exe with d3d9=b and MULLION_D3D12_METAL4=0" \
    eval '[ "$(sed -n 1p "$FX_DX12_W/args")" = "C:\\swtor\\retailclient\\swtor_RC2.exe" ] && [ "$(fx_dx12_seen WINEDLLOVERRIDES)/$(fx_dx12_seen MULLION_D3D12_METAL4)/$(fx_dx12_seen D3DM_MTL4)" = "d3d9=b/0/<unset>" ] && grep -q "^SWTOR on Mac DirectX 12: swtor_RC2.exe, driver mullion-mtl3 (dxgi=dxmt), MULLION_D3D12_METAL4=0," "$logs/wine.log"'
  # Carried-over dx12driver=mullion on release: also forced to mullion-mtl3 (MULLION_D3D12_METAL4=0) and dx12fps applies
  fx_dx12_som dev set dx12driver mullion
  SWTOR_ON_MAC_MACOS_VERSION=26.4 fx_dx12_som release set dx12fps 45
  SWTOR_ON_MAC_MACOS_VERSION=26.4 fx_dx12_game "$win"
  check "dx12: release build with carried-over dx12driver=mullion: forces mullion-mtl3, MULLION_D3D12_METAL4=0, and applies dx12fps ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_dx12_env SWTOR_DX12_DRIVER)" = mullion-mtl3 ] && [ "$(fx_dx12_seen MULLION_D3D12_METAL4)/$(fx_dx12_seen MULLION_CONFIG)" = "0/d3d12.preferredMaxFrameRate=45" ]'
  SWTOR_ON_MAC_MACOS_VERSION=26.4 fx_dx12_som release set dx12fps off
  SWTOR_ON_MAC_MACOS_VERSION=27.0 fx_dx12_som release status
  check "dx12: macOS 27.0: status reports dx12_supported=yes ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -qx dx12_supported=yes "$d/out.txt" && grep -qx macos=27.0 "$d/out.txt"'
  SWTOR_ON_MAC_MACOS_VERSION=26.4 fx_dx12_som release settings
  check "dx12: macOS 26.4: settings reports dx12_supported=yes, settings_set=dx12, dx12driver=mullion-mtl3 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -qx dx12_supported=yes "$d/out.txt" && grep -qx settings_set=dx12 "$d/out.txt" && grep -qx dx12driver=mullion-mtl3 "$d/out.txt"'
  SWTOR_ON_MAC_MACOS_VERSION=26.4 fx_dx12_som release set dx12 off
  rm -rf "$rel_t"
  fx_dx12_som dev set dx12driver gptk
  # (a change of swtor.exe's values moves them in user.reg: after the byte-for-byte checks)
  fx_dx12_som dev set mousespeed 1.5
  fx_dx12_som dev set dx12 on
  check "dx12: Mouse-Look Speed 1.5 in the DirectX 9 set: swtor.exe gets it, swtor_RC2.exe the DirectX 12 set's 1 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -qx mousespeed=1.5 "$FX_DX12_SOM/settings.conf" && fx_dx12_reg "swtor.exe\\\\Mac Driver" "\"RawMouseGameControllerScale\"=\"1.5\"" && fx_dx12_reg "swtor_RC2.exe\\\\Mac Driver" "\"RawMouseGameControllerScale\"=\"1\""'

  # macOS 26.4 floor: below 26.4 (e.g. 26.3), DirectX 12 is unsupported and carried-over dx12=on
  # falls back cleanly to DirectX 9 (swtor.exe + DX9 settings set)
  SWTOR_ON_MAC_MACOS_VERSION=26.3 fx_dx12_som release status
  check "dx12 floor: macOS 26.3: status reports dx12_supported=no, macos=26.3 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -qx dx12_supported=no "$d/out.txt" && grep -qx macos=26.3 "$d/out.txt"'
  SWTOR_ON_MAC_MACOS_VERSION=26.3 fx_dx12_som release settings
  check "dx12 floor: macOS 26.3 with carried-over dx12=on: settings reports dx12_supported=no and settings_set=dx9 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -qx dx12_supported=no "$d/out.txt" && grep -qx settings_set=dx9 "$d/out.txt"'
  SWTOR_ON_MAC_MACOS_VERSION=26.3 fx_dx12_som release set dx12 on
  check "dx12 floor: macOS 26.3: set dx12 refused naming macOS 26.4 ($FX_RC)" \
    eval '[ "$FX_RC" = 1 ] && grep -q "^@error DirectX 12 requires macOS 26.4 or later" "$d/out.txt"'
  SWTOR_ON_MAC_MACOS_VERSION=26.3 fx_dx12_som dev set dx12driver gptk
  check "dx12 floor: macOS 26.3: dev set dx12driver refused naming macOS 26.4 ($FX_RC)" \
    eval '[ "$FX_RC" = 1 ] && grep -q "^@error DirectX 12 requires macOS 26.4 or later" "$d/out.txt"'
  SWTOR_ON_MAC_MACOS_VERSION=26.3 fx_dx12_som release set dx12driver gptk
  check "dx12 floor: macOS 26.3: release set dx12driver refused as development-only ($FX_RC)" \
    eval '[ "$FX_RC" = 1 ] && grep -q "^@error DirectX 12 Driver selection is in development builds only; releases use Mullion (Metal 3)" "$d/out.txt"'
  SWTOR_ON_MAC_MACOS_VERSION=26.3 fx_dx12_som release set dx12fps 45
  check "dx12 floor: macOS 26.3: set dx12fps refused naming macOS 26.4 ($FX_RC)" \
    eval '[ "$FX_RC" = 1 ] && grep -q "^@error DirectX 12 requires macOS 26.4 or later" "$d/out.txt"'
  SWTOR_ON_MAC_MACOS_VERSION=26.3 fx_dx12_som release set dx12fit off
  check "dx12 floor: macOS 26.3: set dx12fit refused naming macOS 26.4 ($FX_RC)" \
    eval '[ "$FX_RC" = 1 ] && grep -q "^@error DirectX 12 requires macOS 26.4 or later" "$d/out.txt"'
  # Even if env still has SWTOR_DX12=1 from 26.4, the wrapper falls back to swtor.exe on 26.3
  SWTOR_ON_MAC_MACOS_VERSION=26.3 fx_dx12_game "$win"
  check "dx12 floor: stale SWTOR_DX12=1 in env on macOS 26.3: wrapper falls back to swtor.exe with DX9 set and logs why" \
    eval 'cmp -s "$FX_DX12_W/args" "$d/args.off" && [ "$(fx_dx12_seen WINEDLLOVERRIDES)" = d3d9=n,b ] && [ "$(fx_dx12_seen MTL_HUD_ENABLED)" = 1 ] && grep -qx "SWTOR on Mac DirectX 12: requires macOS 26.4 or later (this Mac runs 26.3): starting swtor.exe" "$logs/wine.log" && grep -q "DirectX 12: requires macOS 26.4 or later (this Mac runs 26.3): starting swtor.exe$" "$logs/hold.log" && grep -qx "SWTOR on Mac settings set: DirectX 9'"'"'s (DirectX 12 is on, but swtor.exe runs: fell back)" "$logs/wine.log"'
  # Rewriting env on macOS 26.3 with carried-over dx12=on: no SWTOR_DX12=1, no swtor-dx12, swtor_RC2.exe keys gone, wrapper still logs fallback
  SWTOR_ON_MAC_MACOS_VERSION=26.3 fx_dx12_som release set mousespeed 1
  check "dx12 floor: macOS 26.3 with carried-over dx12=on: env has no SWTOR_DX12=1 or swtor-dx12 rule, sets SWTOR_DX12_FALLBACK ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -qx dx12=on "$FX_DX12_SOM/settings.conf" && [ "$(fx_dx12_env SWTOR_DX12)" = "<unset>" ] && ! grep -q swtor-dx12 "$FX_DX12_SOM/env" && grep -q "requires macOS 26.4 or later (this Mac runs 26.3)" "$FX_DX12_SOM/env"'
  check "dx12 floor: macOS 26.3: swtor_RC2.exe's keys removed from user.reg, swtor.exe's kept" \
    eval '! grep -qi "swtor_RC2" "$FX_DX12_SOM/prefix/user.reg" && fx_dx12_reg "swtor.exe\\\\DllOverrides" "\"d3d9\"=\"native,builtin\""'
  SWTOR_ON_MAC_MACOS_VERSION=26.3 fx_dx12_game "$win"
  check "dx12 floor: macOS 26.3 with regenerated env: runs swtor.exe and logs why in wine.log and hold.log" \
    eval 'cmp -s "$FX_DX12_W/args" "$d/args.off" && [ "$(fx_dx12_seen WINEDLLOVERRIDES)" = d3d9=n,b ] && grep -qx "SWTOR on Mac DirectX 12: requires macOS 26.4 or later (this Mac runs 26.3): starting swtor.exe" "$logs/wine.log" && grep -q "DirectX 12: requires macOS 26.4 or later (this Mac runs 26.3): starting swtor.exe$" "$logs/hold.log"'
  SWTOR_ON_MAC_MACOS_VERSION=26.3 fx_dx12_som release fit-window "0.00,0.00,1920.00,1080.00,0.00,62.00,1920.00,1018.00"
  check "dx12 floor: macOS 26.3: fit-window uses DX9 path (no client_settings.ini yet -> @done no file) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && piped -qx "@done no file" "$d/out.txt"'
  local floor_set="$FX_DX12_SOM/prefix/drive_c/users/crossover/AppData/Local/SWTOR/swtor/settings"
  mkdir -p "$floor_set"
  printf '%s\r\n' '[Renderer]' 'FullScreen = true' 'D3DFullScreen = false' 'Width = 3024' 'Height = 1898' 'WindowX = 0' 'WindowY = 0' >"$floor_set/client_settings.ini"
  printf '%s\r\n' '[Renderer]' 'Width = 1280' 'Height = 720' 'WindowX = 10' 'WindowY = 10' >"$floor_set/client_settings_DX12.ini"
  cp -p "$floor_set/client_settings_DX12.ini" "$d/floor-dx12.orig"
  SWTOR_ON_MAC_MACOS_VERSION=26.3 fx_dx12_som release fit-window "0.00,0.00,1512.00,982.00,0.00,61.00,1512.00,921.00,32.00,33.00"
  check "dx12 floor: macOS 26.3 with carried-over dx12=on: fit-window syncs DX9 client_settings.ini and leaves client_settings_DX12.ini untouched ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && piped -qx "@done fitted" "$d/out.txt" && grep -q "^Width = 3024.$" "$floor_set/client_settings.ini" && grep -q "^Height = 1964.$" "$floor_set/client_settings.ini" && cmp -s "$floor_set/client_settings_DX12.ini" "$d/floor-dx12.orig"'
  rm -rf "$floor_set" "$FX_DX12_SOM/backup"
  # Collect Logs on macOS 26.3 vs 26.4 with carried-over dx12=on: must agree with som.sh/Settings
  sed -n '/^  macos_ver=""/,/^  echo "Settings set chosen now/p' "$FX_DX12_APP/Contents/Resources/collect-logs.sh" >"$d/cl-set.sh"
  local cl263 cl264
  # shellcheck disable=SC2034 # (used in check's eval string)
  cl263=$(ROOT="$d/root" SOM="$FX_DX12_SOM" SWTOR_ON_MAC_MACOS_VERSION=26.3 /bin/bash "$d/cl-set.sh")
  # shellcheck disable=SC2034 # (used in check's eval string)
  cl264=$(ROOT="$d/root" SOM="$FX_DX12_SOM" SWTOR_ON_MAC_MACOS_VERSION=26.4 /bin/bash "$d/cl-set.sh")
  check "dx12 floor: Collect Logs reports DirectX 9's set on 26.3 with carried-over dx12=on and DirectX 12's on 26.4" \
    eval 'case "$cl263" in *"DirectX 9'\''s") ;; *) false ;; esac && case "$cl264" in *"DirectX 12'\''s") ;; *) false ;; esac'

  # Mullion's switches at the game's start, on this planted install (dx12-mullion.sh)
  fx_dx12_mullion_start "$d"
  # Release app opened over a dev install before Update: Play must not launch on dev driver
  fx_dx12_pre_update "$d/pre-update"
  # Engine-update preservation of dxgi/dxmt and dxgi/gptk trees (Linux-runnable)
  fx_dx12_engine_update "$d/engine-update"
}

# fx_dx12_pre_update_plant <folder>: an install of a development build with DirectX 12 on (D3DMetal),
# hooked into a stand-in official app; the caller's root, som and bs_app name its parts
fx_dx12_pre_update_plant() {
  local d=$1 bs_wine
  mkdir -p "$d/root"
  root="$(cd "$d/root" && pwd -P)"
  som="$root/home/Library/Application Support/SWTOR on Mac"
  bs_app="$root/Applications/Star Wars - The Old Republic.app"
  bs_wine="$root/home/Library/Application Support/com.broadsword.swtor/Star Wars - The Old Republic/swtor-precompiled/Libraries/Wine"
  mkdir -p "$som/engine" "$bs_app" "$bs_wine/bin" "$bs_wine/bin-real"
  printf '#!/bin/sh\nexit 0\n' >"$bs_wine/bin/wine64"
  printf '#!/bin/sh\nexit 0\n' >"$bs_wine/bin-real/hold-launcher"
  printf '#!/bin/sh\nexit 0\n' >"$bs_wine/bin-real/setsid-exec"
  printf '#!/bin/bash\n# SWTOR_ON_MAC_WRAPPER\nCONF="%s/env"\n' "$som" >"$bs_wine/bin/wine64-preloader"
  cp "$bs_wine/bin/wine64-preloader" "$bs_wine/bin/wine-preloader"
  chmod 755 "$bs_wine/bin/wine64" "$bs_wine/bin-real/hold-launcher" "$bs_wine/bin-real/setsid-exec" \
    "$bs_wine/bin/wine64-preloader" "$bs_wine/bin/wine-preloader"
  printf '{"version": "0.1.11-dev.1", "settings_sets": "yes"}\n' >"$som/install-manifest.json"
  printf 'dx12=on\ndx12driver=gptk\ndx12.hud=off\ndx12.hudpos=topcenter\n' >"$som/settings.conf"
  printf 'SWTOR_DX12=1\nSWTOR_DX12_DRIVER=gptk\n' >"$som/env"
}

# fx_dx12_pre_update <folder>: regression check for replacing a dev app with a release app before
# clicking Update. rehook leaves env untouched (SWTOR_DX12_DRIVER=gptk or mullion); som.sh status
# exposes dx12_driver=mullion-mtl3 vs installed_dx12_driver. (What the app's Play makes of it:
# fx_dx12_app.)
fx_dx12_pre_update() {
  local d=$1 root som bs_app
  fx_dx12_pre_update_plant "$d"

  FX_RC=0
  SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 "$FX_DX12_D/release/som.sh" rehook >"$d/rehook.txt" 2>&1 || FX_RC=$?
  check "dx12 pre-update: release rehook leaves dev env untouched ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && piped -qx "@done in place" "$d/rehook.txt" && grep -qx SWTOR_DX12_DRIVER=gptk "$som/env"'
  FX_RC=0
  SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 "$FX_DX12_D/release/som.sh" status >"$d/status.txt" 2>&1 || FX_RC=$?
  check "dx12 pre-update: release status reports dx12_driver=mullion-mtl3 vs installed_dx12_driver=gptk ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -qx dx12=on "$d/status.txt" && grep -qx settings_sets=yes "$d/status.txt" && grep -qx dx12_driver=mullion-mtl3 "$d/status.txt" && grep -qx installed_dx12_driver=gptk "$d/status.txt"'

  # Missing env: status must not fail under set -euo pipefail
  rm -f "$som/env"
  FX_RC=0
  SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 "$FX_DX12_D/release/som.sh" status >"$d/status-noenv.txt" 2>&1 || FX_RC=$?
  check "dx12 pre-update: status succeeds when env is absent ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -qx dx12=off "$d/status-noenv.txt" && grep -qx installed_dx12_driver= "$d/status-noenv.txt"'
}

# Run the compiled Play check with a stand-in som.sh so even a failed rehook can
# leave a fresh status that would allow launch.
fx_play_check() {
  local app=$1 root=$2 contents="$2/Play.app/Contents" target="$2/Official.app"
  mkdir -p "$contents/MacOS" "$contents/Resources" "$target"
  cp "$app/Contents/MacOS/SWTORonMac" "$contents/MacOS/"
  cp "$app/Contents/Info.plist" "$contents/"
  ln -s "$app/Contents/Frameworks" "$contents/Frameworks"
  cat >"$contents/Resources/som.sh" <<'EOF'
case "$1" in
  rehook) printf '%s\n' "$FX_ANSWER"; exit "$FX_EXIT" ;;
  status) printf 'official_app=yes\nofficial_app_path=%s/Official.app\ninstalled=yes\nwrapper=%s\n' "$SWTOR_ON_MAC_ROOT" "$FX_WRAPPER" ;;
esac
EOF
  play_result() {
    local got
    got=$(SWTOR_ON_MAC_ROOT="$root" FX_ANSWER="$1" FX_EXIT="$2" FX_WRAPPER="${4:-ours}" \
      "$contents/MacOS/SWTORonMac" --play-check) || return 1
    [ "$got" = "$3" ]
  }
  check "Play: a later done line cannot hide an error" play_result $'@error Refresh failed\n@done in place' 0 "unavailable Refresh failed"
  check "Play: a silent failure blocks launch" play_result "" 1 "unavailable Couldn't check the launcher hook. Try again."
  check "Play: an empty error blocks launch" play_result "@error " 0 "unavailable Couldn't check the launcher hook. Try again."
  check "Play: busy" play_result "@notice busy" 1 "unavailable SWTOR on Mac is busy. Try again in a moment."
  check "Play: changing with a missing hook" play_result "@notice changing" 0 "unavailable The SWTOR launcher is updating. Wait a moment and try again." replaced
  check "Play: changing with the hook in place" play_result "@notice changing" 0 "launch $target"
  check "Play: a clean check allows launch" play_result "@done in place" 0 "launch $target"
}

# fx_dx12_app <app> <folder>: fixture group dx12-app, the DirectX 12 checks that need the compiled app
# or swiftc: what Play (--play-target, --play-check) does with a development build's install before
# Update, and Play.swift's windowFit
fx_dx12_app() {
  local d=$2 root som bs_app app_ver pt pc playswift="$REPO/src/native/Play.swift"
  FX_DX12_APP=$1
  fx_dx12_pre_update_plant "$d"
  fx_play_check "$FX_DX12_APP" "$root"

  if [ "$(sed -n 's/^channel=//p' "$FX_DX12_APP/Contents/Resources/app.properties")" = release ]; then
    # shellcheck disable=SC2034 # (pt/pc are read in check's eval strings)
    pt=$(SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 "$FX_DX12_APP/Contents/MacOS/SWTORonMac" --play-target 2>/dev/null || true)
    # shellcheck disable=SC2034
    pc=$(SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 "$FX_DX12_APP/Contents/MacOS/SWTORonMac" --play-check 2>/dev/null || true)
    check "dx12 pre-update: release Play blocks before Update when env has gptk ($pt)" \
      eval '[ "$pt" = "unavailable DirectX 12 is on with gptk. Click Update first." ] && [ "$pc" = "$pt" ]'

    # On macOS 26.3 (below 26.4 floor), release Play must not block DirectX 9 fallback even with stale gptk in env
    pt=$(SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.3 "$FX_DX12_APP/Contents/MacOS/SWTORonMac" --play-target 2>/dev/null || true)
    check "dx12 pre-update: release Play on macOS 26.3 does not block DX9 fallback ($pt)" \
      eval '[ "$pt" = "launch $bs_app" ]'

    app_ver=$(sed -n 's/^version=//p' "$FX_DX12_APP/Contents/Resources/app.properties")
    printf '{"version": "%s", "settings_sets": "yes"}\n' "$app_ver" >"$som/install-manifest.json"
    printf 'SWTOR_DX12=1\nSWTOR_DX12_DRIVER=mullion\n' >"$som/env"
    pt=$(SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 "$FX_DX12_APP/Contents/MacOS/SWTORonMac" --play-target 2>/dev/null || true)
    check "dx12 pre-update: release Play asks for Reinstall when same-version env has mullion ($pt)" \
      eval '[ "$pt" = "unavailable DirectX 12 is on with mullion. Click Reinstall first." ]'

    printf 'SWTOR_DX12=1\nSWTOR_DX12_DRIVER=mullion-mtl3\n' >"$som/env"
    pt=$(SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 "$FX_DX12_APP/Contents/MacOS/SWTORonMac" --play-target 2>/dev/null || true)
    check "dx12 pre-update: release Play allows launch once env has mullion-mtl3 ($pt)" \
      eval '[ "$pt" = "launch $bs_app" ]'

    printf 'SWTOR_DX12_DRIVER=gptk\n' >"$som/env"
    pt=$(SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 "$FX_DX12_APP/Contents/MacOS/SWTORonMac" --play-target 2>/dev/null || true)
    check "dx12 pre-update: release Play allows launch when DirectX 12 is off in env ($pt)" \
      eval '[ "$pt" = "launch $bs_app" ]'
  else
    echo "  (skipped: what Play does before an Update; this is a development build)"
  fi

  if ! command -v swiftc >/dev/null 2>&1; then
    bad "dx9 fit: Installer.windowFit not checked: no swiftc"
  else
    sed -n '/^  nonisolated static func windowFit(/,/^  }$/p' "$playswift" >"$d/windowFit.swift.part"
    if grep -q 'static func windowFit(' "$d/windowFit.swift.part"; then
      { echo 'import AppKit'
        echo 'enum Installer {'
        cat "$d/windowFit.swift.part"
        echo '}'
        cat <<'SWIFT'
let a = Installer.windowFit(screens: [(frame: NSRect(x: 0, y: 0, width: 1512, height: 982),
                                       visible: NSRect(x: 0, y: 0, width: 1512, height: 949),
                                       safeTop: 32)], titleBar: 28)
assert(a == ["0.00,0.00,1512.00,982.00,0.00,61.00,1512.00,921.00,32.00,33.00"], "single: \(a)")
let b = Installer.windowFit(screens: [
  (frame: NSRect(x: 0, y: 0, width: 1512, height: 982),
   visible: NSRect(x: 0, y: 0, width: 1512, height: 949),
   safeTop: 32),
  (frame: NSRect(x: 1512, y: -98, width: 1920, height: 1080),
   visible: NSRect(x: 1512, y: -98, width: 1920, height: 1055),
   safeTop: 0)
], titleBar: 28)
assert(b == [
  "0.00,0.00,1512.00,982.00,0.00,61.00,1512.00,921.00,32.00,33.00",
  "1512.00,0.00,1920.00,1080.00,1512.00,53.00,1920.00,1027.00,0.00,25.00"
], "dual: \(b)")
assert(Installer.windowFit(screens: [], titleBar: 28).isEmpty)
print("ok")
SWIFT
      } >"$d/windowFit.swift"
      check "dx9 fit: Play.swift Installer.windowFit compiles and emits 10-field screen metrics" \
        eval 'swiftc -o "$d/windowFit" "$d/windowFit.swift" && [ "$("$d/windowFit")" = ok ]'
    else
      bad "dx9 fit: Installer.windowFit not found in $playswift"
    fi
  fi
}

# fx_dx12_fit <folder>: DirectX 12's game window (Settings: "Fit game window to screen", som.sh
# fit-window, which Play SWTOR runs before it opens the launcher) on fx_dx12's
# planted install, DirectX 12 on: the four window keys of client_settings_DX12.ini's [Renderer]
# from the screens Play passes (two: the main one first), a missing one added, every other byte
# kept (CRLF, an unterminated last line, the file's mode); the backup in the app's folder, none
# beside the file; the log line numbers only; nothing written for the setting off, a release
# build, no file or section, no screen, an unreadable file; a game start changes nothing. A
# control: a som.sh that ignores the section fails the "nothing else" check.
fx_dx12_fit() {
  local d=$1 win='C:\swtor\retailclient\swtor.exe' set ini
  local s1="0.00,0.00,1920.00,1080.00,0.00,62.00,1920.00,1018.00" s2="1920.00,0.00,1728.00,1117.00,1920.00,69.00,1728.00,1048.00"
  set="$FX_DX12_SOM/prefix/drive_c/users/crossover/AppData/Local/SWTOR/swtor/settings"
  ini="$set/client_settings_DX12.ini"
  check "dx12 fit: on by default" grep -qx dx12fit=on "$FX_DX12_SOM/settings.conf"
  fx_dx12_som release set dx12fit off
  check "dx12 fit: release build on macOS 26.4+: set dx12fit off succeeds ($FX_RC)" eval '[ "$FX_RC" = 0 ] && grep -qx dx12fit=off "$FX_DX12_SOM/settings.conf"'
  fx_dx12_som release set dx12fit on
  # no settings file yet (the client's first start writes it): none made
  fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: no client_settings_DX12.ini: none written ($FX_RC)" eval '[ "$FX_RC" = 0 ] && [ ! -e "$ini" ] && piped -qx "@done no file" "$d/out.txt"'
  # the game's file (CRLF), the window saved small on the second screen, a [Game] section with
  # keys of the same names, an unterminated last line, mode 600
  mkdir -p "$set"
  { printf '%s\r\n' '[Renderer]' 'AllowColorRemapping = false' 'DX12_RenderHeight = 2075' 'DX12_RenderWidth = 3840' 'Height = 1018' \
      'Width = 1920' 'WindowX = 4000' 'WindowY = 300' 'GammaRamp = 1' '[Game]' 'Width = 7' 'WindowX = 5'
    printf 'Last = 1'; } >"$ini"
  chmod 600 "$ini"; cp -p "$ini" "$d/ini.orig"
  sed 's/^DX12_RenderHeight = 2075/DX12_RenderHeight = 2096/; s/^DX12_RenderWidth = 3840/DX12_RenderWidth = 3456/; s/^Height = 1018/Height = 2096/; s/^Width = 1920/Width = 3456/; s/^WindowX = 4000/WindowX = 3840/; s/^WindowY = 300/WindowY = 138/' "$d/ini.orig" >"$d/ini.want2"
  # (a temporary file another attempt left beside it: never renamed over it)
  printf 'stale\n' >"$ini.new.1"
  fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: the window on the second screen gets that screen's area, every other byte kept (CRLF, the [Game] keys, the unterminated last line) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/ini.want2" && piped -qx "@done fitted" "$d/out.txt"'
  check "dx12 fit: the file's mode kept (600), a stale temporary file of another attempt left as it was" \
    eval '[ "$(stat -c %a "$ini" 2>/dev/null || stat -f %Lp "$ini")" = 600 ] && [ "$(cat "$ini.new.1")" = stale ]'
  rm -f "$ini.new.1"
  check "dx12 fit: the game's file kept once in the app's folder (backup/, its mode 600), nothing new beside it in the prefix" \
    eval 'cmp -s "$FX_DX12_SOM/backup/client_settings_DX12.ini" "$d/ini.orig" && [ "$(stat -c %a "$FX_DX12_SOM/backup/client_settings_DX12.ini" 2>/dev/null || stat -f %Lp "$FX_DX12_SOM/backup/client_settings_DX12.ini")" = 600 ] && [ "$(ls -A "$set")" = client_settings_DX12.ini ]'
  check "dx12 fit: rehook.log has no path (the user's name is in them), the lock released" \
    eval '! grep -q "Application Support" "$FX_DX12_SOM/../../Logs/SWTOR on Mac/rehook.log" && [ ! -e "$FX_DX12_SOM/.lock" ]'
  check "dx12 fit: rehook.log names the screen and the numbers" \
    grep -q "fit-window: fitted to screen 2 of 2: 3840,138 3456x2096 (was 4000,300 1920x1018)$" "$FX_DX12_SOM/../../Logs/SWTOR on Mac/rehook.log"
  sed 's/^DX12_RenderHeight = 2096/DX12_RenderHeight = 2075/; s/^DX12_RenderWidth = 3456/DX12_RenderWidth = 3840/' "$d/ini.want2" >"$ini"
  fx_dx12_som dev fit-window "$s1,0.00,25.00" "$s2,32.00,33.00"
  check "dx12 fit: stale DX12_RenderWidth/Height synced to fitted Width/Height with 10-field screen args ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/ini.want2" && piped -qx "@done fitted" "$d/out.txt"'
  fx_dx12_som dev fit-window "$s1,0.00,25.00" "$s2,32.00,33.00"
  check "dx12 fit: stale DX12_RenderWidth/Height second run is idempotent ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/ini.want2" && piped -qx "@done fitted already" "$d/out.txt"'
  # a value that isn't a number (an e-mail address in a note after it): logged as ?, the window
  # then on the main screen (its centre unknown), no text of the file in the logs
  printf '%s\r\n' '[Renderer]' 'Height = 1018' 'Width = 1920 ; fx.person@example.com' 'WindowX = 4000' 'WindowY = 300' >"$ini"
  fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: a value that isn't a number: logged as ?, the main screen's area, no text of the file in the logs" \
    eval 'grep -q "fit-window: fitted to screen 1 of 2: 0,124 3840x2036 (was 4000,300 ?x1018)$" "$FX_DX12_SOM/../../Logs/SWTOR on Mac/rehook.log" && grep -q "^Width = 3840.$" "$ini" && ! grep -rq example.com "$FX_DX12_SOM/../../Logs/SWTOR on Mac"'
  # a game start (from Broadsword's launcher or not) changes nothing of it
  cp -p "$d/ini.orig" "$ini"
  fx_dx12_game "$win"
  check "dx12 fit: a game start leaves the file as the game saved it" cmp -s "$ini" "$d/ini.orig"
  # the saved centre on no screen (a display unplugged): the main screen's area; WindowY missing:
  # added at the end of [Renderer] with its line ending; the backup stays the first file
  printf '%s\r\n' '[Renderer]' 'Height = 1018' 'Width = 1920' 'WindowX = 9000' '[Game]' 'Width = 7' >"$ini"
  printf '%s\r\n' '[Renderer]' 'Height = 2036' 'Width = 3840' 'WindowX = 0' 'WindowY = 124' '[Game]' 'Width = 7' >"$d/ini.want1"
  fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: the saved centre unknown: the main screen's area, the missing WindowY added in [Renderer], the backup the first file still" \
    eval 'cmp -s "$ini" "$d/ini.want1" && cmp -s "$FX_DX12_SOM/backup/client_settings_DX12.ini" "$d/ini.orig"'
  fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: already fitted: unchanged, said so" eval 'cmp -s "$ini" "$d/ini.want1" && piped -qx "@done fitted already" "$d/out.txt"'
  # a missing key and an unterminated last line in [Renderer]: the keys before that line, which
  # keeps its bytes and ends the file as it did
  printf '%s\r\n' '[Renderer]' 'Height = 1018' 'Width = 1920' 'WindowX = 9000' >"$ini"; printf 'Gamma=1' >>"$ini"
  { printf '%s\r\n' '[Renderer]' 'Height = 2036' 'Width = 3840' 'WindowX = 0' 'WindowY = 124'; printf 'Gamma=1'; } >"$d/ini.want3"
  fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: a missing key and an unterminated last line: the key before it, the line and the end of the file as they were" cmp -s "$ini" "$d/ini.want3"
  # an empty [Renderer] header ending the file without a line end: the keys after it, the last
  # one without a line end
  printf '%s\r\n' '[Game]' 'Width=7' >"$ini"; printf '[Renderer]' >>"$ini"
  { printf '%s\r\n' '[Game]' 'Width=7'; printf '[Renderer]\nWindowX = 0\nWindowY = 124\nWidth = 3840\nHeight = 2036'; } >"$d/ini.want4"
  fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: an unterminated [Renderer] header at the end: the keys after it, [Game] untouched, no line end added" cmp -s "$ini" "$d/ini.want4"
  # a signal the moment the lock is taken: held, then the run ends, the lock released, the file
  # unchanged; and a signal while another command holds the lock: that lock stays
  cp -p "$d/ini.orig" "$ini"
  SWTOR_ON_MAC_TEST_FIT='kill -TERM $$' fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: a signal as the lock is taken: the run ends, the lock released, the file unchanged ($FX_RC)" \
    eval '[ "$FX_RC" = 2 ] && [ ! -e "$FX_DX12_SOM/.lock" ] && cmp -s "$ini" "$d/ini.orig"'
  mkdir "$FX_DX12_SOM/.lock"
  SWTOR_ON_MAC_TEST_FIT='kill -TERM $$' fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: a signal while another command holds the lock: its lock stays ($FX_RC)" \
    eval '[ "$FX_RC" = 2 ] && [ -d "$FX_DX12_SOM/.lock" ] && cmp -s "$ini" "$d/ini.orig"'
  rmdir "$FX_DX12_SOM/.lock"
  # a signal to the whole process group as mkdir makes the lock and as rmdir removes it (stand-ins
  # that send it to themselves and to som.sh, at the lock only): the lock released all the same
  mkdir -p "$d/grp"
  printf '#!/bin/bash\ncase "$*" in *.lock*) /bin/mkdir "$@" || exit; kill -TERM "$PPID" "$$" ;; *) exec /bin/mkdir "$@" ;; esac\n' >"$d/grp/mkdir"
  printf '#!/bin/bash\ncase "$*" in *.lock*) kill -TERM "$$"; exec /bin/rmdir "$@" ;; *) exec /bin/rmdir "$@" ;; esac\n' >"$d/grp/rmdir"
  chmod 755 "$d/grp/mkdir" "$d/grp/rmdir"
  cp -p "$d/ini.orig" "$ini"
  PATH="$d/grp:$PATH" fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: a process group's signal as the lock is made and removed: the run ends, no lock left, the file unchanged ($FX_RC)" \
    eval '[ "$FX_RC" = 2 ] && [ ! -e "$FX_DX12_SOM/.lock" ] && cmp -s "$ini" "$d/ini.orig"'
  # an install, uninstall or settings change running (the lock): nothing written, said so
  cp -p "$d/ini.orig" "$ini"; mkdir "$FX_DX12_SOM/.lock"
  fx_dx12_som dev fit-window "$s1" "$s2"
  rmdir "$FX_DX12_SOM/.lock"
  check "dx12 fit: the lock held by another command: nothing written, busy" eval 'cmp -s "$ini" "$d/ini.orig" && piped -qx "@notice busy" "$d/out.txt"'
  # a dry run: nothing written, no backup folder made
  rm -rf "$FX_DX12_SOM/backup"
  SWTOR_ON_MAC_DRY_RUN=1 fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: a dry run: nothing written, no backup folder" eval 'cmp -s "$ini" "$d/ini.orig" && [ ! -e "$FX_DX12_SOM/backup" ]'
  # the settings folder can't be written: the file as it was, nothing of the attempt left
  if [ "$(id -u)" != 0 ]; then
    chmod 555 "$set"
    fx_dx12_som dev fit-window "$s1" "$s2"
    chmod 755 "$set"
    check "dx12 fit: a folder that can't be written: the file unchanged, nothing left beside it" \
      eval 'cmp -s "$ini" "$d/ini.orig" && [ "$(ls -A "$set")" = client_settings_DX12.ini ] && piped -qx "@done not written" "$d/out.txt"'
  fi
  # no screen given, or none in the form: nothing written
  cp -p "$d/ini.orig" "$ini"
  fx_dx12_som dev fit-window
  check "dx12 fit: no screen: nothing written ($FX_RC)" eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/ini.orig" && piped -qx "@done no screen" "$d/out.txt"'
  fx_dx12_som dev fit-window "1,2,3" "a,b,c,d,e,f,g,h"
  check "dx12 fit: screens not in the form: nothing written" eval 'cmp -s "$ini" "$d/ini.orig" && piped -qx "@done no screen" "$d/out.txt"'
  # the file can't be read: nothing written
  chmod 000 "$ini"
  fx_dx12_som dev fit-window "$s1" "$s2"
  chmod 600 "$ini"
  if [ "$(id -u)" != 0 ]; then
    check "dx12 fit: a file that can't be read: nothing written" eval 'cmp -s "$ini" "$d/ini.orig" && piped -qx "@done not read" "$d/out.txt"'
  fi
  # no [Renderer] section: nothing written
  printf '%s\r\n' '[Game]' 'Width = 7' >"$ini"; cp -p "$ini" "$d/ini.nosec"
  fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: no [Renderer] section: nothing written" eval 'cmp -s "$ini" "$d/ini.nosec" && piped -qx "@done no section" "$d/out.txt"'
  # the setting off, or DirectX 12 off: nothing written
  cp -p "$d/ini.orig" "$ini"
  fx_dx12_som dev set dx12fit off
  fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: the setting off: nothing written" eval 'cmp -s "$ini" "$d/ini.orig" && piped -qx "@done off" "$d/out.txt"'
  fx_dx12_som dev set dx12fit on
  fx_dx12_som dev set dx12 off
  fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: DirectX 12 off: client_settings_DX12.ini untouched (uses DX9 path, no client_settings.ini yet)" \
    eval 'cmp -s "$ini" "$d/ini.orig" && piped -qx "@done no file" "$d/out.txt"'
  fx_dx12_som dev set dx12 on
  # Retina mode off: Wine's pixels are points (the window saved on the second screen in points)
  fx_dx12_som dev set retina off
  printf '%s\r\n' '[Renderer]' 'Height = 509' 'Width = 960' 'WindowX = 2000' 'WindowY = 150' >"$ini"
  fx_dx12_som dev fit-window "$s1" "$s2"
  check "dx12 fit: Retina mode off: the second screen's area in points" eval 'grep -q "^WindowX = 1920.$" "$ini" && grep -q "^WindowY = 69.$" "$ini" && grep -q "^Width = 1728.$" "$ini" && grep -q "^Height = 1048.$" "$ini"'
  fx_dx12_som dev set retina on
  # the control: a som.sh that changes the four keys in every section
  cp "$FX_DX12_D/dev/som.sh" "$d/som.good"
  sed 's/if (in_r \&\& index(b, "=")) {$/if (index(b, "=")) {/' "$d/som.good" >"$FX_DX12_D/dev/som.sh"
  cp -p "$d/ini.orig" "$ini"
  fx_dx12_som dev fit-window "$s1" "$s2"
  if ! cmp -s "$FX_DX12_D/dev/som.sh" "$d/som.good" && ! cmp -s "$ini" "$d/ini.want2"; then
    ok "dx12 fit: control: a som.sh that ignores the section fails the check (the [Game] keys change)"
  else
    bad "dx12 fit: control: a som.sh that ignores the section passes the check"
  fi
  cp "$d/som.good" "$FX_DX12_D/dev/som.sh"
  cp -p "$FX_DX12_SOM/settings.conf" "$d/settings.conf.before-render"
  fx_dx12_render "$d"
  mv "$d/settings.conf.before-render" "$FX_DX12_SOM/settings.conf"
  rm -rf "$ini" "$FX_DX12_SOM/backup"
  fx_dx9_fit "$d"
}

fx_dx9_conf() {
  printf 'dx12=%s\ndx12fit=%s\nretina=%s\nnativefs=%s\n' "$1" "$2" "$3" "$4" >"$FX_DX12_SOM/settings.conf"
}

# fx_dx9_ini <width> <height> [<x> <y>]: client_settings.ini in Fullscreen (Windowed) at that size
fx_dx9_ini() {
  printf '%s\r\n' '[Renderer]' 'FullScreen = true' 'D3DFullScreen = false' "Width = $1" "Height = $2" \
    "WindowX = ${3:-0}" "WindowY = ${4:-0}" >"$ini"
}
# fx_dx9_size: the size client_settings.ini has now
fx_dx9_size() { tr -d '\r' <"$ini" | awk '/^Width = /{w=$3} /^Height = /{h=$3} END {print w "x" h}'; }

# fx_dx9_custom <folder>: a size the player lowered stays, a full-screen one still follows the
# screen, Retina Mode and Native fullscreen (fx_dx9_fit's ini and screens)
fx_dx9_custom() {
  local d=$1 c w h scr nfs retina from want som="$FX_DX12_SOM"
  local studio="0.00,0.00,2560.00,1440.00,0.00,53.00,2560.00,1387.00,0.00,25.00"
  for c in "2560 1440 $ext4k" "3200 1800 $ext4k" "1920 1080 $mbp"; do
    read -r w h scr <<<"$c"
    rm -f "$som/fit-dx9"; fx_dx9_conf off off on off
    fx_dx9_ini "$w" "$h"; cp -p "$ini" "$d/dx9.custom"
    fx_dx12_som release fit-window "$scr"
    check "dx9 fit: a custom ${w}x$h below the screen's size is kept, with Native fullscreen off ($FX_RC)" \
      eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/dx9.custom" && piped -qx "@done kept custom size" "$d/out.txt" && grep -q "fit-window: dx9 kept custom size ${w}x$h on screen 1 of 1$" "$logs"'
    fx_dx9_conf off off on on
    fx_dx9_ini 9000 9000; fx_dx12_som release fit-window "$scr"
    cp -p "$d/dx9.custom" "$ini"; fx_dx12_som release fit-window "$scr"
    check "dx9 fit: a custom ${w}x$h is kept after an earlier fit too, with Native fullscreen on ($FX_RC)" \
      eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/dx9.custom" && piped -qx "@done kept custom size" "$d/out.txt"'
  done

  while read -r nfs retina from want; do
    rm -f "$som/fit-dx9"; fx_dx9_conf off off "$retina" "$nfs"
    fx_dx9_ini "${from%x*}" "${from#*x}"
    fx_dx12_som release fit-window "$mbp"
    check "dx9 fit: $from with Native fullscreen $nfs, Retina $retina follows the notched screen: $want ($(fx_dx9_size))" \
      test "$(fx_dx9_size)" = "$want"
  done <<'CASES'
off on 3024x1898 3024x1964
on on 3024x1964 3024x1898
off on 3024x1890 3024x1964
on on 3024x1890 3024x1898
on off 3024x1890 1512x949
on on 1512x945 3024x1898
off off 3024x1898 1512x982
off on 1512x949 3024x1964
off on 3840x2160 3024x1964
off on 0x0 3024x1964
off on 1920x0 3024x1964
CASES

  fx_dx9_conf off off on on
  for from in 3024x1898 3024x1890; do
    rm -f "$som/fit-dx9"
    fx_dx9_ini 3024 1964; fx_dx12_som release fit-window "$mbp"
    fx_dx9_ini "${from%x*}" "${from#*x}"; fx_dx12_som release fit-window "$ext4k"
    check "dx9 fit: $from from the unplugged notched screen's last fit follows a larger one ($(fx_dx9_size))" \
      test "$(fx_dx9_size)" = 3840x2160
  done
  fx_dx9_conf off off on off
  rm -f "$som/fit-dx9"
  fx_dx9_ini 3840 2160; fx_dx12_som release fit-window "$ext4k"
  check "dx9 fit: a size that already fits is remembered, mode 600, nothing else beside it" \
    eval 'piped -qx "@done fitted already" "$d/out.txt" && [ "$(cat "$som/fit-dx9")" = "3840 2160 2160" ] && [ "$(stat -c %a "$som/fit-dx9" 2>/dev/null || stat -f %Lp "$som/fit-dx9")" = 600 ] && [ "$(cd "$som" && echo fit-dx9*)" = fit-dx9 ]'
  fx_dx12_som release fit-window "$studio"
  check "dx9 fit: the last fitted 3840x2160 follows a larger screen ($(fx_dx9_size))" test "$(fx_dx9_size)" = 5120x2880
  fx_dx9_ini 3840 2160; fx_dx12_som release fit-window "$studio"
  check "dx9 fit: 3840x2160 chosen on that larger screen afterwards is kept ($(fx_dx9_size))" test "$(fx_dx9_size)" = 3840x2160
  printf 'not a size\n' >"$som/fit-dx9"
  fx_dx9_ini 2560 1440; fx_dx12_som release fit-window "$ext4k"
  check "dx9 fit: an unreadable last size counts as none ($(fx_dx9_size))" test "$(fx_dx9_size)" = 2560x1440
  rm -f "$som/fit-dx9"
  fx_dx9_ini 3024 1964; SWTOR_ON_MAC_DRY_RUN=1 fx_dx12_som release fit-window "$mbp"
  check "dx9 fit: a dry run remembers no size" test ! -e "$som/fit-dx9"
}

# fx_dx12_render <folder>: DX12_RenderWidth/Height the player lowered stay, stale ones follow the
# window (fx_dx12_fit's ini)
fx_dx12_render() {
  local d=$1 from want win retina som="$FX_DX12_SOM"
  local k4="0.00,0.00,1920.00,1080.00,0.00,62.00,1920.00,1018.00,0.00,25.00"
  while read -r retina win from want; do
    printf '1920 1018 1018\n' >"$som/fit-dx12"
    fx_dx9_conf on on "$retina" off
    printf '%s\r\n' '[Renderer]' "DX12_RenderHeight = ${from#*x}" "DX12_RenderWidth = ${from%x*}" \
      "Height = ${win#*x}" "Width = ${win%x*}" 'WindowX = 0' 'WindowY = 124' >"$ini"
    fx_dx12_som dev fit-window "$k4"
    check "dx12 fit: render $from in a $win window, Retina $retina: $want ($FX_RC)" \
      eval '[ "$FX_RC" = 0 ] && [ "$(tr -d "\r" <"$ini" | awk "/^DX12_RenderWidth = /{w=\$3} /^DX12_RenderHeight = /{h=\$3} END {print w \"x\" h}")" = "$want" ]'
  done <<'CASES'
on 3840x2036 2560x1440 2560x1440
on 1920x1200 2560x1440 2560x1440
on 3840x2036 1920x1080 1920x1080
off 1920x1018 1280x720 1280x720
on 2560x1440 2560x1440 3840x2036
on 1600x900 1920x1018 3840x2036
on 1600x900 3840x2160 3840x2036
off 1600x900 1920x1080 1920x1018
off 3840x2036 3840x2036 1920x1018
on 1600x900 0x0 3840x2036
on 1600x900 0x720 3840x2036
CASES
  check "dx12 fit: the log names a kept render size" \
    grep -q "fit-window: fitted to screen 1 of 1: 0,124 3840x2036 (was 0,124 1920x1200), kept custom render 2560x1440$" "$som/../../Logs/SWTOR on Mac/rehook.log"
  check "dx12 fit: the fitted window's size replaces the remembered one" eval '[ "$(cat "$som/fit-dx12")" = "3840 2036 2036" ]'
}

fx_dx9_fit() {
  local d=$1 set ini logs
  local mbp="0.00,0.00,1512.00,982.00,0.00,61.00,1512.00,921.00,32.00,33.00"
  local mbp_autohide="0.00,0.00,1512.00,982.00,0.00,28.00,1512.00,954.00,32.00,0.00"
  local mbp_oversized="0.00,0.00,1512.00,982.00,0.00,88.00,1512.00,894.00,32.00,60.00"
  local ext4k="0.00,0.00,1920.00,1080.00,0.00,53.00,1920.00,1027.00,0.00,25.00"
  local ext4k_r="1512.00,0.00,1920.00,1080.00,1512.00,53.00,1920.00,1027.00,0.00,25.00"
  local mbp_r="1920.00,0.00,1512.00,982.00,1920.00,61.00,1512.00,921.00,32.00,33.00"
  set="$FX_DX12_SOM/prefix/drive_c/users/crossover/AppData/Local/SWTOR/swtor/settings"
  ini="$set/client_settings.ini"
  logs="$FX_DX12_SOM/../../Logs/SWTOR on Mac/rehook.log"
  mkdir -p "$set"
  cp -p "$FX_DX12_SOM/settings.conf" "$d/settings.conf.before-dx9-fit"

  fx_dx9_conf off off on off

  { printf '%s\r\n' '[Renderer]' 'D3DFullScreen = false' 'FullScreen = true' 'Height = 1898' 'Width = 3024' \
      'WindowX = 0' 'WindowY = 0' 'GammaRamp = 1' '[Game]' 'Width = 7' 'Height = 9'; } >"$ini"
  chmod 600 "$ini"; cp -p "$ini" "$d/dx9.orig"
  sed 's/^Height = 1898/Height = 1964/' "$d/dx9.orig" >"$d/dx9.full"
  fx_dx12_som release fit-window "$mbp"
  check "dx9 fit: release build, NativeFS ON->OFF on notched MBP (3024x1898 -> 3024x1964), CRLF & [Game] & mode 600 preserved, backup created ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/dx9.full" && piped -qx "@done fitted" "$d/out.txt" && cmp -s "$FX_DX12_SOM/backup/client_settings.ini" "$d/dx9.orig" && [ "$(stat -c %a "$ini" 2>/dev/null || stat -f %Lp "$ini")" = 600 ] && [ "$(stat -c %a "$FX_DX12_SOM/backup/client_settings.ini" 2>/dev/null || stat -f %Lp "$FX_DX12_SOM/backup/client_settings.ini")" = 600 ]'
  check "dx9 fit: rehook.log has numbers-only dx9 line and no paths" \
    eval 'grep -q "fit-window: dx9 fitted to screen 1 of 1: 0,0 3024x1964 (was 0,0 3024x1898)$" "$logs" && ! grep -q "Application Support" "$logs"'

  fx_dx12_som release fit-window "$mbp"
  check "dx9 fit: second run is idempotent (@done fitted already) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/dx9.full" && piped -qx "@done fitted already" "$d/out.txt"'

  fx_dx9_conf off off on on
  fx_dx12_som release fit-window "$mbp"
  check "dx9 fit: release build, NativeFS OFF->ON on notched MBP (3024x1964 -> 3024x1898), backup keeps original ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/dx9.orig" && piped -qx "@done fitted" "$d/out.txt" && cmp -s "$FX_DX12_SOM/backup/client_settings.ini" "$d/dx9.orig"'

  fx_dx12_som dev fit-window "$mbp_autohide"
  check "dx9 fit: notched MBP with auto-hidden menu bar (visTop=0, no saved inset) falls back to safeTop=32 (3024x1900) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Width = 3024.$" "$ini" && grep -q "^Height = 1900.$" "$ini" && grep -q "^WindowX = 0.$" "$ini" && grep -q "^WindowY = 0.$" "$ini"'

  cat >"$FX_DX12_SOM/prefix/system.reg" <<'SYSREG'
WINE REGISTRY Version 2

[Software\\Wine\\Mac Driver\\NativeFullscreenNotchInsets] 1763000000
#time=1dc54a1b2c3d4e5
"InsetCount"=dword:00000001
"InsetH0"=dword:000003d6
"InsetId0"=dword:00000001
"InsetTopHalf0"=dword:00000042
"InsetW0"=dword:000005e8
SYSREG
  cp -p "$d/dx9.orig" "$ini"
  fx_dx12_som release fit-window "$mbp_autohide"
  check "dx9 fit: auto-hidden menu bar with confirmed 33 pt inset in system.reg keeps 3024x1898 (@done fitted already) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/dx9.orig" && piped -qx "@done fitted already" "$d/out.txt"'

  cp -p "$d/dx9.full" "$ini"
  fx_dx12_som release fit-window "$mbp_autohide"
  check "dx9 fit: auto-hidden menu bar with confirmed 33 pt inset in system.reg syncs 3024x1964 -> 3024x1898 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/dx9.orig" && piped -qx "@done fitted" "$d/out.txt"'

  sed 's/"InsetTopHalf0"=dword:00000042/"InsetTopHalf0"=dword:00000064/' "$FX_DX12_SOM/prefix/system.reg" >"$d/sysreg.bad"
  mv "$d/sysreg.bad" "$FX_DX12_SOM/prefix/system.reg"
  cp -p "$d/dx9.full" "$ini"
  fx_dx12_som release fit-window "$mbp_autohide"
  check "dx9 fit: out-of-range cached inset (50 pt > safeTop+8) in system.reg ignored, falls back to safeTop=32 (3024x1900) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Width = 3024.$" "$ini" && grep -q "^Height = 1900.$" "$ini"'
  rm -f "$FX_DX12_SOM/prefix/system.reg"

  cp -p "$d/dx9.full" "$ini"
  fx_dx12_som dev fit-window "$mbp_oversized"
  check "dx9 fit: notched MBP with visTop=60 (> safeTop+8) falls back to safeTop=32 (3024x1900) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Width = 3024.$" "$ini" && grep -q "^Height = 1900.$" "$ini"'

  fx_dx9_conf off off off off
  cp -p "$d/dx9.full" "$ini"
  fx_dx12_som release fit-window "$mbp"
  check "dx9 fit: Retina ON->OFF, NativeFS OFF (3024x1964 -> 1512x982) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Width = 1512.$" "$ini" && grep -q "^Height = 982.$" "$ini" && grep -q "^WindowX = 0.$" "$ini" && grep -q "^WindowY = 0.$" "$ini"'

  fx_dx9_conf off off off on
  cp -p "$d/dx9.orig" "$ini"
  fx_dx12_som release fit-window "$mbp"
  check "dx9 fit: Retina ON->OFF, NativeFS ON (3024x1898 -> 1512x949) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Width = 1512.$" "$ini" && grep -q "^Height = 949.$" "$ini"'

  fx_dx9_conf off off on on
  fx_dx12_som release fit-window "$mbp"
  check "dx9 fit: Retina OFF->ON, NativeFS ON (1512x949 -> 3024x1898) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Width = 3024.$" "$ini" && grep -q "^Height = 1898.$" "$ini"'

  fx_dx9_conf off off on off
  printf '%s\r\n' '[Renderer]' 'FullScreen = true' 'D3DFullScreen = false' 'Width = 1512' 'Height = 982' 'WindowX = 0' 'WindowY = 0' >"$ini"
  fx_dx12_som release fit-window "$mbp"
  check "dx9 fit: Retina OFF->ON, NativeFS OFF (1512x982 -> 3024x1964) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Width = 3024.$" "$ini" && grep -q "^Height = 1964.$" "$ini"'

  fx_dx9_conf off off on on
  fx_dx12_som release fit-window "$ext4k"
  check "dx9 fit: external non-notched 4K monitor with NativeFS ON stays untrimmed (3840x2160) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Width = 3840.$" "$ini" && grep -q "^Height = 2160.$" "$ini" && grep -q "^WindowX = 0.$" "$ini" && grep -q "^WindowY = 0.$" "$ini"'

  fx_dx9_conf off off off on
  fx_dx12_som release fit-window "$ext4k"
  check "dx9 fit: external 4K with Retina OFF -> 1920x1080 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Width = 1920.$" "$ini" && grep -q "^Height = 1080.$" "$ini"'
  fx_dx9_conf off off on on

  printf '%s\r\n' '[Renderer]' 'FullScreen = true' 'D3DFullScreen = false' 'Width = 3840' 'Height = 2160' 'WindowX = 3024' 'WindowY = 0' >"$ini"
  fx_dx12_som release fit-window "$mbp" "$ext4k_r"
  check "dx9 fit: multi-monitor (notched primary + 4K secondary) with NativeFS ON shifts secondary WindowY by -2*33=-66 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^WindowX = 3024.$" "$ini" && grep -q "^WindowY = -66.$" "$ini" && grep -q "^Width = 3840.$" "$ini" && grep -q "^Height = 2160.$" "$ini"'

  fx_dx9_conf off off on off
  fx_dx12_som release fit-window "$mbp" "$ext4k_r"
  check "dx9 fit: multi-monitor (notched primary + 4K secondary) with NativeFS OFF restores secondary WindowY=0 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^WindowX = 3024.$" "$ini" && grep -q "^WindowY = 0.$" "$ini" && grep -q "^Width = 3840.$" "$ini" && grep -q "^Height = 2160.$" "$ini"'

  fx_dx9_conf off off off off
  fx_dx12_som release fit-window "$mbp" "$ext4k_r"
  check "dx9 fit: multi-monitor Retina ON->OFF keeps game on secondary screen (3024,0 3840x2160 -> 1512,0 1920x1080) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^WindowX = 1512.$" "$ini" && grep -q "^WindowY = 0.$" "$ini" && grep -q "^Width = 1920.$" "$ini" && grep -q "^Height = 1080.$" "$ini"'

  fx_dx9_conf off off on off
  fx_dx12_som release fit-window "$mbp" "$ext4k_r"
  check "dx9 fit: multi-monitor Retina OFF->ON keeps game on secondary screen (1512,0 1920x1080 -> 3024,0 3840x2160) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^WindowX = 3024.$" "$ini" && grep -q "^WindowY = 0.$" "$ini" && grep -q "^Width = 3840.$" "$ini" && grep -q "^Height = 2160.$" "$ini"'

  fx_dx9_conf off off on on
  printf '%s\r\n' '[Renderer]' 'FullScreen = true' 'D3DFullScreen = false' 'Width = 3024' 'Height = 1964' 'WindowX = 3840' 'WindowY = 0' >"$ini"
  fx_dx12_som release fit-window "$ext4k" "$mbp_r"
  check "dx9 fit: multi-monitor (4K primary + notched secondary) with NativeFS ON shifts secondary WindowY=+66 and trims Height=1898 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^WindowX = 3840.$" "$ini" && grep -q "^WindowY = 66.$" "$ini" && grep -q "^Width = 3024.$" "$ini" && grep -q "^Height = 1898.$" "$ini"'

  printf '%s\r\n' '[Renderer]' 'FullScreen = true' 'D3DFullScreen = false' 'Width = 3840' 'Height = 2160' 'WindowX = 9000' 'WindowY = 0' >"$ini"
  fx_dx12_som release fit-window "$mbp"
  check "dx9 fit: saved center outside all screens falls back to primary screen 1 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^WindowX = 0.$" "$ini" && grep -q "^WindowY = 0.$" "$ini" && grep -q "^Width = 3024.$" "$ini" && grep -q "^Height = 1898.$" "$ini"'

  printf '%s\r\n' '[Renderer]' 'FullScreen = true' 'D3DFullScreen = false' 'Width = 1512' 'Height = 982' 'WindowX = 0' 'WindowY = 0' >"$ini"
  fx_dx12_som release fit-window "0.00,0.00,1512.00,982.00,0.00,61.00,1512.00,921.00"
  check "dx9 fit: legacy 8-field screen arg works (no notch inset -> 3024x1964) ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Width = 3024.$" "$ini" && grep -q "^Height = 1964.$" "$ini"'

  printf '%s\r\n' '[Renderer]' '  fullscreen = TRUE  ' '  d3dfullscreen = FALSE  ' 'Width = 3024' 'Height = 1964' >"$ini"
  fx_dx12_som release fit-window "$mbp"
  check "dx9 fit: case-insensitive/whitespace-tolerant FullScreen/D3DFullScreen and missing WindowX/Y added ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Width = 3024.$" "$ini" && grep -q "^Height = 1898.$" "$ini" && grep -q "^WindowX = 0.$" "$ini" && grep -q "^WindowY = 0.$" "$ini"'

  printf '%s\r\n' '[Renderer]' 'FullScreen = false' 'D3DFullScreen = false' 'Width = 1280' 'Height = 720' 'WindowX = 100' 'WindowY = 100' >"$ini"
  cp -p "$ini" "$d/dx9.win"
  fx_dx12_som release fit-window "$mbp"
  check "dx9 fit: Windowed mode (FullScreen=false) left untouched ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/dx9.win" && piped -qx "@done not fullscreen" "$d/out.txt"'

  printf '%s\r\n' '[Renderer]' 'FullScreen = true' 'D3DFullScreen = true' 'Width = 1280' 'Height = 720' 'WindowX = 0' 'WindowY = 0' >"$ini"
  cp -p "$ini" "$d/dx9.excl"
  fx_dx12_som release fit-window "$mbp"
  check "dx9 fit: Exclusive Fullscreen (D3DFullScreen=true) left untouched ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/dx9.excl" && piped -qx "@done not fullscreen" "$d/out.txt"'

  printf '%s\r\n' '[Renderer]' 'FullScreen = true' 'Width = 1280' 'Height = 720' 'WindowX = 0' 'WindowY = 0' >"$ini"
  cp -p "$ini" "$d/dx9.nod3d"
  fx_dx12_som release fit-window "$mbp"
  check "dx9 fit: missing D3DFullScreen left untouched ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/dx9.nod3d" && piped -qx "@done not fullscreen" "$d/out.txt"'

  printf '%s\r\n' '[Game]' 'FullScreen = true' 'D3DFullScreen = false' 'Width = 1280' 'Height = 720' >"$ini"
  cp -p "$ini" "$d/dx9.nosec"
  fx_dx12_som release fit-window "$mbp"
  check "dx9 fit: missing [Renderer] left untouched ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$d/dx9.nosec" && piped -qx "@done no section" "$d/out.txt"'

  fx_dx9_custom "$d"

  local bs_gs="$FX_DX12_D/root/home/Library/Application Support/com.broadsword.swtor/Star Wars - The Old Republic/swtor-precompiled/Libraries/Wine/drive_c/users/tester/AppData/Local/SWTOR/swtor/settings"
  mkdir -p "$bs_gs" "$d/cp-shim"
  cat >"$d/cp-shim/cp" <<'SH'
#!/bin/bash
if [ "$(uname -s)" != Darwin ]; then
  out=()
  for a in "$@"; do [ "$a" = -c ] || out+=("$a"); done
  exec /bin/cp "${out[@]}"
fi
exec /bin/cp "$@"
SH
  chmod 755 "$d/cp-shim/cp"
  printf '%s\r\n' '[Renderer]' 'Width = 3024' 'Height = 1964' >"$ini"
  printf 'partial-dx9\n' >"$set/client_settings.ini.new.123"
  printf 'partial-dx12\n' >"$set/client_settings_DX12.ini.new.456"
  sed '/^if ! load_settings; then$/,$d' "$FX_DX12_D/release/som.sh" >"$d/som-restore.sh"
  FX_RC=0
  PATH="$d/cp-shim:$PATH" SWTOR_ON_MAC_ROOT="$FX_DX12_D/root" /bin/bash -c '
    set -euo pipefail; . "$1"; restore_game_settings
  ' - "$d/som-restore.sh" >"$d/restore.txt" 2>&1 || FX_RC=$?
  check "dx9 fit: restore_game_settings copies client_settings.ini back and skips client_settings.ini.new.* ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$ini" "$bs_gs/client_settings.ini" && [ ! -e "$bs_gs/client_settings.ini.new.123" ] && [ ! -e "$bs_gs/client_settings_DX12.ini.new.456" ]'
  printf '3024 1884 1964\n' >"$FX_DX12_SOM/fit-dx9"
  SWTOR_ON_MAC_ROOT="$FX_DX12_D/root" /bin/bash -c '. "$1"; echo "$APP_FILES"' - "$d/som-restore.sh" >"$d/app-files.txt" 2>&1 || true
  check "dx9 fit: Uninstall removes every size fit-window keeps" \
    eval '[ -e "$FX_DX12_SOM/fit-dx9" ] && [ -e "$FX_DX12_SOM/fit-dx12" ] && grep -q " fit-dx9 fit-dx12$" "$d/app-files.txt"'
  rm -rf "$set/client_settings.ini.new.123" "$set/client_settings_DX12.ini.new.456" "$FX_DX12_D/root/home/Library/Application Support/com.broadsword.swtor"

  mv "$d/settings.conf.before-dx9-fit" "$FX_DX12_SOM/settings.conf"
  rm -rf "$ini" "$FX_DX12_SOM/backup" "$FX_DX12_SOM/fit-dx9" "$FX_DX12_SOM/fit-dx12"
}

# fx_dx12_engine_update <folder>: engine-update preservation of lib/wine/dxgi/dxmt and
# lib/wine/dxgi/gptk and their contents, without touching d9mt's bridge (PLAN-UNIFY step 4).
# Exercises som.sh's install_engine, engine_dxgi_ok and install_mullion on a planted engine and
# engine archive, completely Linux-runnable (no Wine, no 235 MB download).
fx_dx12_engine_update() {
  local d=$1 res="$FX_DX12_APP/Contents/Resources" root som eng r
  local mfiles f s_loader s_ntdll s_d3dx9 s_wm s_wm64 s_wm32 s_d10 s_d11 s_dxgi s_wmdll
  local c1=1111111111111111111111111111111111111111 c2=2222222222222222222222222222222222222222
  local txz txz_sha txz_size bad_txz bad_sha bad_size
  root="$d/root"
  som="$root/home/Library/Application Support/SWTOR on Mac"
  eng="$som/engine"
  r="$d/res"
  mkdir -p "$r/d9mt" "$r/wine/x86_64-windows" "$r/wine/i386-windows" \
    "$r/mullion/x86_64-windows" "$r/mullion/x86_64-unix" "$som/prefix" "$som/backup"
  cp "$res/som.sh" "$res/dxvk.conf" "$r/"
  printf 'version=0.1.11\nchannel=release\n' >"$r/app.properties"
  printf 'bridge-so-v1\n' >"$r/d9mt/winemetal.so"
  printf 'bridge-dll-v1\n' >"$r/d9mt/winemetal.dll"
  printf 'd9mt-v1\n' >"$r/d9mt/VERSION"
  printf 'app-ntdll\n' >"$r/wine/ntdll.so"
  printf 'app-d3dx9\n' >"$r/wine/x86_64-windows/d3dx9_43.dll"
  printf 'app-winemac-so\n' >"$r/wine/winemac.so"
  printf 'app-winemac-64\n' >"$r/wine/x86_64-windows/winemac.drv"
  printf 'app-winemac-32\n' >"$r/wine/i386-windows/winemac.drv"
  mfiles=$(sed -n '/^MULLION_FILES="/,/"$/p' "$r/som.sh" | tr -d '"' | sed 's/^MULLION_FILES=//')
  for f in $mfiles; do printf 'mullion-%s-%s\n' "$c1" "$f" >"$r/mullion/$f"; done
  printf 'v0.5-alpha.3-1-g%s\ncommit: %s\ncodegen: airconv 123\n' "${c1:0:7}" "$c1" >"$r/mullion/VERSION"

  # Build a planted engine tree with both dxgi/dxmt and dxgi/gptk trees
  local src="$d/eng-src/wine"
  mkdir -p "$src/bin" "$src/lib/external" "$src/lib/wine/x86_64-unix" "$src/lib/wine/x86_64-windows" \
    "$src/lib/wine/i386-windows" "$src/lib/wine/dxgi/dxmt/x86_64-windows" "$src/lib/wine/dxgi/dxmt/x86_64-unix" \
    "$src/lib/wine/dxgi/gptk/x86_64-windows" "$src/lib/wine/dxgi/gptk/x86_64-unix"
  printf '#!/bin/sh\necho wine-11.0\n' >"$src/bin/wine"; chmod 755 "$src/bin/wine"
  printf 'stock-loader\n' >"$src/lib/wine/x86_64-unix/wine"
  printf 'stock-ntdll\n' >"$src/lib/wine/x86_64-unix/ntdll.so"
  printf 'stock-winemac-so\n' >"$src/lib/wine/x86_64-unix/winemac.so"
  printf 'stock-winemac-64\n' >"$src/lib/wine/x86_64-windows/winemac.drv"
  printf 'stock-winemac-32\n' >"$src/lib/wine/i386-windows/winemac.drv"
  printf 'stock-d3dx9\n' >"$src/lib/wine/x86_64-windows/d3dx9_43.dll"
  printf 'stock-bridge-so\n' >"$src/lib/wine/x86_64-unix/winemetal.so"
  printf 'stock-bridge-dll\n' >"$src/lib/wine/x86_64-windows/winemetal.dll"
  printf 'stock-d3d10core\n' >"$src/lib/wine/dxgi/dxmt/x86_64-windows/d3d10core.dll"
  printf 'stock-d3d11\n' >"$src/lib/wine/dxgi/dxmt/x86_64-windows/d3d11.dll"
  printf 'stock-dxgi\n' >"$src/lib/wine/dxgi/dxmt/x86_64-windows/dxgi.dll"
  printf 'stock-dxmt-wm\n' >"$src/lib/wine/dxgi/dxmt/x86_64-windows/winemetal.dll"
  ln -s ../../../x86_64-unix/winemetal.so "$src/lib/wine/dxgi/dxmt/x86_64-unix/winemetal.so"
  printf 'stock-gptk-d3d12\n' >"$src/lib/wine/dxgi/gptk/x86_64-windows/d3d12.dll"
  printf 'stock-gptk-dxgi\n' >"$src/lib/wine/dxgi/gptk/x86_64-windows/dxgi.dll"
  printf 'stock-libd3dshared\n' >"$src/lib/external/libd3dshared.dylib"
  ln -s ../../../../external/libd3dshared.dylib "$src/lib/wine/dxgi/gptk/x86_64-unix/d3d12.so"
  ln -s ../../../../external/libd3dshared.dylib "$src/lib/wine/dxgi/gptk/x86_64-unix/dxgi.so"

  txz="$d/engine-planted.tar.xz"
  tar -cJf "$txz" -C "$d/eng-src" wine
  txz_sha=$(shasum -a 256 "$txz" | cut -d' ' -f1)
  txz_size=$(wc -c <"$txz" | tr -d ' ')
  s_loader=$(shasum -a 256 "$src/lib/wine/x86_64-unix/wine" | cut -d' ' -f1)
  s_ntdll=$(shasum -a 256 "$src/lib/wine/x86_64-unix/ntdll.so" | cut -d' ' -f1)
  s_d3dx9=$(shasum -a 256 "$src/lib/wine/x86_64-windows/d3dx9_43.dll" | cut -d' ' -f1)
  s_wm=$(shasum -a 256 "$src/lib/wine/x86_64-unix/winemac.so" | cut -d' ' -f1)
  s_wm64=$(shasum -a 256 "$src/lib/wine/x86_64-windows/winemac.drv" | cut -d' ' -f1)
  s_wm32=$(shasum -a 256 "$src/lib/wine/i386-windows/winemac.drv" | cut -d' ' -f1)
  s_d10=$(shasum -a 256 "$src/lib/wine/dxgi/dxmt/x86_64-windows/d3d10core.dll" | cut -d' ' -f1)
  s_d11=$(shasum -a 256 "$src/lib/wine/dxgi/dxmt/x86_64-windows/d3d11.dll" | cut -d' ' -f1)
  s_dxgi=$(shasum -a 256 "$src/lib/wine/dxgi/dxmt/x86_64-windows/dxgi.dll" | cut -d' ' -f1)
  s_wmdll=$(shasum -a 256 "$src/lib/wine/dxgi/dxmt/x86_64-windows/winemetal.dll" | cut -d' ' -f1)

  # Helper that sources som.sh's functions (stopping before its command dispatch) and runs a snippet
  sed '/^if ! load_settings; then$/,$d' "$r/som.sh" >"$r/som-lib.sh"
  sed -i.bak \
    -e "s|^ENGINE_URL=.*|ENGINE_URL=https://example.invalid/${txz##*/}|" \
    -e "s|^ENGINE_API_URL=.*|ENGINE_API_URL=|" \
    -e "s|^ENGINE_SIZE=.*|ENGINE_SIZE=$txz_size|" \
    -e "s|^ENGINE_SHA256=.*|ENGINE_SHA256=$txz_sha|" \
    -e "s|^ENGINE_LOADER_SHA256=.*|ENGINE_LOADER_SHA256=$s_loader|" \
    -e "s|^ENGINE_NTDLL_SHA256=.*|ENGINE_NTDLL_SHA256=$s_ntdll|" \
    -e "s|^ENGINE_D3DX9_SHA256=.*|ENGINE_D3DX9_SHA256=$s_d3dx9|" \
    -e "s|^ENGINE_WINEMAC_SHA256=.*|ENGINE_WINEMAC_SHA256=$s_wm|" \
    -e "s|^ENGINE_WINEMAC_PE64_SHA256=.*|ENGINE_WINEMAC_PE64_SHA256=$s_wm64|" \
    -e "s|^ENGINE_WINEMAC_PE32_SHA256=.*|ENGINE_WINEMAC_PE32_SHA256=$s_wm32|" \
    -e "s|^MULLION_COMMIT=.*|MULLION_COMMIT=$c1|" \
    -e "s|^MULLION_SHA256=.*|MULLION_SHA256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa|" \
    -e "s|x86_64-windows/d3d10core.dll:[0-9a-f]*|x86_64-windows/d3d10core.dll:$s_d10|" \
    -e "s|x86_64-windows/d3d11.dll:[0-9a-f]*|x86_64-windows/d3d11.dll:$s_d11|" \
    -e "s|x86_64-windows/dxgi.dll:[0-9a-f]*|x86_64-windows/dxgi.dll:$s_dxgi|" \
    -e "s|x86_64-windows/winemetal.dll:[0-9a-f]*|x86_64-windows/winemetal.dll:$s_wmdll|" \
    "$r/som-lib.sh"

  # Seed the cache with the planted engine archive so fetch uses it offline
  mkdir -p "$root/home/Library/Caches/SWTOR on Mac/downloads" "$som/prefix/drive_c/windows/system32"
  cp "$txz" "$root/home/Library/Caches/SWTOR on Mac/downloads/${txz##*/}"
  printf 'dx12=on\ndx12driver=mullion\nrawmouse=off\nphyskeys=off\nnativefs=off\n' >"$som/settings.conf"

  # 1. Engine update (unpack over an older engine): keeps dxmt & gptk trees, applies d9mt bridge + bundled Mullion
  mkdir -p "$eng"
  echo "older-engine-sha" >"$eng/.som-source"
  FX_RC=0
  SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 /bin/bash -c '
    set -euo pipefail; CREATED=""; RES="$1"; . "$RES/som-lib.sh"; RES="$1"; load_settings
    install_engine; install_mullion "$(mullion_wanted)"
  ' - "$r" >"$d/out1.txt" 2>&1 || FX_RC=$?
  check "engine-update: fresh unpack keeps dxgi/dxmt and dxgi/gptk, installs d9mt bridge and bundled Mullion without touching d9mt bridge ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$r/d9mt/winemetal.so" "$eng/lib/wine/x86_64-unix/winemetal.so" && cmp -s "$r/d9mt/winemetal.dll" "$eng/lib/wine/x86_64-windows/winemetal.dll" && cmp -s "$r/mullion/x86_64-unix/winemetal.so" "$eng/lib/wine/dxgi/dxmt/x86_64-unix/winemetal.so" && cmp -s "$r/mullion/x86_64-windows/d3d12.dll" "$eng/lib/wine/dxgi/dxmt/x86_64-windows/d3d12.dll" && cmp -s "$r/mullion/x86_64-windows/d3d12core.dll" "$som/prefix/drive_c/windows/system32/d3d12core.dll" && cmp -s "$src/lib/wine/dxgi/dxmt/x86_64-windows/d3d11.dll" "$eng/lib/wine/dxgi/dxmt/x86_64-windows/d3d11.dll.stock" && cmp -s "$src/lib/wine/dxgi/gptk/x86_64-windows/d3d12.dll" "$eng/lib/wine/dxgi/gptk/x86_64-windows/d3d12.dll" && [ "$(readlink "$eng/lib/wine/dxgi/gptk/x86_64-unix/d3d12.so")" = ../../../../external/libd3dshared.dylib ]'

  # 2. Same-engine reinstall with updated d9mt bridge + updated Mullion pin + imported GPTK:
  # d9mt bridge updates, Mullion upgrades cleanly, GPTK restores stock, neither clobbers the other
  printf 'bridge-so-v2\n' >"$r/d9mt/winemetal.so"
  printf 'bridge-dll-v2\n' >"$r/d9mt/winemetal.dll"
  for f in $mfiles; do printf 'mullion-%s-%s\n' "$c2" "$f" >"$r/mullion/$f"; done
  printf 'v0.5-alpha.3-2-g%s\ncommit: %s\ncodegen: airconv 124\n' "${c2:0:7}" "$c2" >"$r/mullion/VERSION"
  sed -i.bak \
    -e "s|^MULLION_COMMIT=.*|MULLION_COMMIT=$c2|" \
    -e "s|^MULLION_SHA256=.*|MULLION_SHA256=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb|" \
    "$r/som-lib.sh"
  mkdir -p "$eng/lib/external/gptk-import"
  printf 'version=4.0b3\nimage=test\nadded=d3d12core\n' >"$eng/lib/external/gptk-import/IMPORTED"
  cp "$eng/lib/wine/dxgi/gptk/x86_64-windows/d3d12.dll" "$eng/lib/wine/dxgi/gptk/x86_64-windows/d3d12.dll.stock"
  printf 'imported-gptk-d3d12\n' >"$eng/lib/wine/dxgi/gptk/x86_64-windows/d3d12.dll"
  printf 'imported-gptk-d3d12core\n' >"$eng/lib/wine/dxgi/gptk/x86_64-windows/d3d12core.dll"
  ln -sf ../../../../external/gptk-import/libd3dshared.dylib "$eng/lib/wine/dxgi/gptk/x86_64-unix/d3d12.so"
  FX_RC=0
  SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 /bin/bash -c '
    set -euo pipefail; CREATED=""; RES="$1"; . "$RES/som-lib.sh"; RES="$1"; load_settings
    install_engine; install_mullion "$(mullion_wanted)"
  ' - "$r" >"$d/out2.txt" 2>&1 || FX_RC=$?
  check "engine-update: same-engine reinstall updates d9mt bridge, upgrades bundled Mullion, restores stock gptk, keeps dxmt .stock ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$r/d9mt/winemetal.so" "$eng/lib/wine/x86_64-unix/winemetal.so" && cmp -s "$r/mullion/x86_64-unix/winemetal.so" "$eng/lib/wine/dxgi/dxmt/x86_64-unix/winemetal.so" && cmp -s "$r/mullion/x86_64-windows/d3d12.dll" "$eng/lib/wine/dxgi/dxmt/x86_64-windows/d3d12.dll" && cmp -s "$r/mullion/x86_64-windows/d3d12core.dll" "$som/prefix/drive_c/windows/system32/d3d12core.dll" && cmp -s "$src/lib/wine/dxgi/dxmt/x86_64-windows/d3d11.dll" "$eng/lib/wine/dxgi/dxmt/x86_64-windows/d3d11.dll.stock" && cmp -s "$src/lib/wine/dxgi/gptk/x86_64-windows/d3d12.dll" "$eng/lib/wine/dxgi/gptk/x86_64-windows/d3d12.dll" && [ ! -e "$eng/lib/wine/dxgi/gptk/x86_64-windows/d3d12core.dll" ] && [ ! -e "$eng/lib/external/gptk-import" ] && [ "$(readlink "$eng/lib/wine/dxgi/gptk/x86_64-unix/d3d12.so")" = ../../../../external/libd3dshared.dylib ]'

  # 3. Negative controls: engine archive missing dxgi/dxmt or dxgi/gptk is refused before replacing $ENG
  local bad_src="$d/eng-bad"
  cp -R "$d/eng-src" "$bad_src"
  rm -f "$bad_src/wine/lib/wine/dxgi/dxmt/x86_64-windows/d3d11.dll"
  bad_txz="$d/engine-nodxmt.tar.xz"
  tar -cJf "$bad_txz" -C "$bad_src" wine
  bad_sha=$(shasum -a 256 "$bad_txz" | cut -d' ' -f1)
  bad_size=$(wc -c <"$bad_txz" | tr -d ' ')
  cp "$bad_txz" "$root/home/Library/Caches/SWTOR on Mac/downloads/${bad_txz##*/}"
  cp "$r/som-lib.sh" "$r/som-bad.sh"
  sed -i.bak \
    -e "s|^ENGINE_URL=.*|ENGINE_URL=https://example.invalid/${bad_txz##*/}|" \
    -e "s|^ENGINE_SIZE=.*|ENGINE_SIZE=$bad_size|" \
    -e "s|^ENGINE_SHA256=.*|ENGINE_SHA256=$bad_sha|" "$r/som-bad.sh"
  FX_RC=0
  SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 /bin/bash -c '
    set -euo pipefail; CREATED=""; RES="$1"; . "$RES/som-bad.sh"; RES="$1"; load_settings; install_engine
  ' - "$r" >"$d/out3.txt" 2>&1 || FX_RC=$?
  check "engine-update: control: engine archive missing dxgi/dxmt file is refused, existing engine kept ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && grep -q "does not match the expected build" "$d/out3.txt" && cmp -s "$r/d9mt/winemetal.so" "$eng/lib/wine/x86_64-unix/winemetal.so" && cmp -s "$r/mullion/x86_64-windows/d3d12.dll" "$eng/lib/wine/dxgi/dxmt/x86_64-windows/d3d12.dll"'

  rm -rf "$bad_src"
  cp -R "$d/eng-src" "$bad_src"
  rm -f "$bad_src/wine/lib/wine/dxgi/gptk/x86_64-windows/d3d12.dll"
  bad_txz="$d/engine-nogptk.tar.xz"
  tar -cJf "$bad_txz" -C "$bad_src" wine
  bad_sha=$(shasum -a 256 "$bad_txz" | cut -d' ' -f1)
  bad_size=$(wc -c <"$bad_txz" | tr -d ' ')
  cp "$bad_txz" "$root/home/Library/Caches/SWTOR on Mac/downloads/${bad_txz##*/}"
  cp "$r/som-lib.sh" "$r/som-bad.sh"
  sed -i.bak \
    -e "s|^ENGINE_URL=.*|ENGINE_URL=https://example.invalid/${bad_txz##*/}|" \
    -e "s|^ENGINE_SIZE=.*|ENGINE_SIZE=$bad_size|" \
    -e "s|^ENGINE_SHA256=.*|ENGINE_SHA256=$bad_sha|" "$r/som-bad.sh"
  FX_RC=0
  SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 /bin/bash -c '
    set -euo pipefail; CREATED=""; RES="$1"; . "$RES/som-bad.sh"; RES="$1"; load_settings; install_engine
  ' - "$r" >"$d/out4.txt" 2>&1 || FX_RC=$?
  check "engine-update: control: engine archive missing dxgi/gptk file is refused, existing engine kept ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && grep -q "does not match the expected build" "$d/out4.txt" && cmp -s "$r/d9mt/winemetal.so" "$eng/lib/wine/x86_64-unix/winemetal.so" && cmp -s "$src/lib/wine/dxgi/gptk/x86_64-windows/d3d12.dll" "$eng/lib/wine/dxgi/gptk/x86_64-windows/d3d12.dll"'

  rm -rf "$bad_src"
  cp -R "$d/eng-src" "$bad_src"
  rm -f "$bad_src/wine/lib/external/libd3dshared.dylib"
  bad_txz="$d/engine-dangling-gptk.tar.xz"
  tar -cJf "$bad_txz" -C "$bad_src" wine
  bad_sha=$(shasum -a 256 "$bad_txz" | cut -d' ' -f1)
  bad_size=$(wc -c <"$bad_txz" | tr -d ' ')
  cp "$bad_txz" "$root/home/Library/Caches/SWTOR on Mac/downloads/${bad_txz##*/}"
  cp "$r/som-lib.sh" "$r/som-bad.sh"
  sed -i.bak \
    -e "s|^ENGINE_URL=.*|ENGINE_URL=https://example.invalid/${bad_txz##*/}|" \
    -e "s|^ENGINE_SIZE=.*|ENGINE_SIZE=$bad_size|" \
    -e "s|^ENGINE_SHA256=.*|ENGINE_SHA256=$bad_sha|" "$r/som-bad.sh"
  FX_RC=0
  SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 /bin/bash -c '
    set -euo pipefail; CREATED=""; RES="$1"; . "$RES/som-bad.sh"; RES="$1"; load_settings; install_engine
  ' - "$r" >"$d/out5.txt" 2>&1 || FX_RC=$?
  check "engine-update: control: engine archive with dangling gptk d3d12.so link (missing libd3dshared.dylib) is refused ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && grep -q "does not match the expected build" "$d/out5.txt" && cmp -s "$src/lib/external/libd3dshared.dylib" "$eng/lib/external/libd3dshared.dylib"'

  # 4. Same-engine reinstall rollback: active Mullion + SWTOR_DX12=1 in env; Mullion copy fails
  # halfway (after replacing d3d10core.dll, before winemetal.so) and then Wine setup fails ->
  # on_install_exit/restore_d9mt puts the whole dxgi/dxmt tree, .mullion and env back (no mix).
  # The cp shim writes a witness proving d3d10core.dll had already changed and .mullion was gone
  # before the injected failure triggered.
  local c3=3333333333333333333333333333333333333333
  cp "$eng/lib/wine/dxgi/dxmt/x86_64-windows/d3d10core.dll" "$d/v2-d3d10core.dll"
  cp "$eng/lib/wine/dxgi/dxmt/x86_64-unix/winemetal.so" "$d/v2-winemetal.so"
  cp "$eng/lib/wine/dxgi/dxmt/.mullion" "$d/v2-mullion.mark"
  cp "$som/prefix/drive_c/windows/system32/d3d12core.dll" "$d/v2-d3d12core.dll"
  printf 'SWTOR_DX12=1\nSWTOR_DX12_DRIVER=mullion\n# pre-install v2 env\n' >"$som/env"
  cp "$som/env" "$d/v2-env"
  for f in $mfiles; do printf 'mullion-%s-%s\n' "$c3" "$f" >"$r/mullion/$f"; done
  printf 'v0.5-alpha.3-3-g%s\ncommit: %s\ncodegen: airconv 125\n' "${c3:0:7}" "$c3" >"$r/mullion/VERSION"
  sed -i.bak -e "s|^MULLION_COMMIT=.*|MULLION_COMMIT=$c3|" "$r/som-lib.sh"
  mkdir -p "$d/rb-bin"
  cat >"$d/rb-bin/cp" <<'SH'
#!/bin/bash
# Fail copy of winemetal.so into dxgi/dxmt (when RB_FAIL=1), recording a witness that
# d3d10core.dll was already mutated and .mullion removed; strip macOS -c flag on Linux.
if [ "${RB_FAIL:-0}" = 1 ]; then
  for a in "$@"; do
    case "$a" in *dxgi/dxmt/x86_64-unix/winemetal.so*)
      if cmp -s "$RB_NEW_DLL" "$RB_ENG_DLL" && [ ! -e "$RB_MARK" ]; then
        echo mutated >"$RB_WITNESS"
      fi
      exit 1 ;;
    esac
  done
fi
if [ "$(uname -s)" != Darwin ]; then
  out=()
  for a in "$@"; do [ "$a" = -c ] || out+=("$a"); done
  exec /bin/cp "${out[@]}"
fi
exec /bin/cp "$@"
SH
  chmod 755 "$d/rb-bin/cp"
  rm -f "$d/rb-witness"
  FX_RC=0
  PATH="$d/rb-bin:$PATH" RB_FAIL=1 RB_WITNESS="$d/rb-witness" \
    RB_NEW_DLL="$r/mullion/x86_64-windows/d3d10core.dll" \
    RB_ENG_DLL="$eng/lib/wine/dxgi/dxmt/x86_64-windows/d3d10core.dll" \
    RB_MARK="$eng/lib/wine/dxgi/dxmt/.mullion" \
    SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 /bin/bash -c '
    set -euo pipefail
    RES="$1"; . "$RES/som-lib.sh"; RES="$1"; load_settings
    CREATED="" MOVED="" WRAPPER_PHASE="" FIRST_INSTALL="" UPGRADE="" D9MT_SAVED="" D3DX9_SAVED="" DXMT_SAVED=""
    trap on_install_exit EXIT
    backup_d9mt
    install_engine
    ( install_mullion "$(mullion_wanted)" ) || true
    # Simulate install_prefix failure before write_env
    exit 1
  ' - "$r" >"$d/out6.txt" 2>&1 || FX_RC=$?
  check "engine-update: same-engine reinstall rollback restores dxgi/dxmt, system32/d3d12core.dll, .mullion and env after halfway Mullion failure ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && [ -f "$d/rb-witness" ] && cmp -s "$d/v2-d3d10core.dll" "$eng/lib/wine/dxgi/dxmt/x86_64-windows/d3d10core.dll" && cmp -s "$d/v2-winemetal.so" "$eng/lib/wine/dxgi/dxmt/x86_64-unix/winemetal.so" && cmp -s "$d/v2-d3d12core.dll" "$som/prefix/drive_c/windows/system32/d3d12core.dll" && cmp -s "$d/v2-mullion.mark" "$eng/lib/wine/dxgi/dxmt/.mullion" && cmp -s "$d/v2-env" "$som/env"'

  # 4b. Late failure after install_mullion succeeds with c3 (overwriting system32/d3d12core.dll):
  # restore_d9mt puts v2's system32/d3d12core.dll, dxgi/dxmt, .mullion and env back byte-for-byte.
  rm -f "$d/rb-core-witness"
  FX_RC=0
  PATH="$d/rb-bin:$PATH" RB_FAIL=0 SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 /bin/bash -c '
    set -euo pipefail
    RES="$1"; W="$2"; . "$RES/som-lib.sh"; RES="$1"; load_settings
    CREATED="" MOVED="" WRAPPER_PHASE="" FIRST_INSTALL="" UPGRADE="" D9MT_SAVED="" D3DX9_SAVED="" DXMT_SAVED=""
    trap on_install_exit EXIT
    backup_d9mt
    install_engine
    install_mullion "$(mullion_wanted)"
    # Witness that install_mullion overwrote system32/d3d12core.dll with c3 before failure
    if cmp -s "$RES/mullion/x86_64-windows/d3d12core.dll" "$SOM/$MULLION_CORE_REL"; then
      echo overwritten >"$W"
    fi
    # Simulate a later install step failing
    exit 1
  ' - "$r" "$d/rb-core-witness" >"$d/out6b.txt" 2>&1 || FX_RC=$?
  check "engine-update: late failure after install_mullion overwrites system32/d3d12core.dll restores v2 d3d12core.dll byte-for-byte ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && [ -f "$d/rb-core-witness" ] && cmp -s "$d/v2-d3d12core.dll" "$som/prefix/drive_c/windows/system32/d3d12core.dll" && cmp -s "$d/v2-d3d10core.dll" "$eng/lib/wine/dxgi/dxmt/x86_64-windows/d3d10core.dll" && cmp -s "$d/v2-mullion.mark" "$eng/lib/wine/dxgi/dxmt/.mullion" && cmp -s "$d/v2-env" "$som/env"'

  # 4c. Late failure when no system32/d3d12core.dll existed before: install_mullion adds c3's
  # system32/d3d12core.dll, then a later step fails -> restore_d9mt removes system32/d3d12core.dll.
  rm -f "$som/prefix/drive_c/windows/system32/d3d12core.dll" "$d/rb-core-added-witness"
  FX_RC=0
  PATH="$d/rb-bin:$PATH" RB_FAIL=0 SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 /bin/bash -c '
    set -euo pipefail
    RES="$1"; W="$2"; . "$RES/som-lib.sh"; RES="$1"; load_settings
    CREATED="" MOVED="" WRAPPER_PHASE="" FIRST_INSTALL="" UPGRADE="" D9MT_SAVED="" D3DX9_SAVED="" DXMT_SAVED=""
    trap on_install_exit EXIT
    backup_d9mt
    install_engine
    install_mullion "$(mullion_wanted)"
    # Witness that install_mullion added c3 system32/d3d12core.dll where none existed before
    if cmp -s "$RES/mullion/x86_64-windows/d3d12core.dll" "$SOM/$MULLION_CORE_REL"; then
      echo added >"$W"
    fi
    # Simulate a later install step failing
    exit 1
  ' - "$r" "$d/rb-core-added-witness" >"$d/out6c.txt" 2>&1 || FX_RC=$?
  check "engine-update: late failure after install_mullion adds system32/d3d12core.dll where none existed removes it on rollback ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && [ -f "$d/rb-core-added-witness" ] && [ ! -e "$som/prefix/drive_c/windows/system32/d3d12core.dll" ] && cmp -s "$d/v2-d3d10core.dll" "$eng/lib/wine/dxgi/dxmt/x86_64-windows/d3d10core.dll" && cmp -s "$d/v2-mullion.mark" "$eng/lib/wine/dxgi/dxmt/.mullion" && cmp -s "$d/v2-env" "$som/env"'

  # 5. Late same-engine reinstall failure with active GPTK import: install_engine runs gptk_restore
  # (deleting gptk-import) and write_env clears SWTOR_DX12_LIBD3DSHARED, then a late step fails ->
  # rollback restores dxgi/gptk, external/gptk-import AND env together (no dangling library path)
  mkdir -p "$eng/lib/external/gptk-import"
  printf 'imported-libd3dshared\n' >"$eng/lib/external/gptk-import/libd3dshared.dylib"
  printf 'version=4.0b3\nimage=test\nadded=d3d12core\n' >"$eng/lib/external/gptk-import/IMPORTED"
  cp "$eng/lib/wine/dxgi/gptk/x86_64-windows/d3d12.dll" "$eng/lib/wine/dxgi/gptk/x86_64-windows/d3d12.dll.stock"
  printf 'imported-gptk-d3d12\n' >"$eng/lib/wine/dxgi/gptk/x86_64-windows/d3d12.dll"
  printf 'imported-gptk-d3d12core\n' >"$eng/lib/wine/dxgi/gptk/x86_64-windows/d3d12core.dll"
  ln -sf ../../../../external/gptk-import/libd3dshared.dylib "$eng/lib/wine/dxgi/gptk/x86_64-unix/d3d12.so"
  printf 'dx12=on\ndx12driver=gptk\nrawmouse=off\nphyskeys=off\nnativefs=off\n' >"$som/settings.conf"
  printf 'SWTOR_DX12=1\nSWTOR_DX12_DRIVER=gptk\nSWTOR_DX12_LIBD3DSHARED="%s/lib/external/gptk-import/libd3dshared.dylib"\n' "$eng" >"$som/env"
  cp "$som/env" "$d/gptk-env.before"
  rm -f "$d/gptk-witness"
  FX_RC=0
  PATH="$d/rb-bin:$PATH" RB_FAIL=0 SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 /bin/bash -c '
    set -euo pipefail
    RES="$1"; W="$2"; . "$RES/som-lib.sh"; RES="$1"; load_settings
    CREATED="" MOVED="" WRAPPER_PHASE="" FIRST_INSTALL="" UPGRADE="" D9MT_SAVED="" D3DX9_SAVED="" DXMT_SAVED=""
    trap on_install_exit EXIT
    backup_d9mt
    install_engine
    write_env
    # Witness that gptk_restore deleted gptk-import and write_env cleared SWTOR_DX12_LIBD3DSHARED
    if [ ! -e "$ENG/lib/external/gptk-import" ] && ! grep -q SWTOR_DX12_LIBD3DSHARED "$SOM/env"; then
      echo cleared >"$W"
    fi
    # Simulate late failure (e.g., install_gamemode) after write_env
    exit 1
  ' - "$r" "$d/gptk-witness" >"$d/out7.txt" 2>&1 || FX_RC=$?
  check "engine-update: late same-engine reinstall failure restores dxgi/gptk, gptk-import and env together ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && [ -f "$d/gptk-witness" ] && cmp -s "$d/gptk-env.before" "$som/env" && [ -f "$eng/lib/external/gptk-import/libd3dshared.dylib" ] && [ -f "$eng/lib/external/gptk-import/IMPORTED" ] && [ -f "$eng/lib/wine/dxgi/gptk/x86_64-windows/d3d12core.dll" ] && [ "$(readlink "$eng/lib/wine/dxgi/gptk/x86_64-unix/d3d12.so")" = ../../../../external/gptk-import/libd3dshared.dylib ]'

  # 6. Release install over a dev build with carried-over dx12=on and dx12driver=gptk: restores
  # stock gptk, installs bundled Mullion (mullion_wanted=on), and writes mullion-mtl3 + dxgi=dxmt
  FX_RC=0
  PATH="$d/rb-bin:$PATH" RB_FAIL=0 SWTOR_ON_MAC_ROOT="$root" SWTOR_ON_MAC_MACOS_VERSION=26.4 /bin/bash -c '
    set -euo pipefail
    RES="$1"; . "$RES/som-lib.sh"; RES="$1"; load_settings
    CREATED=""
    install_engine
    install_mullion "$(mullion_wanted)"
    write_env
  ' - "$r" >"$d/out8.txt" 2>&1 || FX_RC=$?
  check "engine-update: release install over dev dx12driver=gptk installs bundled Mullion and writes mullion-mtl3 + dxgi=dxmt ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ ! -e "$eng/lib/external/gptk-import" ] && cmp -s "$r/mullion/x86_64-windows/d3d12.dll" "$eng/lib/wine/dxgi/dxmt/x86_64-windows/d3d12.dll" && cmp -s "$r/mullion/x86_64-windows/d3d12core.dll" "$som/prefix/drive_c/windows/system32/d3d12core.dll" && grep -qx SWTOR_DX12=1 "$som/env" && grep -qx SWTOR_DX12_DRIVER=mullion-mtl3 "$som/env" && ( set -a; . "$som/env"; set +a; printf "%s\n" "$WINE_COMPATDB" ) | piped -x "name=swtor-dx12;exe=swtor_RC2.exe;dxgi=dxmt" && ! grep -q SWTOR_DX12_LIBD3DSHARED "$som/env"'
}
