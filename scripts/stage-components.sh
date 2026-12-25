#!/bin/bash
# I fetch Mach9 at Install. Only the replacement libraries go in the signed app.
set -euo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=scripts/cache-env.sh
. "$here/cache-env.sh"
lock=$here/../prebuilt.lock
die() { echo "stage-components: $*" >&2; exit 1; }

mode=full
case "${1:-}" in
  --bundle|--mach9|--standin|--verify-release) mode=$1; shift ;;
esac
[ "$#" = 1 ] && [ -n "$1" ] || die "expected a staging directory"
dest=${1%/}
kinds="mach9 ntdll macdrv mmdevapi fex d3dx9 d9mt mullion"
seen=" " missing=" "
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in ''|'#'*) continue ;; *=*) ;; *) die "bad lock line" ;; esac
  key=${line%%=*} value=${line#*=}
  [[ $key =~ ^[a-z0-9]+_(url|sha256|version)$ ]] || die "bad lock key"
  case "$seen" in *" $key "*) die "duplicate pin" ;; esac
  case "$key" in
    mach9_version) [[ $value =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "invalid version" ;;
    *)
      case " $kinds " in *" ${key%_*} "*) ;; *) die "unknown component" ;; esac
      case "$key" in
        *_url) [[ -z $value || $value =~ ^https://github\.com/[A-Za-z0-9_./-]+\.tar\.xz$ ]] || die "invalid URL" ;;
        *_sha256) [[ -z $value || $value =~ ^[0-9a-f]{64}$ ]] || die "invalid SHA-256" ;;
        *) die "unknown pin" ;;
      esac ;;
  esac
  seen="$seen$key "
  printf -v "$key" '%s' "$value"
done <"$lock"
for kind in $kinds; do
  url=${kind}_url sha=${kind}_sha256
  [[ $seen = *" $url "* && $seen = *" $sha "* && $seen = *" mach9_version "* ]] || die "missing lock key"
  if [ -z "${!url}" ] || [ -z "${!sha}" ]; then
    case "$kind:${!url}${!sha}" in
      d3dx9:|mullion:)
        if [ "$mode" = full ] && [ -z "${SWTOR_ON_MAC_COMPONENTS_DIR:-}" ]; then
          missing="$missing$kind "
          continue
        fi
        if [ "$mode" = --standin ] || [ "$mode" = --mach9 ] || { [ "$mode" != --verify-release ] && [ -n "${SWTOR_ON_MAC_COMPONENTS_DIR:-}" ]; }; then continue; fi ;;
    esac
    die "missing $kind URL or SHA-256"
  fi
done

files="wine/ntdll/ntdll.so wine/macdrv/winemac.so wine/mmdevapi/mmdevapi.dll wine/d3dx9/d3dx9_43.dll
fex/aarch64-windows/libarm64ecfex.dll fex/aarch64-unix/libarm64ecfex.so
d9mt/aarch64-windows/d3d9.dll d9mt/aarch64-windows/d9mtmetal.dll d9mt/aarch64-unix/d9mtmetal.so
d9mt/VERSION d9mt/LICENSE d9mt/THIRD_PARTY_NOTICES.md d9mt/bridge/COPYING.LIB d9mt/bridge/LICENSE
d9mt/LICENSES/DXVK-LICENSE.txt d9mt/LICENSES/LLVM-ConvertUTF-Unicode.txt d9mt/LICENSES/LLVM-LICENSE.txt
d9mt/LICENSES/LLVM-regex-COPYRIGHT.txt d9mt/LICENSES/dxbc-spirv-LICENSE.txt
d9mt/LICENSES/mingw-w64-COPYING.txt d9mt/LICENSES/mingw-w64-winpthreads-COPYING.txt
mullion/aarch64-windows/d3d12.dll mullion/aarch64-windows/d3d12core.dll mullion/aarch64-windows/d3d11.dll
mullion/aarch64-windows/d3d10core.dll mullion/aarch64-windows/dxgi.dll mullion/aarch64-windows/winemetal.dll
mullion/aarch64-unix/winemetal.so"
validate() {
  local root=$1 f unsafe
  [ -d "$root" ] && [ ! -L "$root" ] || die "missing component tree"
  unsafe=$(find "$root" ! -type d ! -type f -print)
  [ -z "$unsafe" ] || die "unexpected link or special file"
  for f in $files VERSION; do
    case "$missing" in *" ${f%%/*} "*) continue ;; *" d3dx9 "*) [[ $f != wine/d3dx9/* ]] || continue ;; esac
    [ -s "$root/$f" ] && [ -f "$root/$f" ] || die "missing $f"
  done
  [ ! "$root/d9mt/aarch64-unix/d9mtmetal.so" -ef "$root/mullion/aarch64-unix/winemetal.so" ] || die "shared bridge"
  [ ! -e "$root/d9mt/aarch64-unix/winemetal.so" ] || die "obsolete bridge"
}
if [ "$mode" = --verify-release ]; then
  validate "$dest"
  cmp -s "$lock" "$dest/VERSION" || die "component lock changed"
  markers=$(find "$dest" -name STANDIN -o -name LOCAL)
  [ -z "$markers" ] || die "development components"
  exit 0
fi
[ ! -e "$dest" ] && [ ! -L "$dest" ] || die "destination exists"
mkdir -p "$(dirname "$dest")"
som_begin_staging
som_mktemp -d "$dest.part.XXXXXX"
tmp=$som_part
fetch() {
  local url=${1}_url sha=${1}_sha256
  som_fetch_verified "${!url}" "${!sha}"
}
if [ "$mode" = --standin ]; then
  for f in $files; do
    mkdir -p "$tmp/${f%/*}"
    echo "$f" >"$tmp/$f"
  done
  echo STANDIN >"$tmp/STANDIN"
elif [ "$mode" != --mach9 ]; then
  if [ -n "${SWTOR_ON_MAC_COMPONENTS_DIR:-}" ]; then
    validate "$SWTOR_ON_MAC_COMPONENTS_DIR"
    cp -RP "$SWTOR_ON_MAC_COMPONENTS_DIR/." "$tmp/"
    touch "$tmp/LOCAL"
  else
    for kind in ntdll macdrv mmdevapi d3dx9 fex d9mt mullion; do
      case "$missing" in *" $kind "*) continue ;; esac
      case "$kind" in fex|d9mt|mullion) sub=$kind ;; *) sub=wine/$kind ;; esac
      archive=$(fetch "$kind")
      mkdir -p "$tmp/$sub"
      tar -xJf "$archive" -C "$tmp/$sub"
    done
  fi
fi
if [ "$mode" != --mach9 ]; then
  cp "$lock" "$tmp/VERSION"
  validate "$tmp"
fi
if [ "$mode" = --mach9 ] || { [ "$mode" = full ] && [ -z "${SWTOR_ON_MAC_COMPONENTS_DIR:-}" ]; }; then
  archive=$(fetch mach9)
  tar -xJf "$archive" -C "$tmp" wine/wine.app
fi
mv "$tmp" "$dest"
som_part=""
