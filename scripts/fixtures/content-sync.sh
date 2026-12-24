# shellcheck shell=bash
# An app whose binaries changed under the same version: som.sh status says update_needed=yes, and
# the hook check (rehook) and Reinstall put the app's bytes in place. A real som.sh install on a
# planted official Wine folder, engine and prefix (stand-in files, whose sha256 the test's copy of
# som.sh expects; a bin/wine that does nothing), in a sandbox root of its own. Fixture group
# content-sync (scripts/test-fixtures.sh). Sourced; check and its counters come from lib.sh.

# fx_cs <som.sh's arguments>: FX_RC its exit status, $FX_CS_D/out.txt what it printed. With
# FX_CS_BIN=<folder>, that folder's commands come first on the PATH.
fx_cs() {
  FX_RC=0
  PATH="${FX_CS_BIN:+$FX_CS_BIN:}$PATH" SWTOR_ON_MAC_ROOT="$FX_CS_D/root" SWTOR_ON_MAC_MACOS_VERSION=26.4 SWTOR_ON_MAC_SETTLE=0 \
    "$FX_CS_R/som.sh" "$@" >"$FX_CS_D/out.txt" 2>&1 || FX_RC=$?
}
fx_cs_needed() { fx_cs status; sed -n 's/^update_needed=//p' "$FX_CS_D/out.txt"; }
# fx_cs_same: every installed binary is the app's
fx_cs_same() {
  local l
  while read -r l; do cmp -s "$FX_CS_R/${l%% *}" "$FX_CS_SOM/${l#* }" || { echo "  differs: ${l#* }"; return 1; }; done <<<"$FX_CS_FILES"
}

# fx_content_sync <app> <folder>
fx_content_sync() {
  local d=$2 r="$2/app" som w bs f l sha missed
  FX_CS_D=$d FX_CS_R=$r FX_CS_BIN=""
  mkdir -p "$r"
  for f in som.sh wine-wrapper.sh dxvk.conf d9mt wine mullion; do cp -R "$1/Contents/Resources/$f" "$r/"; done
  # (what a staged tree doesn't have, as nothing compiled it: som.sh only copies these)
  mkdir "$r/helpers"
  for f in AppIcon.icns helpers/hold-launcher helpers/setsid-exec; do
    if [ -e "$1/Contents/Resources/$f" ]; then cp "$1/Contents/Resources/$f" "$r/$f"; else echo "stand-in" >"$r/$f"; fi
  done
  printf 'version=0.0.0-fx.1\nchannel=release\n' >"$r/app.properties"
  echo "the engine's own" >"$d/own"
  sha=$(shasum -a 256 "$d/own" | cut -d' ' -f1)
  # (the test's som.sh: the stand-ins' sha256, and no look at this Mac's chip and Rosetta)
  sed -E -e "s/^(ENGINE_(NTDLL|D3DX9|WINEMAC|WINEMAC_PE64|WINEMAC_PE32)_SHA256)=.*/\1=$sha/" \
    -e "s/^((ENGINE_DXMT_FILES=\")?x86_64-windows\/[a-z0-9]+\.dll):[0-9a-f]{64}/\1:$sha/" \
    -e 's/^SETTINGS_UNREAD=""$/&; preflight() { :; }/' "$1/Contents/Resources/som.sh" >"$r/som.sh"

  FX_CS_SOM="$d/root/home/Library/Application Support/SWTOR on Mac"
  som=$FX_CS_SOM w="$FX_CS_SOM/engine/lib/wine"
  bs="$d/root/home/Library/Application Support/com.broadsword.swtor/Star Wars - The Old Republic/swtor-precompiled/Libraries/Wine/bin"
  mkdir -p "$bs" "$som/engine/bin" "$w"/{x86_64-unix,x86_64-windows,i386-windows} "$w/dxgi/dxmt"/{x86_64-unix,x86_64-windows} \
    "$som/prefix/drive_c/windows/system32"
  for f in wine64 wine-preloader wine64-preloader; do cp "$r/wine/ntdll.so" "$bs/$f"; done   # (any Mach-O)
  sed -n 's/^ENGINE_SHA256=//p' "$r/som.sh" >"$som/engine/.som-source"
  printf '#!/bin/bash\nexit 0\n' >"$som/engine/bin/wine"; chmod 755 "$som/engine/bin/wine"
  for f in x86_64-unix/{wine,ntdll.so,winemac.so,winemetal.so} x86_64-windows/{winemac.drv,winemetal.dll,d3dx9_43.dll} i386-windows/winemac.drv \
    dxgi/dxmt/x86_64-windows/{d3d10core,d3d11,dxgi,winemetal}.dll; do cp "$d/own" "$w/$f"; done
  ln -s ../../../x86_64-unix/winemetal.so "$w/dxgi/dxmt/x86_64-unix/winemetal.so"
  { head -c 64 /dev/zero; echo "Wine builtin DLL"; } >"$som/prefix/drive_c/windows/system32/d3d9.dll"
  printf 'WINE REGISTRY Version 2\n' >"$som/prefix/user.reg"
  printf 'rawmouse=on\ndx12=on\n' >"$som/settings.conf"
  # <path in the app's Resources> <installed path>
  FX_CS_FILES="d9mt/d3d9.dll prefix/drive_c/windows/system32/d3d9.dll
d9mt/winemetal.dll engine/lib/wine/x86_64-windows/winemetal.dll
d9mt/winemetal.so engine/lib/wine/x86_64-unix/winemetal.so
wine/ntdll.so engine/lib/wine/x86_64-unix/ntdll.so
wine/x86_64-windows/d3dx9_43.dll engine/lib/wine/x86_64-windows/d3dx9_43.dll
wine/winemac.so engine/lib/wine/x86_64-unix/winemac.so
wine/x86_64-windows/winemac.drv engine/lib/wine/x86_64-windows/winemac.drv
wine/i386-windows/winemac.drv engine/lib/wine/i386-windows/winemac.drv
mullion/x86_64-windows/d3d12core.dll prefix/drive_c/windows/system32/d3d12core.dll"
  for f in $(sed -n '/^MULLION_FILES="/,/"$/p' "$r/som.sh" | tr -d '"' | sed 's/^MULLION_FILES=//'); do
    FX_CS_FILES="$FX_CS_FILES
mullion/$f engine/lib/wine/dxgi/dxmt/$f"
  done

  fx_cs install
  check "content-sync: install on the planted Wine folder puts every binary of the app in place ($FX_RC)" eval '[ "$FX_RC" = 0 ] && fx_cs_same'
  [ "$FX_RC" = 0 ] || { tail "$d/out.txt"; return; }
  check "content-sync: then update_needed=no, and the hook check has nothing to do" \
    eval '[ "$(fx_cs_needed)" = no ] && { fx_cs rehook; [ "$(tail -n 1 "$d/out.txt")" = "@done in place" ]; }'

  # each binary on its own, the version names all as they were (som.sh's own check, in one shell)
  { sed '/^case "${1:-}" in$/,$d' "$r/som.sh"
    cat <<'SH'
while read -r l; do
  f="$SOM/${l#* }"
  cp "$f" "$ROOT/kept"; echo changed >>"$f"
  binaries_stale || echo "missed ${l#* }"
  cat "$ROOT/kept" >"$f"
  ! binaries_stale || echo "wrong ${l#* }"
done
echo checked
SH
  } >"$r/som-each.sh"
  missed=$(SWTOR_ON_MAC_ROOT="$d/root" SWTOR_ON_MAC_MACOS_VERSION=26.4 /bin/bash "$r/som-each.sh" <<<"$FX_CS_FILES" 2>&1) || true
  check "content-sync: any one installed binary with other bytes is seen, and not once it is right again ($missed)" test "$missed" = checked

  # the case that shipped: d3d9.dll alone; then all of them
  echo changed >>"$som/prefix/drive_c/windows/system32/d3d9.dll"
  check "content-sync: another d3d9.dll of the same version: update_needed=yes, the hook check puts the app's back" \
    eval '[ "$(fx_cs_needed)" = yes ] && { fx_cs rehook; [ "$FX_RC" = 0 ]; } && [ "$(tail -n 1 "$d/out.txt")" = "@done refreshed" ] && fx_cs_same && [ "$(fx_cs_needed)" = no ]'
  while read -r l; do echo changed >>"$som/${l#* }"; done <<<"$FX_CS_FILES"
  fx_cs rehook
  check "content-sync: every binary changed: the hook check puts them all back byte for byte ($FX_RC)" eval '[ "$FX_RC" = 0 ] && fx_cs_same'
  check "content-sync: the manifest is still right, no backup or lock left" \
    eval '[ "$(plutil -extract ntdll_sha256 raw -o - "$som/install-manifest.json")" = "$(shasum -a 256 "$r/wine/ntdll.so" | cut -d" " -f1)" ] && [ ! -e "$som/d9mt-backup" ] && [ ! -e "$som/.lock" ] && ! ls "$som"/.manifest.* >/dev/null 2>&1'

  while read -r l; do echo changed >>"$som/${l#* }"; done <<<"$FX_CS_FILES"
  # control: versions compared alone, as before, miss it
  sed 's/^SETTINGS_UNREAD=""/&; binaries_stale() { return 1; }/' "$r/som.sh" >"$r/som-versions.sh"; chmod 755 "$r/som-versions.sh"
  check "content-sync: control: a som.sh that compares only versions reports no update" \
    eval 'SWTOR_ON_MAC_ROOT="$d/root" "$r/som-versions.sh" status | piped -x update_needed=no'
  fx_cs install
  check "content-sync: Reinstall puts them all back byte for byte ($FX_RC)" eval '[ "$FX_RC" = 0 ] && fx_cs_same && [ "$(fx_cs_needed)" = no ]'

  # while the game runs (a stand-in ps), nothing changes under it
  mkdir -p "$d/game" "$d/failcp"
  printf '#!/bin/bash\necho "  4242 %s/root/swtor.exe"\n' "$(cd "$d" && pwd -P)" >"$d/game/ps"
  # shellcheck disable=SC2016 # (the stand-in's own)
  printf '#!/bin/bash\ncase "${!#}" in */system32/d3d9.dll.new.*) exit 1 ;; esac\nexec %q "$@"\n' "$(command -v cp)" >"$d/failcp/cp"
  chmod 755 "$d/game/ps" "$d/failcp/cp"
  echo changed >>"$som/prefix/drive_c/windows/system32/d3d9.dll"
  echo changed >>"$w/x86_64-unix/winemetal.so"
  cp "$som/prefix/drive_c/windows/system32/d3d9.dll" "$d/d3d9.before"; cp "$w/x86_64-unix/winemetal.so" "$d/bridge.before"
  FX_CS_BIN="$d/game" fx_cs rehook
  check "content-sync: the game running: the hook check leaves them alone ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$d/d3d9.before" "$som/prefix/drive_c/windows/system32/d3d9.dll"'
  # d9mt's bridge and d3d9.dll only change together
  FX_CS_BIN="$d/failcp" fx_cs rehook
  check "content-sync: d3d9.dll can't be written: an error, the bridge put back as it was, update_needed stays yes ($FX_RC)" \
    eval '[ "$FX_RC" != 0 ] && tail -n 1 "$d/out.txt" | piped "^@error .*Click Reinstall" && cmp -s "$d/bridge.before" "$w/x86_64-unix/winemetal.so" && cmp -s "$d/d3d9.before" "$som/prefix/drive_c/windows/system32/d3d9.dll" && [ "$(fx_cs_needed)" = yes ] && [ ! -e "$som/.lock" ]'

  # another version: Update's job (it also writes env, the prefix and the wrapper)
  printf 'version=0.0.0-fx.2\nchannel=release\n' >"$r/app.properties"
  fx_cs rehook
  check "content-sync: an install of another version: the hook check leaves it to Update, update_needed=yes" \
    eval '[ "$FX_RC" = 0 ] && cmp -s "$d/d3d9.before" "$som/prefix/drive_c/windows/system32/d3d9.dll" && [ "$(fx_cs_needed)" = yes ]'
}
