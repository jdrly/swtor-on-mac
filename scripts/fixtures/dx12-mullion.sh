# shellcheck shell=bash
# DirectX 12 on Mullion: som.sh's install_mullion from bundled Resources/mullion/ on a planted
# install, in a sandbox root of its own, without the app's window, Wine or a game start. The
# engine's dxmt tree is the real one, unpacked from the pinned engine archive (downloaded once
# into the repository's .cache/<sha256>/, as scripts/test-sandbox.sh keeps it). Mullion's
# bundled files are stand-ins in the layout of my fork's builds (x86_64-windows/, x86_64-unix/,
# VERSION), pinned in the test's copy of som.sh; the real pin is checked by
# scripts/check-mullion-pin.sh. Fixture group dx12-mullion (scripts/test-fixtures.sh), and
# scripts/test-sandbox.sh's section 17b. Sourced; check and its counters come from lib.sh.

# fx_dxm_cached <url> <sha256>: the path of the verified download in the shared host cache
fx_dxm_cached() {
  # shellcheck source=scripts/cache-env.sh
  command -v som_fetch_verified >/dev/null 2>&1 || . "$REPO/scripts/cache-env.sh"
  som_fetch_verified "$1" "$2" "" "$REPO"
}
fx_dxm_val() { sed -n "/^$1=/{s/^$1=//p;q;}" "$2"; }
# fx_dxm [som.sh's arguments]: the release build's som.sh in the planted sandbox (or the one in
# FX_DXM_RES, a Resources folder); FX_RC its exit status, $FX_DXM_D/out.txt what it printed.
# With FX_DXM_CP_FAIL=<file name>, a cp that copies part of that file and fails, as on a full
# disk, comes first on the PATH.
fx_dxm() {
  local path=$PATH
  [ -z "${FX_DXM_CP_FAIL:-}" ] || path="$FX_DXM_D/failcp:$PATH"
  FX_RC=0
  PATH="$path" FX_FAIL="${FX_DXM_CP_FAIL:-}" SWTOR_ON_MAC_ROOT="$FX_DXM_D/root" \
    "${FX_DXM_RES:-$FX_DXM_D/app/Resources}/som.sh" "$@" >"$FX_DXM_D/out.txt" 2>&1 || FX_RC=$?
}
# fx_dxm_dev [som.sh's arguments]: the development build's som.sh in the same planted sandbox
fx_dxm_dev() { FX_DXM_RES="$FX_DXM_D/app-dev/Resources" fx_dxm "$@"; }
# fx_dxm_nf <exe> <y|n>: NativeFullscreen is that under AppDefaults\<exe>\Mac Driver in the
# planted prefix's user.reg
fx_dxm_nf() {
  K="[Software\\\\Wine\\\\AppDefaults\\\\$1\\\\Mac Driver]" V="\"NativeFullscreen\"=\"$2\"" awk '
    BEGIN { k = ENVIRON["K"]; v = ENVIRON["V"] }
    index($0, "[") == 1 { inkey = (substr($0, 1, length(k)) == k && substr($0, length(k) + 1, 1) == " ") }
    inkey && $0 == v { found = 1 }
    END { exit !found }' "$FX_DXM_SOM/prefix/user.reg"
}
# fx_dxm_env <variable>: its value in the planted env, or <unset>
fx_dxm_env() { ( set -a; . "$FX_DXM_SOM/env"; set +a; eval "printf '%s' \"\${$1-<unset>}\"" ); }
# fx_dxm_stock: the tree is the engine's own, byte for byte as unpacked: the same names (but the
# .stock copies, and the <name>.new.<pid> a copy that the tests make fail leaves), the same files,
# the link to the main tree's winemetal.so; no Mullion file, no system32/d3d12core.dll and no mark
fx_dxm_stock() {
  local f
  [ ! -e "$FX_DXM_CORE" ] || return 1
  [ "$(cd "$FX_DXM_ORIG" && find . | sort)" = "$(cd "$FX_DXM_T" && find . ! -name '*.stock' ! -name '*.new.*' | sort)" ] || return 1
  (cd "$FX_DXM_ORIG" && find . -type f) | while read -r f; do cmp -s "$FX_DXM_ORIG/$f" "$FX_DXM_T/$f" || exit 1; done || return 1
  [ "$(readlink "$FX_DXM_T/x86_64-unix/winemetal.so")" = ../../../x86_64-unix/winemetal.so ]
}
# fx_dxm_id <dir>: the payload mark som.sh's mullion_id() computes for that bundle dir
fx_dxm_id() {
  local s=$1 f h
  h=$(for f in VERSION $FX_DXM_FILES; do printf '%s  %s\n' "$(shasum -a 256 "$s/$f" | cut -d' ' -f1)" "$f"; done | shasum -a 256 | cut -d' ' -f1)
  echo "bundle-$h"
}
# fx_dxm_mullion: the tree has the bundled build's files, its own winemetal.so in place of the
# link, its d3d12core.dll in prefix system32, the mark (its payload bundle-<sha256>), no file of
# the earlier pin
fx_dxm_mullion() {
  local f want="${1:-$(fx_dxm_id "$FX_DXM_REL")}"
  for f in $FX_DXM_FILES; do cmp -s "$FX_DXM_REL/$f" "$FX_DXM_T/$f" || return 1; done
  cmp -s "$FX_DXM_REL/x86_64-windows/d3d12core.dll" "$FX_DXM_CORE" || return 1
  for f in nvapi64.dll nvngx.dll; do [ ! -e "$FX_DXM_T/x86_64-windows/$f" ] || return 1; done
  [ ! -L "$FX_DXM_T/x86_64-unix/winemetal.so" ] && [ "$(sed -n 1p "$FX_DXM_T/.mullion")" = "$want" ]
}
# fx_dxm_bundle <dir> <commit> [<codegen>]: a stand-in bundled Resources/mullion/ for that commit
fx_dxm_bundle() {
  local s=$1 f
  rm -rf "$s"
  mkdir -p "$s/x86_64-windows" "$s/x86_64-unix"
  for f in $FX_DXM_FILES; do echo "stand-in $f of $2" >"$s/$f"; done
  printf 'v0.5-alpha.3-1-g%s\ncommit: %s\ncodegen: %s\ntoolchain: a stand-in\n' "${2:0:7}" "$2" "${3:-airconv 103}" >"$s/VERSION"
}
# fx_dxm_pin <dir> <commit>: the test's som.sh pins that bundled build of that commit
fx_dxm_pin() {
  # shellcheck disable=SC2086 # (FX_DXM_FILES holds paths)
  FX_DXM_SHA=$(cd "$1" && shasum -a 256 VERSION $FX_DXM_FILES | shasum -a 256 | cut -d' ' -f1)
  sed -i.bak -e "s/^MULLION_COMMIT=.*/MULLION_COMMIT=$2/" \
    -e "s/^MULLION_SHA256=.*/MULLION_SHA256=$FX_DXM_SHA/" \
    -e "s|^MULLION_TITLE=.*|MULLION_TITLE=\"Mullion (jdrly/mullion ${2:0:7})\"|" "$FX_DXM_D/app/Resources/som.sh"
}
# fx_dxm_upstream: the tree as Mullion v0.5-alpha.3, the pin before my fork's, left it: the
# engine's files kept as .stock, its nine files (the NVIDIA shims too) over the tree's, its mark
fx_dxm_upstream() {
  local f
  for f in d3d10core.dll d3d11.dll dxgi.dll winemetal.dll; do
    cp "$FX_DXM_ORIG/x86_64-windows/$f" "$FX_DXM_T/x86_64-windows/$f.stock"
  done
  rm -f "$FX_DXM_T/x86_64-unix/winemetal.so"
  for f in $FX_DXM_FILES x86_64-windows/nvapi64.dll x86_64-windows/nvngx.dll; do echo "v0.5-alpha.3's $f" >"$FX_DXM_T/$f"; done
  echo b743f2ffcd88392e91f1b52e007137ce897c0ffc4e3376d17218da075b5c646c >"$FX_DXM_T/.mullion"
}

# fx_dxm_kept: the engine's own files Mullion replaces are kept next to them as .stock
fx_dxm_kept() {
  local f
  for f in d3d10core.dll d3d11.dll dxgi.dll winemetal.dll; do
    cmp -s "$FX_DXM_ORIG/x86_64-windows/$f" "$FX_DXM_T/x86_64-windows/$f.stock" || return 1
  done
}

# fx_dx12_mullion_start <folder>: Mullion's switches at the game's start, through the wrapper on
# the planted install of scripts/fixtures/dx12.sh's fx_dx12 (its helpers and stand-in engine;
# called at its end). Its engine has no dxmt tree: the mark stands for an installed Mullion.
fx_dx12_mullion_start() {
  local d=$1 t logs dfiles mfiles f mid win='C:\swtor\retailclient\swtor.exe'
  t="$FX_DX12_SOM/engine/lib/wine/dxgi/dxmt"
  # shellcheck disable=SC2034 # (used in check's eval strings)
  logs="$d/root/home/Library/Logs/SWTOR on Mac"
  # (the driver first, with DirectX 12 off: Mullion not wanted yet, so its mark stays)
  fx_dx12_som dev set dx12 off
  fx_dx12_som dev set dx12driver mullion
  mfiles=$(sed -n '/^MULLION_FILES="/,/"$/p' "$d/dev/som.sh" | tr -d '"' | sed 's/^MULLION_FILES=//')
  mkdir -p "$d/dev/mullion/x86_64-windows" "$d/dev/mullion/x86_64-unix" "$t/x86_64-windows" "$t/x86_64-unix" \
    "$FX_DX12_SOM/prefix/drive_c/windows/system32"
  for f in $mfiles; do echo "stand-in $f" >"$d/dev/mullion/$f"; done
  printf 'v0.5-alpha.3-1-g1111111\ncommit: %s\ncodegen: airconv 103\n' "$(sed -n 's/^MULLION_COMMIT=//p' "$d/dev/som.sh")" >"$d/dev/mullion/VERSION"
  rm -rf "$d/release/mullion" && cp -R "$d/dev/mullion" "$d/release/mullion"
  mid="bundle-$(for f in VERSION $mfiles; do printf '%s  %s\n' "$(shasum -a 256 "$d/dev/mullion/$f" | cut -d' ' -f1)" "$f"; done | shasum -a 256 | cut -d' ' -f1)"
  { echo "$mid"; echo "v0.5-alpha.3-1-g1111111, codegen airconv 103"; } >"$t/.mullion"
  cp "$d/dev/mullion/x86_64-windows/d3d12core.dll" "$FX_DX12_SOM/prefix/drive_c/windows/system32/d3d12core.dll"
  rm -f "$t/x86_64-windows/d3d12.dll" "$t/x86_64-unix/winemetal.so"
  printf 'Mullion d3d12' >"$t/x86_64-windows/d3d12.dll"; printf 'Mullion bridge' >"$t/x86_64-unix/winemetal.so"
  # (the driver files line as session-report.sh reads it: each file's first 12 hex digits)
  # shellcheck disable=SC2034 # (used in check's eval strings)
  dfiles="d3d12.dll $(printf 'Mullion d3d12' | shasum -a 256 | cut -c1-12), winemetal.so $(printf 'Mullion bridge' | shasum -a 256 | cut -c1-12)"
  fx_dx12_som dev set dx12 on
  fx_dx12_game "$win"
  check "dx12 mullion: the game as swtor_RC2.exe, Mullion's logs, flight record and trace log into the log folder, Metal 4 left to Mullion ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(sed -n 1p "$FX_DX12_W/args")" = "C:\\swtor\\retailclient\\swtor_RC2.exe" ] && [ "$(fx_dx12_seen MULLION_LOG_PATH)/$(fx_dx12_seen MULLION_DIAG_PATH)/$(fx_dx12_seen MULLION_TRACE_DIR)/$(fx_dx12_seen MULLION_D3D12_METAL4)" = "$logs/$logs/$logs/<unset>" ]'
  check "dx12 mullion: wine.log names the dxmt tree's files in session-report.sh's form, in its first 12 lines, in place of d9mt's" \
    eval 'head -n 12 "$logs/wine.log" | piped -x "SWTOR on Mac driver files: $dfiles" && ! grep -q "d9mt files" "$logs/wine.log" && ! grep -qF "$d" "$logs/wine.log"'
  check "dx12 mullion: Debug Logging on (a development build's default): the session header, STATS and DIAG MEM for the game, no Mullion options ($FX_RC)" \
    eval 'grep -qx debug=on "$FX_DX12_SOM/settings.conf" && [ "$(fx_dx12_seen MULLION_SESSION_HEADER)/$(fx_dx12_seen MULLION_STATS)/$(fx_dx12_seen MULLION_MEMSTATS)/$(fx_dx12_seen MULLION_CONFIG)" = "1/1/1/<unset>" ] && ! grep -q MULLION_CONFIG "$FX_DX12_SOM/env"'
  check "dx12 mullion: wine.log names the driver, its tree, the switches set and the build (the pin, its VERSION from the mark)" \
    eval 'grep -qx "SWTOR on Mac DirectX 12: swtor_RC2.exe, driver mullion (dxgi=dxmt), MULLION_SESSION_HEADER=1, MULLION_STATS=1, MULLION_MEMSTATS=1, $(sed -n "s/^MULLION_TITLE=//p" "$d/dev/som.sh" | tr -d \"), v0.5-alpha.3-1-g1111111, codegen airconv 103" "$logs/wine.log"'
  # the DirectX 12 Frame Rate Limit: Mullion's option in env's one MULLION_CONFIG line
  fx_dx12_som dev set dx12fps 45
  fx_dx12_game "$win"
  check "dx12 mullion: dx12fps 45: one MULLION_CONFIG line in env, the game gets it, wine.log names it ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(grep -c "^MULLION_CONFIG=" "$FX_DX12_SOM/env")" = 1 ] && [ "$(fx_dx12_seen MULLION_CONFIG)" = "d3d12.preferredMaxFrameRate=45" ] && grep -q "^SWTOR on Mac DirectX 12: swtor_RC2.exe, driver mullion (dxgi=dxmt), MULLION_SESSION_HEADER=1, MULLION_STATS=1, MULLION_MEMSTATS=1, MULLION_CONFIG=d3d12.preferredMaxFrameRate=45, Mullion " "$logs/wine.log"'
  # fork #55's checklist sets its arms by hand in d9mt-ab.env, which env reads after the
  # settings: every variable its arms use, written as it tells Jan to, reaches the game, and its
  # MULLION_CONFIG wins over the DirectX 12 Frame Rate Limit's. Debug Logging off, so the
  # wrapper sets no MULLION_STATS or MULLION_SESSION_HEADER of its own: those come from the file
  fx_dx12_som dev set debug off
  printf '%s\n' MTL_HUD_ENABLED=1 MULLION_LOG_LEVEL=info MULLION_STATS=1 MULLION_SESSION_HEADER=1 \
    'MULLION_CONFIG="d3d12.preferredMaxFrameRate=60"' MULLION_SYNC_INTERVAL=1 MULLION_FPS_CAP=40 MULLION_PACE=wait MULLION_DISPLAY_SYNC=1 >"$FX_DX12_SOM/d9mt-ab.env"
  fx_dx12_game "$win"
  check "dx12 mullion: the checklist's d9mt-ab.env: the game gets each variable, its MULLION_CONFIG over Settings' 45, wine.log names that one ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_dx12_seen MTL_HUD_ENABLED)/$(fx_dx12_seen MULLION_LOG_LEVEL)/$(fx_dx12_seen MULLION_STATS)/$(fx_dx12_seen MULLION_SESSION_HEADER)/$(fx_dx12_seen MULLION_CONFIG)" = "1/info/1/1/d3d12.preferredMaxFrameRate=60" ] && [ "$(fx_dx12_seen MULLION_SYNC_INTERVAL)/$(fx_dx12_seen MULLION_FPS_CAP)/$(fx_dx12_seen MULLION_PACE)/$(fx_dx12_seen MULLION_DISPLAY_SYNC)" = 1/40/wait/1 ] && grep -q "^SWTOR on Mac DirectX 12: .*, MULLION_CONFIG=d3d12.preferredMaxFrameRate=60, Mullion " "$logs/wine.log" && ! grep -q "preferredMaxFrameRate=45" "$logs/wine.log"'
  rm -f "$FX_DX12_SOM/d9mt-ab.env"
  fx_dx12_som dev set debug on
  rm -f "$FX_DX12_W/seen"
  "$FX_DX12_W/bin/wine64-preloader" "$FX_DX12_W/bin/wine64" 'C:\windows\system32\reg.exe' query 'HKCU\Software' >/dev/null 2>&1
  check "dx12 mullion: another Wine start gets none of the game's Mullion switches" \
    eval '[ "$(fx_dx12_seen MULLION_SESSION_HEADER)/$(fx_dx12_seen MULLION_STATS)/$(fx_dx12_seen MULLION_MEMSTATS)/$(fx_dx12_seen MULLION_LOG_PATH)/$(fx_dx12_seen MULLION_TRACE_DIR)" = "<unset>/<unset>/<unset>/<unset>/<unset>" ]'
  fx_dx12_som release set dx12fps 60
  check "dx12 mullion: release build on macOS 26.4+: set dx12fps 60 succeeds and forces mullion-mtl3 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -qx dx12fps=60 "$FX_DX12_SOM/settings.conf" && [ "$(fx_dx12_env SWTOR_DX12_DRIVER)" = mullion-mtl3 ] && grep -qx "MULLION_CONFIG=\"d3d12.preferredMaxFrameRate=60\"" "$FX_DX12_SOM/env"'
  SWTOR_ON_MAC_MACOS_VERSION=26.3 fx_dx12_som release set dx12fps 30
  check "dx12 mullion: macOS 26.3: set dx12fps refused, settings.conf unchanged ($FX_RC)" \
    eval '[ "$FX_RC" = 1 ] && grep -q "^@error DirectX 12 requires macOS 26.4 or later" "$FX_DX12_D/out.txt" && grep -qx dx12fps=60 "$FX_DX12_SOM/settings.conf"'
  fx_dx12_som dev set dx12fps off
  fx_dx12_game "$win"
  check "dx12 mullion: dx12fps off: no MULLION_CONFIG in env or for the game ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && ! grep -q MULLION_CONFIG "$FX_DX12_SOM/env" && [ "$(fx_dx12_seen MULLION_CONFIG)" = "<unset>" ]'
  check "dx12 mullion: without d9mt-ab.env the app sets none of fork #55's pacing switches, the build's defaults" \
    eval '[ "$(fx_dx12_seen MULLION_SYNC_INTERVAL)/$(fx_dx12_seen MULLION_FPS_CAP)/$(fx_dx12_seen MULLION_PACE)/$(fx_dx12_seen MULLION_DISPLAY_SYNC)" = "<unset>/<unset>/<unset>/<unset>" ] && ! grep -qE "MULLION_(SYNC_INTERVAL|FPS_CAP|PACE|DISPLAY_SYNC)" "$FX_DX12_SOM/env"'
  # Debug Logging off: none of the fork's diagnostic switches
  fx_dx12_som dev set debug off
  fx_dx12_game "$win"
  check "dx12 mullion: Debug Logging off: no session header, STATS or DIAG MEM for the game, none named in wine.log ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_dx12_seen MULLION_SESSION_HEADER)/$(fx_dx12_seen MULLION_STATS)/$(fx_dx12_seen MULLION_MEMSTATS)" = "<unset>/<unset>/<unset>" ] && grep -q "^SWTOR on Mac DirectX 12: swtor_RC2.exe, driver mullion (dxgi=dxmt), Mullion " "$logs/wine.log"'
  fx_dx12_som dev set debug on
  fx_dx12_som dev set dx12driver mullion-mtl3
  fx_dx12_game "$win"
  check "dx12 mullion-mtl3: MULLION_D3D12_METAL4=0 for the game, named in wine.log, no D3DMetal switch ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_dx12_seen MULLION_D3D12_METAL4)/$(fx_dx12_seen D3DM_MTL4)" = "0/<unset>" ] && grep -q "^SWTOR on Mac DirectX 12: swtor_RC2.exe, driver mullion-mtl3 (dxgi=dxmt), MULLION_D3D12_METAL4=0, MULLION_SESSION_HEADER=1, MULLION_STATS=1, MULLION_MEMSTATS=1, Mullion " "$logs/wine.log"'
  # no swtor_RC2.exe next to swtor.exe: swtor.exe runs on d9mt, so wine.log names d9mt's files
  mv "$FX_DX12_SOM/prefix/drive_c/swtor/retailclient/swtor_RC2.exe" "$d/swtor_RC2.exe.away"
  fx_dx12_game "$win"
  mv "$d/swtor_RC2.exe.away" "$FX_DX12_SOM/prefix/drive_c/swtor/retailclient/swtor_RC2.exe"
  check "dx12 mullion: no swtor_RC2.exe: swtor.exe with no Mullion switch, d9mt's files line, no driver files line ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(sed -n 1p "$FX_DX12_W/args")" = "$win" ] && [ "$(fx_dx12_seen MULLION_LOG_PATH)/$(fx_dx12_seen MULLION_DIAG_PATH)/$(fx_dx12_seen MULLION_TRACE_DIR)" = "<unset>/<unset>/<unset>" ] && grep -q "^SWTOR on Mac d9mt files: d3d9\.dll missing, winemetal\.so missing$" "$logs/wine.log" && ! grep -q "driver files" "$logs/wine.log"'
  fx_dx12_som dev set dx12fps 30
  fx_dx12_som dev set dx12driver gptk
  fx_dx12_game "$win"
  check "dx12 mullion: back on D3DMetal: no Mullion switch or option (a frame rate limit set), the mark and system32/d3d12core.dll gone, d9mt's files line ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_dx12_seen MULLION_LOG_PATH)/$(fx_dx12_seen MULLION_TRACE_DIR)/$(fx_dx12_seen MULLION_D3D12_METAL4)/$(fx_dx12_seen MULLION_SESSION_HEADER)/$(fx_dx12_seen MULLION_STATS)/$(fx_dx12_seen MULLION_MEMSTATS)/$(fx_dx12_seen MULLION_CONFIG)" = "<unset>/<unset>/<unset>/<unset>/<unset>/<unset>/<unset>" ] && ! grep -q MULLION_CONFIG "$FX_DX12_SOM/env" && [ ! -e "$t/.mullion" ] && [ ! -e "$FX_DX12_SOM/prefix/drive_c/windows/system32/d3d12core.dll" ] && grep -q "^SWTOR on Mac d9mt files: " "$logs/wine.log" && ! grep -q "driver files" "$logs/wine.log"'
  fx_dx12_som dev set dx12fps off
  fx_dx12_som dev set dx12 off
}

# fx_dx12_mullion <app> <folder>
fx_dx12_mullion() {
  local app=$1 d=$2 r engine e f c1=1111111111111111111111111111111111111111 c2=2222222222222222222222222222222222222222
  FX_DXM_D=$d
  r="$app/Contents/Resources"
  FX_DXM_FILES=$(sed -n '/^MULLION_FILES="/,/"$/p' "$r/som.sh" | tr -d '"' | sed 's/^MULLION_FILES=//')
  engine=$(fx_dxm_cached "$(fx_dxm_val ENGINE_URL "$r/som.sh")" "$(fx_dxm_val ENGINE_SHA256 "$r/som.sh")") || true
  check "dx12-mullion: the pinned engine archive is at hand" test -n "$engine"
  [ -n "$engine" ] || return 0

  # a release build's Resources (the app's som.sh, channel=release, bundled Resources/mullion)
  # and a planted install: the manifest, the engine's mark, its real dxmt tree, a stand-in for
  # d9mt's bridge in the main tree, a prefix registry
  mkdir -p "$d/app/Resources/d9mt" "$d/orig"
  cp "$r/som.sh" "$r/dxvk.conf" "$d/app/Resources/"
  # (the app's Mac driver build, for Native fullscreen)
  cp -R "$r/wine" "$d/app/Resources/"
  cp "$r/d9mt/VERSION" "$d/app/Resources/d9mt/"
  printf 'version=0.1.11\nchannel=release\n' >"$d/app/Resources/app.properties"
  FX_DXM_SOM="$d/root/home/Library/Application Support/SWTOR on Mac"
  e="$FX_DXM_SOM/engine"
  FX_DXM_T="$e/lib/wine/dxgi/dxmt"
  FX_DXM_CORE="$FX_DXM_SOM/prefix/drive_c/windows/system32/d3d12core.dll"
  mkdir -p "$e/lib/wine/x86_64-unix" "$FX_DXM_SOM/prefix/drive_c/windows/system32"
  fx_dxm_val ENGINE_SHA256 "$r/som.sh" >"$e/.som-source"
  tar -xJf "$engine" -C "$d/orig" --strip-components 5 wine/lib/wine/dxgi/dxmt
  # (and its D3DMetal's Info.plist, which env names on a D3DMetal driver, and its own Mac
  # driver, which Native fullscreen swaps for the app's)
  tar -xJf "$engine" -C "$e" --strip-components 1 wine/lib/wine/dxgi/dxmt \
    wine/lib/external/D3DMetal.framework/Versions/A/Resources/Info.plist \
    wine/lib/wine/x86_64-unix/winemac.so wine/lib/wine/x86_64-windows/winemac.drv wine/lib/wine/i386-windows/winemac.drv
  FX_DXM_ORIG="$d/orig"
  echo "d9mt's bridge (a stand-in)" >"$e/lib/wine/x86_64-unix/winemetal.so"
  cp "$e/lib/wine/x86_64-unix/winemetal.so" "$d/bridge"
  # (with a key, as an install writes it: plutil reads a bare {} as OpenStep, which it can't
  # write back when Native fullscreen records the Mac driver in it)
  printf '{\n  "fixture": "dx12-mullion",\n  "version": "0.1.11",\n  "settings_sets": "yes"\n}\n' >"$FX_DXM_SOM/install-manifest.json"
  printf 'WINE REGISTRY Version 2\n' >"$FX_DXM_SOM/prefix/user.reg"
  # my fork's bundled build of c1, pinned; its VERSION's codegen line with characters env can't
  # hold between quotes, which the install leaves out
  FX_DXM_REL="$d/app/Resources/mullion"
  fx_dxm_bundle "$FX_DXM_REL" "$c1" 'airconv 103"$(x)`y`\'
  fx_dxm_pin "$FX_DXM_REL" "$c1"
  mkdir -p "$d/app-dev/Resources"
  cp "$d/app/Resources/som.sh" "$d/app-dev/Resources/som.sh"
  printf 'version=0.1.11-dev.1\nchannel=dev\n' >"$d/app-dev/Resources/app.properties"
  ln -s "$d/app/Resources/d9mt" "$d/app/Resources/wine" "$d/app/Resources/dxvk.conf" "$d/app/Resources/mullion" "$d/app-dev/Resources/"
  mkdir -p "$d/failcp"
  printf '#!/bin/bash\ncase "$2" in */"$FX_FAIL".new.*) head -c 1000 "$1" >"$2"; exit 1 ;; esac\nexec %q "$@"\n' "$(command -v cp)" >"$d/failcp/cp"
  chmod 755 "$d/failcp/cp"
  check "dx12-mullion: the planted tree is the engine's own (its winemetal.so a link to the main tree's)" fx_dxm_stock

  fx_dxm set dx12 on
  check "dx12-mullion: dx12 on (release build, bundled Mullion Metal 3 by default): installed without downloading ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Installing Mullion " "$d/out.txt" && ! grep -q Downloading "$d/out.txt" && fx_dxm_mullion'
  check "dx12-mullion: the engine's own files kept as .stock" fx_dxm_kept
  check "dx12-mullion: d9mt's bridge in the main tree untouched (the link was replaced, not written through)" \
    cmp -s "$d/bridge" "$e/lib/wine/x86_64-unix/winemetal.so"
  check "dx12-mullion: env: DirectX 12 with Mullion (Metal 3), rule dxgi=dxmt for swtor_RC2.exe, the build named by its VERSION ($(fx_dxm_env SWTOR_DX12_DRIVER_VERSION))" \
    eval '[ "$(fx_dxm_env SWTOR_DX12)/$(fx_dxm_env SWTOR_DX12_DRIVER)" = 1/mullion-mtl3 ] && fx_dxm_env WINE_COMPATDB | piped -x "name=swtor-dx12;exe=swtor_RC2.exe;dxgi=dxmt" && [ "$(fx_dxm_env SWTOR_DX12_DRIVER_VERSION)" = "Mullion (jdrly/mullion 1111111), v0.5-alpha.3-1-g1111111, codegen airconv 103xy" ]'

  # Native fullscreen: DirectX 9 only (Jan's tests, docs/settings.md). swtor.exe gets the
  # DirectX 9 set's, swtor_RC2.exe the DirectX 12 set's off, whatever swtor.exe has
  fx_dxm set nativefs on
  check "dx12-mullion: nativefs with DirectX 12 on: refused, DirectX 9 only; swtor_RC2.exe's NativeFullscreen n ($FX_RC)" \
    eval '[ "$FX_RC" = 1 ] && piped -q "^@error This setting doesn.t work with DirectX 12" "$d/out.txt" && fx_dxm_nf swtor_RC2.exe n'
  fx_dxm set dx12 off
  fx_dxm set nativefs on
  check "dx12-mullion: dx12 off, nativefs on: swtor_RC2.exe's keys gone, swtor.exe NativeFullscreen=y, the app's Mac driver, the manifest says so ($FX_RC: $(tail -n 1 "$d/out.txt"))" \
    eval '[ "$FX_RC" = 0 ] && ! grep -qi swtor_RC2 "$FX_DXM_SOM/prefix/user.reg" && fx_dxm_nf swtor.exe y && cmp -s "$d/app/Resources/wine/winemac.so" "$e/lib/wine/x86_64-unix/winemac.so" && [ "$(plutil -extract winemac raw -o - "$FX_DXM_SOM/install-manifest.json")" = app ]'
  fx_dxm set dx12 on
  check "dx12-mullion: dx12 on again: swtor_RC2.exe NativeFullscreen=n, swtor.exe keeps y, Mullion installed ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_dxm_nf swtor_RC2.exe n && fx_dxm_nf swtor.exe y && fx_dxm_mullion'
  # the control: a dx12_reg that gives swtor_RC2.exe the DirectX 9 set's value; the check must fail
  mkdir -p "$d/control"
  cp -R "$d/app/Resources" "$d/control/"
  sed 's/set_value dx12 nativefs/set_value dx9 nativefs/' "$d/app/Resources/som.sh" >"$d/control/Resources/som.sh"
  check "dx12-mullion: the control's som.sh differs only in dx12_reg's NativeFullscreen line" \
    eval '[ "$(diff "$d/app/Resources/som.sh" "$d/control/Resources/som.sh" | grep -c "^[<>]")" = 2 ]'
  FX_DXM_RES="$d/control/Resources" fx_dxm set dx12 on
  check "dx12-mullion: control: a dx12_reg with the DirectX 9 set's value fails the check (swtor_RC2.exe not n)" \
    eval '[ "$FX_RC" = 0 ] && ! fx_dxm_nf swtor_RC2.exe n'
  fx_dxm set dx12 on

  # Release build refuses set dx12driver, and forces mullion-mtl3 even with carried-over dx12driver=gptk
  fx_dxm set dx12driver gptk
  check "dx12-mullion: release build refuses set dx12driver gptk, Mullion stays ($FX_RC)" \
    eval '[ "$FX_RC" = 1 ] && grep -q "^@error DirectX 12 Driver selection is in development builds only; releases use Mullion (Metal 3)" "$d/out.txt" && fx_dxm_mullion && [ "$(fx_dxm_env SWTOR_DX12_DRIVER)" = mullion-mtl3 ]'
  fx_dxm set dx12 off
  sed -i.bak 's/^dx12driver=.*/dx12driver=gptk/' "$FX_DXM_SOM/settings.conf"
  fx_dxm set dx12 on
  check "dx12-mullion: release build with carried-over dx12driver=gptk still installs Mullion and forces mullion-mtl3 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_dxm_mullion && [ "$(fx_dxm_env SWTOR_DX12_DRIVER)" = mullion-mtl3 ] && fx_dxm_env WINE_COMPATDB | piped -x "name=swtor-dx12;exe=swtor_RC2.exe;dxgi=dxmt"'

  # Development build allows switching between all DX12_DRIVERS
  fx_dxm_dev set dx12driver mullion
  check "dx12-mullion: dev build: mullion: the tree as it was, nothing reinstalled ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && ! grep -q -e Downloading -e "^Installing Mullion " "$d/out.txt" && fx_dxm_mullion && [ "$(fx_dxm_env SWTOR_DX12_DRIVER)" = mullion ]'

  fx_dxm_dev set dx12driver mullion-mtl3
  check "dx12-mullion: dev build: mullion-mtl3: the tree as it was, nothing reinstalled ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && ! grep -q -e Downloading -e "^Installing Mullion " "$d/out.txt" && fx_dxm_mullion && [ "$(fx_dxm_env SWTOR_DX12_DRIVER)" = mullion-mtl3 ]'

  fx_dxm_dev set dx12driver gptk
  check "dx12-mullion: dev build: gptk: the engine's own tree back ($FX_RC)" eval '[ "$FX_RC" = 0 ] && fx_dxm_stock'
  check "dx12-mullion: dev build: gptk: d9mt's bridge still untouched" cmp -s "$d/bridge" "$e/lib/wine/x86_64-unix/winemetal.so"
  # (the engine's real D3DMetal.framework Info.plist, planted above: 4.0b2)
  check "dx12-mullion: dev build: gptk: rule dxgi=gptk, the engine's D3DMetal named, not Mullion's build" \
    eval 'fx_dxm_env WINE_COMPATDB | piped -x "name=swtor-dx12;exe=swtor_RC2.exe;dxgi=gptk" && [ "$(fx_dxm_env SWTOR_DX12_DRIVER_VERSION)" = "D3DMetal 4.0b2 (the engine'"'"'s)" ]'

  fx_dxm_dev set dx12driver mullion-mtl3
  check "dx12-mullion: dev build: back to mullion-mtl3: installed from bundled Resources/mullion/ ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Installing Mullion " "$d/out.txt" && fx_dxm_mullion'

  # a restore that stops halfway (a copy fails): refused, and env no longer starts the game on
  # Mullion, whose tree is now mixed
  FX_DXM_CP_FAIL=d3d11.dll fx_dxm set dx12 off
  check "dx12-mullion: dx12 off, a copy fails halfway: refused, the mark gone, env starts no DirectX 12 on the mixed tree ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && [ ! -e "$FX_DXM_T/.mullion" ] && [ "$(fx_dxm_env SWTOR_DX12)" = "<unset>" ] && ! grep -q swtor-dx12 "$FX_DXM_SOM/env" && grep -qx dx12=on "$FX_DXM_SOM/settings.conf"'
  fx_dxm set dx12 off
  check "dx12-mullion: dx12 off: the engine's own tree back, byte for byte, no DirectX 12 in env ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_dxm_stock && [ "$(fx_dxm_env SWTOR_DX12)" = "<unset>" ] && ! grep -q swtor-dx12 "$FX_DXM_SOM/env"'

  # an install that stops halfway (a copy fails): refused, no mark, no part of a file in place
  FX_DXM_CP_FAIL=d3d11.dll fx_dxm set dx12 on
  check "dx12-mullion: dx12 on, a copy fails halfway: refused, no mark, the engine's d3d11.dll, no DirectX 12 in env ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && [ ! -e "$FX_DXM_T/.mullion" ] && cmp -s "$FX_DXM_ORIG/x86_64-windows/d3d11.dll" "$FX_DXM_T/x86_64-windows/d3d11.dll" && [ "$(fx_dxm_env SWTOR_DX12)" = "<unset>" ] && grep -qx dx12=off "$FX_DXM_SOM/settings.conf"'
  fx_dxm set dx12 off
  check "dx12-mullion: dx12 off again: the half-installed tree is the engine's own ($FX_RC)" eval '[ "$FX_RC" = 0 ] && fx_dxm_stock'

  # an update from the build that pinned Mullion v0.5-alpha.3: the tree has that release, with
  # the NVIDIA shims my fork doesn't build. Off puts the engine's own back; on installs my fork's
  # build over it, the shims gone
  fx_dxm_upstream
  fx_dxm set dx12 off
  check "dx12-mullion: over v0.5-alpha.3, dx12 off: the engine's own tree back, its NVIDIA shims gone ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_dxm_stock'
  fx_dxm_upstream
  sed -i.bak 's/^dx12=off$/dx12=on/; s/^dx12driver=.*/dx12driver=gptk/' "$FX_DXM_SOM/settings.conf"
  fx_dxm set dx12 on
  check "dx12-mullion: over v0.5-alpha.3, release build (even with carried-over dx12driver=gptk): my fork's build installed, the NVIDIA shims gone, the engine's .stock kept, driver mullion-mtl3 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Installing Mullion " "$d/out.txt" && fx_dxm_mullion && fx_dxm_kept && [ "$(fx_dxm_env SWTOR_DX12)/$(fx_dxm_env SWTOR_DX12_DRIVER)" = 1/mullion-mtl3 ]'
  fx_dxm set dx12 off
  check "dx12-mullion: and off from there: the engine's own tree ($FX_RC)" eval '[ "$FX_RC" = 0 ] && fx_dxm_stock'

  # a bundled Mullion whose VERSION names another commit (without LOCAL): refused, nothing changed
  fx_dxm_bundle "$FX_DXM_REL" "$c2"
  fx_dxm set dx12 on
  check "dx12-mullion: a bundle whose VERSION names another commit: refused with the reason, the setting stays off, the tree the engine's own ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && grep -q "^@error Mullion (jdrly/mullion 1111111).s bundle is a build of another commit ($c2)" "$d/out.txt" && grep -qx dx12=off "$FX_DXM_SOM/settings.conf" && fx_dxm_stock && [ "$(fx_dxm_env SWTOR_DX12)" = "<unset>" ]'

  # a local development build (Resources/mullion/LOCAL): accepts another commit and marks bundle-<hash>
  echo "deadbeef0123" >"$FX_DXM_REL/LOCAL"
  fx_dxm set dx12 on
  check "dx12-mullion: local dev override (LOCAL): installs other commit and marks bundle-<hash> ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_dxm_mullion && grep -q "^SWTOR_DX12_DRIVER_VERSION=\"Mullion (local build)," "$FX_DXM_SOM/env"'
  fx_dxm set dx12 off
  fx_dxm_bundle "$FX_DXM_REL" "$c1" 'airconv 103"$(x)`y`\'

  # same-pin upgrade over a pre-bundle archive install (legacy bare-sha256 mark, unsigned bridge):
  # install_mullion MUST NOT skip copying the bundled, signed bridge
  fx_dxm set dx12 on
  printf 'legacy-unsigned-bridge\n' >"$FX_DXM_T/x86_64-unix/winemetal.so"
  printf '%s\nlegacy\n' "$FX_DXM_SHA" >"$FX_DXM_T/.mullion"
  fx_dxm set dx12 on
  check "dx12-mullion: same-pin upgrade over legacy bare-sha256 mark installs bundled bridge and writes bundle-<hash> ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Installing Mullion " "$d/out.txt" && fx_dxm_mullion'
  # re-signed bundle (same commit, modified winemetal.so bytes): also updates the installed bridge
  printf 'developer-id-signed-bridge\n' >"$FX_DXM_REL/x86_64-unix/winemetal.so"
  fx_dxm set dx12 on
  check "dx12-mullion: re-signed bundle (same commit, new winemetal.so bytes) replaces installed bridge ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Installing Mullion " "$d/out.txt" && fx_dxm_mullion'
  # 0.1.11 self-heal: .mullion matches mullion_id and dxgi/dxmt/x86_64-windows/d3d12core.dll is
  # present, EXCEPT prefix system32/d3d12core.dll is missing (the 0.1.11 state): mullion_ready
  # must be false, and set dx12 on heals it without requiring a commit bump
  rm -f "$FX_DXM_CORE"
  fx_dxm set hud on
  check "dx12-mullion: 0.1.11 state (missing system32/d3d12core.dll despite matching .mullion): mullion_ready is false, env falls back to swtor.exe ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_dxm_env SWTOR_DX12)" = "<unset>" ] && grep -q "not ready: the game starts as swtor.exe" "$FX_DXM_SOM/env"'
  fx_dxm set dx12 on
  check "dx12-mullion: 0.1.11 self-heal: set dx12 on installs system32/d3d12core.dll and re-enables DirectX 12 in env ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Installing Mullion " "$d/out.txt" && fx_dxm_mullion && [ "$(fx_dxm_env SWTOR_DX12)" = 1 ]'
  # stale/modified system32/d3d12core.dll: mullion_ready is false and set dx12 on replaces it
  printf 'stale-d3d12core\n' >"$FX_DXM_CORE"
  fx_dxm set dx12 on
  check "dx12-mullion: stale system32/d3d12core.dll: mullion_ready is false and set dx12 on replaces it ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && grep -q "^Installing Mullion " "$d/out.txt" && fx_dxm_mullion'
  # interrupted install: .mullion already gone while system32/d3d12core.dll remains -> dx12 off removes it
  rm -f "$FX_DXM_T/.mullion"
  fx_dxm set dx12 off
  check "dx12-mullion: dx12 off removes system32/d3d12core.dll even when .mullion is already gone ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && fx_dxm_stock && [ ! -e "$FX_DXM_CORE" ]'
  # copy failure on system32/d3d12core.dll: refused, no mark, no system32/d3d12core.dll or .new.* left
  FX_DXM_CP_FAIL=system32/d3d12core.dll fx_dxm set dx12 on
  check "dx12-mullion: dx12 on, copy of system32/d3d12core.dll fails: refused, no mark, no system32/d3d12core.dll or .new.* left ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && grep -q "^@error Could not install d3d12core.dll into .*/system32\.$" "$d/out.txt" && [ ! -e "$FX_DXM_T/.mullion" ] && [ ! -e "$FX_DXM_CORE" ] && ! ls "$FX_DXM_CORE".new.* >/dev/null 2>&1 && grep -qx dx12=off "$FX_DXM_SOM/settings.conf"'
  fx_dxm set dx12 off
  fx_dxm set hud off
  fx_dxm_bundle "$FX_DXM_REL" "$c1" 'airconv 103"$(x)`y`\'

  # cache-env.sh som_fetch_verified() security check: checksum mismatch inside $(som_fetch_verified ...)
  # must fail non-zero and print nothing to stdout (both cached tamper and fresh bad download)
  # shellcheck disable=SC2034 # (fgot/frc are used in check's eval strings)
  local bcache="$d/build-fetch-cache" fcurl="$d/fake-curl" fgot="" frc=0
  mkdir -p "$bcache/downloads/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" "$fcurl"
  printf 'tampered-bytes\n' >"$bcache/downloads/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/mullion.tar.xz"
  printf '#!/bin/sh\nout=""; while [ $# -gt 0 ]; do [ "$1" = -o ] && { out=$2; shift 2; continue; }; shift; done; printf bad-download >"$out"\n' >"$fcurl/curl"
  chmod 755 "$fcurl/curl"
  fgot=$(bash -c 'set -euo pipefail; SWTOR_ON_MAC_CACHE_DIR="$1"; . "$2"; x=$(som_fetch_verified "https://example.invalid/mullion.tar.xz" "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"); printf "%s" "$x"' - "$bcache" "$REPO/scripts/cache-env.sh" 2>"$d/fetch1.err") || frc=$?
  check "dx12-mullion: som_fetch_verified rejects tampered cached archive with non-zero exit and empty stdout ($frc)" \
    eval '[ "$frc" != 0 ] && [ -z "$fgot" ] && grep -q "SHA-256 mismatch" "$d/fetch1.err"'
  frc=0
  # shellcheck disable=SC2034 # (used in check's eval string)
  fgot=$(PATH="$fcurl:$PATH" bash -c 'set -euo pipefail; SWTOR_ON_MAC_CACHE_DIR="$1"; . "$2"; x=$(som_fetch_verified "https://example.invalid/fresh.tar.xz" "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"); printf "%s" "$x"' - "$bcache" "$REPO/scripts/cache-env.sh" 2>"$d/fetch2.err") || frc=$?
  check "dx12-mullion: som_fetch_verified rejects bad fresh download, prints nothing, leaves no cached file ($frc)" \
    eval '[ "$frc" != 0 ] && [ -z "$fgot" ] && grep -q "SHA-256 mismatch" "$d/fetch2.err" && [ ! -e "$bcache/downloads/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb/fresh.tar.xz" ] && ! ls "$bcache/downloads/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"/fresh.tar.xz.part* >/dev/null 2>&1'

  # a missing bundled file: refused, nothing changed
  rm -f "$FX_DXM_REL/x86_64-windows/d3d12.dll"
  fx_dxm set dx12 on
  check "dx12-mullion: a missing bundled file: refused, the setting stays off, the tree the engine's own ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && grep -q "^@error This app has no Mullion .* file " "$d/out.txt" && grep -qx dx12=off "$FX_DXM_SOM/settings.conf" && fx_dxm_stock && [ "$(fx_dxm_env SWTOR_DX12)" = "<unset>" ]'
  fx_dxm_bundle "$FX_DXM_REL" "$c1" 'airconv 103"$(x)`y`\'

  # a tree that isn't the engine's own (no .stock yet, d3d11.dll another file): refused, untouched
  rm -f "$FX_DXM_T"/x86_64-windows/*.stock
  echo changed >>"$FX_DXM_T/x86_64-windows/d3d11.dll"
  cp "$FX_DXM_T/x86_64-windows/d3d11.dll" "$d/d3d11.changed"
  fx_dxm set dx12 on
  check "dx12-mullion: another engine's tree: refused, nothing kept as .stock or installed ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && grep -q "^@error The Wine engine.s DXMT tree (x86_64-windows/d3d11.dll) is not the expected build" "$d/out.txt" && cmp -s "$d/d3d11.changed" "$FX_DXM_T/x86_64-windows/d3d11.dll" && [ ! -e "$FX_DXM_T/x86_64-windows/d3d11.dll.stock" ] && [ ! -e "$FX_DXM_T/x86_64-windows/d3d12.dll" ] && grep -qx dx12=off "$FX_DXM_SOM/settings.conf"'
  cp "$FX_DXM_ORIG/x86_64-windows/d3d11.dll" "$FX_DXM_T/x86_64-windows/d3d11.dll"

  # DirectX 12 on in settings.conf (even with carried-over dx12driver=gptk), but the tree without
  # Mullion (a failed install at Reinstall): release checks Mullion readiness, leaves DirectX 12
  # out of env, and names mullion-mtl3
  sed -i.bak 's/^dx12=off$/dx12=on/; s/^dx12driver=.*/dx12driver=gptk/' "$FX_DXM_SOM/settings.conf"
  fx_dxm set hud on
  check "dx12-mullion: Mullion not in place (release, carried-over dx12driver=gptk): no DirectX 12 rule or start in env, names mullion-mtl3 ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ "$(fx_dxm_env SWTOR_DX12)" = "<unset>" ] && ! grep -q swtor-dx12 "$FX_DXM_SOM/env" && grep -q "^# DirectX 12 is on in Settings, but driver mullion-mtl3 is not ready" "$FX_DXM_SOM/env"'
}
