#!/bin/bash
# hold-launcher forks before this check. exec keeps this PID for Wine.
set -euo pipefail
umask 077
game=$1 dir=$2 fps=$3
shift 3
case "$game" in swtor.exe|swtor_RC2.exe) ;; *) exit 1 ;; esac
case "$fps" in 0|30|40|60|120) ;; *) exit 1 ;; esac
som="$HOME/Library/Application Support/SWTOR on Mac"
engine=$som/engine-arm64
system=$WINEPREFIX/drive_c/windows/system32
config="$HOME/Library/Caches/SWTOR on Mac/arm64/mullion/session.conf"
logs="$HOME/Library/Logs/SWTOR on Mac"
tmp=$(mktemp "$logs/.receipt.XXXXXX")
trap 'rm -f "$tmp"' EXIT

publish() {
  printf 'verification=%s\n' "$1" >>"$tmp"
  mv -f "$tmp" "$logs/launch-receipt.txt"
  trap - EXIT
}
reject() { publish "failed: $1"; exit 1; }

printf 'wine_pid=%s\nexe=%s\n' "$$" "$game" >"$tmp"
[ "$(cat "$som/generation")" = arm64 ] || reject generation
echo generation=arm64 >>"$tmp"
[ "${FEX_HARDWARE_TSO:-}" = 1 ] || reject FEX_HARDWARE_TSO
[ "${WINE_COMPATDB:-}" = 'exe=swtor.exe;dll_overrides=d3dx9_43=b;dll_overrides=d3d9=n,b;env=WINE_HEAT_EXE=swtor.exe
exe=swtor_RC2.exe;dxgi=dxmt;dll_overrides=d3dx9_43=b;dll_overrides=d3d9=b;dll_overrides=d3d12,d3d12core,dxgi,winemetal=b;env=WINE_HEAT_EXE=swtor_RC2.exe' ] || reject WINE_COMPATDB
[ -z "${DXVK_CONFIG_FILE+x}" ] || reject DXVK_CONFIG_FILE
cap='unset'
if [ "$game" = swtor.exe ]; then
  [ "${WINEDLLOVERRIDES:-}" = d3d9=n,b ] || reject WINEDLLOVERRIDES
  [ "${D9MT_FPS_CAP:-}" = "$fps" ] || reject D9MT_FPS_CAP
  case "${SWTOR_VSYNC:-}:${DXVK_CONFIG:-}" in
    1:d3d9.presentInterval=1|0:d3d9.presentInterval=-1) echo "DXVK_CONFIG=$DXVK_CONFIG" >>"$tmp" ;;
    *) reject DXVK_CONFIG ;;
  esac
  scale=""
  if [ "${SWTOR_METALFX:-0}" = 1 ]; then scale=0.6666667; fi
  [ "${D9MT_SCENE_SCALE:-}" = "$scale" ] || reject D9MT_SCENE_SCALE
  [ -z "${!MULLION_*}" ] || reject Mullion
else
  [ "${WINEDLLOVERRIDES:-}" = 'd3d9=b;d3d12,d3d12core,dxgi,winemetal=b' ] || reject WINEDLLOVERRIDES
  [ -z "${DXVK_CONFIG+x}" ] || reject DXVK_CONFIG
  [ -z "${!D9MT_*}" ] || reject d9mt
  [ -z "${MULLION_CONFIG+x}" ] || reject MULLION_CONFIG
  if [ "$fps" = 0 ]; then
    [ -z "${MULLION_CONFIG_FILE+x}" ] && [ ! -e "$config" ] || reject MULLION_CONFIG_FILE
  else
    cap="d3d12.preferredMaxFrameRate = $fps"
    [ "${MULLION_CONFIG_FILE:-}" = "Z:$config" ] && [ -f "$config" ] && [ ! -L "$config" ] &&
      printf '%s\n' "$cap" | cmp -s - "$config" || reject MULLION_CONFIG_FILE
  fi
fi
printf '%s\n' "WINE_COMPATDB=$WINE_COMPATDB" "WINEDLLOVERRIDES=$WINEDLLOVERRIDES" \
  "FEX_HARDWARE_TSO=$FEX_HARDWARE_TSO" "D9MT_FPS_CAP=${D9MT_FPS_CAP-unset}" \
  "D9MT_SCENE_SCALE=${D9MT_SCENE_SCALE-unset}" "MULLION_CONFIG_FILE=$cap" >>"$tmp"

# Wine may put a builtin or placeholder signature just after the DOS header.
check_d3dx() {
  local dll
  [ -d "$2" ] && [ -r "$2" ] && [ -x "$2" ] || reject "cannot check $1"
  for dll in "$2"/[dD]3[dD][xX]9_43.[dD][lL][lL]; do
    [ -e "$dll" ] || [ -L "$dll" ] || continue
    if [ "$1" = system32 ] && [ -f "$dll" ] && [ ! -L "$dll" ] &&
       [ "$(head -c 2 "$dll")" = MZ ] &&
       dd if="$dll" bs=1 skip=64 count=21 2>/dev/null | LC_ALL=C grep -aEq '^Wine (builtin|placeholder) DLL'; then
      continue
    fi
    reject "native d3dx9_43.dll in $1"
  done
  echo "$1.native_d3dx9_43=absent" >>"$tmp"
}
check_d3dx system32 "$system"
check_d3dx game "$dir"

# Hash fixed relative names in one pass. Never take paths from the manifest or log home paths.
check_files() (
  cd "$engine" || exit 1
  lib=wine.app/Contents/SharedSupport/wine/lib/wine
  dxmt=$lib/dxgi/dxmt
  files=(VERSION "$lib"/aarch64-unix/{ntdll,compatdb,winemac,libarm64ecfex,d9mtmetal}.so
    "$lib"/aarch64-windows/{mmdevapi,d3dx9_43,libarm64ecfex,xtajit64,d9mtmetal}.dll
    "$dxmt"/aarch64-unix/winemetal.so "$dxmt"/aarch64-windows/{d3d12,d3d12core,dxgi,winemetal,d3d11,d3d10core}.dll
    ../prefix-arm64/drive_c/windows/system32/d3d9.dll)
  for file in "${files[@]}"; do
    [ -f "$file" ] && [ ! -L "$file" ] || { echo "missing or linked: $file"; exit 1; }
  done
  [ ! "$lib/aarch64-unix/d9mtmetal.so" -ef "$dxmt/aarch64-unix/winemetal.so" ] || exit 1
  if [ "$(uname -s)" = Darwin ]; then sha=(shasum -a 256); else sha=(sha256sum); fi
  "${sha[@]}" "${files[@]}" | awk -v count="${#files[@]}" '
    FILENAME != "-" { expected[$2] = $1; next }
    {
      print
      path = ($2 ~ /\/system32\/d3d9.dll$/ ? "./d3d9.dll" : "./" $2)
      if ($1 != expected[path]) { print "mismatch: " $2; failed = 1 }
    }
    END { exit failed || FNR != count }
  ' "$som/manifest-arm64.sha256" -
)
check_files >>"$tmp" || reject components
publish passed
exec "$SWTOR_ENGINE/bin/wine" "$@"
