#!/bin/bash
# I fetch Mach9 at Install and bundle the replacement libraries and optional seeds.
set -euo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=scripts/cache-env.sh
. "$here/cache-env.sh"
lock=$here/../prebuilt.lock
die() { echo "stage-components: $*" >&2; exit 1; }

mode=full
case "${1:-}" in
  --bundle|--mach9|--standin|--after-signing|--verify-release|--verify-bundle) mode=$1; shift ;;
esac
if [ "$mode" = --mach9 ] && [ "$#" = 2 ]; then lock=$1; shift; fi
[ "$#" = 1 ] && [ -n "$1" ] || die "expected a staging directory"
dest=${1%/}
kinds="mach9 ntdll macdrv fex d3dx9 kernel32 d9mt mullion"
read_lock() {
  local line key value kind url sha seen=" "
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
  done <"$1"
  for kind in $kinds; do
    url=${kind}_url sha=${kind}_sha256
    [[ $seen = *" $url "* && $seen = *" $sha "* && $seen = *" mach9_version "* ]] || die "missing lock key"
    if [ -z "${!url}" ] || [ -z "${!sha}" ]; then
      die "missing $kind URL or SHA-256"
    fi
  done
}
read_lock "$lock"

prewarm=d9mt/aarch64-windows/d9mt-prewarm.exe
seed=d9mt/swtor-seed-common.d9mtstate
dx12_seed=mullion/swtor-dx12-seed.bin
files="wine/ntdll/ntdll.so wine/macdrv/winemac.so wine/d3dx9/d3dx9_43.dll wine/kernel32/kernel32.dll
fex/aarch64-windows/libarm64ecfex.dll fex/aarch64-windows/libwow64fex.dll fex/aarch64-unix/libarm64ecfex.so
d9mt/aarch64-windows/d3d9.dll d9mt/aarch64-windows/d9mtmetal.dll d9mt/aarch64-unix/d9mtmetal.so
d9mt/VERSION d9mt/LICENSE d9mt/THIRD_PARTY_NOTICES.md d9mt/bridge/COPYING.LIB d9mt/bridge/LICENSE
d9mt/LICENSES/DXVK-LICENSE.txt d9mt/LICENSES/LLVM-ConvertUTF-Unicode.txt d9mt/LICENSES/LLVM-LICENSE.txt
d9mt/LICENSES/LLVM-regex-COPYRIGHT.txt d9mt/LICENSES/dxbc-spirv-LICENSE.txt
d9mt/LICENSES/mingw-w64-COPYING.txt d9mt/LICENSES/mingw-w64-winpthreads-COPYING.txt
mullion/aarch64-windows/d3d12.dll mullion/aarch64-windows/d3d12core.dll mullion/aarch64-windows/d3d11.dll
mullion/aarch64-windows/d3d10core.dll mullion/aarch64-windows/dxgi.dll mullion/aarch64-windows/winemetal.dll
mullion/aarch64-unix/winemetal.so"
validate() {
  local root=$1 f unsafe sub expected
  [ -d "$root" ] && [ ! -L "$root" ] || die "missing component tree"
  unsafe=$(find "$root" ! -type d ! -type f -print)
  [ -z "$unsafe" ] || die "unexpected link or special file"
  if [ -e "$root/$prewarm" ]; then [ -f "$root/$prewarm" ] && [ -s "$root/$prewarm" ] || die "empty DX9 helper"; fi
  if [ -e "$root/$seed" ]; then
    [ -f "$root/$seed" ] && [ -s "$root/$seed" ] || die "invalid DX9 seed"
  fi
  if [ -e "$root/$dx12_seed" ]; then
    [ -f "$root/$dx12_seed" ] && [ -s "$root/$dx12_seed" ] || die "invalid DX12 seed"
  fi
  for f in $files VERSION; do
    [ -s "$root/$f" ] && [ -f "$root/$f" ] || die "missing $f"
  done
  [ ! "$root/d9mt/aarch64-unix/d9mtmetal.so" -ef "$root/mullion/aarch64-unix/winemetal.so" ] || die "shared bridge"
  [ ! -e "$root/d9mt/aarch64-unix/winemetal.so" ] || die "obsolete bridge"
  if [ "${2:-}" = local ] || [ -e "$root/LOCAL" ] || [ "$mode" = --verify-bundle ]; then
    read_lock "$root/VERSION"
  elif [ ! -e "$root/STANDIN" ]; then
    cmp -s "$lock" "$root/VERSION" || die "component lock changed"
  fi
  if [ -e "$root/STANDIN" ]; then return 0; fi
  # shellcheck disable=SC2154 # I set the validated lock keys with printf -v.
  expected="engine: Mach9 $mach9_version (${mach9_url##*/}, sha256 $mach9_sha256)"
  for sub in wine/ntdll wine/macdrv wine/d3dx9 wine/kernel32 fex; do
    [ "$(grep '^engine:' "$root/$sub/VERSION")" = "$expected" ] || die "$sub requires a different or unknown Mach9 build"
  done
}
manifest() (
  cd "$1"
  local kind sub rev url file wake=no
  local -a binaries=(VERSION)
  for kind in ntdll macdrv d3dx9 kernel32 fex d9mt mullion; do
    case "$kind" in fex|d9mt|mullion) sub=$kind ;; *) sub=wine/$kind ;; esac
    rev=""
    if [ -f "$sub/VERSION" ]; then
      rev=$(awk '{
        sub(/^(commit|revision|sha)[ :=]+/, "")
        if (/^[0-9a-f]+$/ && length >= 7 && length <= 40) { print; exit }
      }' "$sub/VERSION")
    fi
    if [ -z "$rev" ] && [ ! -e LOCAL ]; then
      url=${kind}_url
      rev=$(printf '%s\n' "${!url}" | sed -nE 's/^.*-([0-9a-f]{40})\.tar\.xz$/\1/p')
    fi
    printf '%s_revision=%s\n' "$kind" "${rev:-unknown}"
  done
  if grep -aFq 'eventcount' wine/ntdll/ntdll.so; then wake=yes
  elif [ -e LOCAL ]; then die "local ntdll.so lacks eventcount support"
  elif [ ! -e STANDIN ]; then echo "WARNING: pinned ntdll.so lacks eventcount support" >&2
  fi
  echo "wine_eventcount=$wake"
  for file in $files; do
    case "$file" in *.dll|*.so) binaries+=("$file") ;; esac
  done
  if [ -f "$prewarm" ]; then binaries+=("$prewarm"); fi
  if [ -f "$seed" ]; then binaries+=("$seed"); fi
  if [ -f "$dx12_seed" ]; then binaries+=("$dx12_seed"); fi
  if [ "$(uname -s)" = Darwin ]; then shasum -a 256 "${binaries[@]}"
  else sha256sum "${binaries[@]}"; fi
)

write_manifest() {
  manifest "$1" >"$1/MANIFEST.new"
  mv -f "$1/MANIFEST.new" "$1/MANIFEST"
}

if [ "$mode" = --after-signing ]; then
  validate "$dest"
  write_manifest "$dest"
  exit 0
fi
if [ "$mode" = --verify-release ] || [ "$mode" = --verify-bundle ]; then
  validate "$dest"
  if [ "$mode" = --verify-release ]; then
    markers=$(find "$dest" -name STANDIN -o -name LOCAL)
    [ -z "$markers" ] || die "development components"
  fi
  manifest "$dest" | cmp -s - "$dest/MANIFEST" || die "component manifest mismatch"
  if [ -e "$dest/STANDIN" ]; then exit 0; fi
  python3 -I "$here/check-objc-collisions.py" --warn "$dest/d9mt/aarch64-unix/d9mtmetal.so" "$dest/mullion/aarch64-unix/winemetal.so"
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
    validate "$SWTOR_ON_MAC_COMPONENTS_DIR" local
    cp -RP "$SWTOR_ON_MAC_COMPONENTS_DIR/." "$tmp/"
    touch "$tmp/LOCAL"
  else
    for kind in ntdll macdrv d3dx9 kernel32 fex d9mt mullion; do
      case "$kind" in fex|d9mt|mullion) sub=$kind ;; *) sub=wine/$kind ;; esac
      archive=$(fetch "$kind")
      mkdir -p "$tmp/$sub"
      tar -xJf "$archive" -C "$tmp/$sub"
    done
  fi
fi
if [ "$mode" != --mach9 ]; then
  if [ "$mode" = --standin ] || [ -z "${SWTOR_ON_MAC_COMPONENTS_DIR:-}" ]; then cp "$lock" "$tmp/VERSION"; fi
  validate "$tmp"
  asset=$here/../src/$seed
  if [ "$mode" != --standin ] && [ -z "${SWTOR_ON_MAC_COMPONENTS_DIR:-}" ] && { [ -e "$asset" ] || [ -L "$asset" ]; }; then
    [ ! -L "${asset%/*}" ] && [ ! -L "$asset" ] && [ -f "$asset" ] && [ -s "$asset" ] &&
      [ ! -e "$tmp/$seed" ] || die "invalid or duplicate DX9 seed"
    install -m 644 "$asset" "$tmp/$seed"
  fi
  if [ -z "${SWTOR_ON_MAC_COMPONENTS_DIR:-}" ] && [ -e "$tmp/$dx12_seed" ]; then
    die "unexpected DX12 seed in pinned archive"
  fi
  if [ "$mode" = --bundle ] && [ -n "${SWTOR_ON_MAC_DX12_SEED:-}" ]; then
    asset=$SWTOR_ON_MAC_DX12_SEED
    [ -z "${SWTOR_ON_MAC_COMPONENTS_DIR:-}" ] && [ ! -L "$asset" ] && [ -f "$asset" ] && [ -s "$asset" ] ||
      die "invalid DX12 seed or component override"
    install -m 644 "$asset" "$tmp/$dx12_seed"
  fi
  write_manifest "$tmp"
fi
if [ "$mode" = --mach9 ] || { [ "$mode" = full ] && [ -z "${SWTOR_ON_MAC_COMPONENTS_DIR:-}" ]; }; then
  # For an explicit app lock I keep cache misses in the evaluation's scratch directory.
  if [ "$mode" = --mach9 ] && [ "$lock" != "$here/../prebuilt.lock" ] &&
     [ ! -f "$SWTOR_ON_MAC_CACHE_DIR/downloads/$mach9_sha256/${mach9_url##*/}" ]; then
    SWTOR_ON_MAC_CACHE_DIR=$dest.cache
  fi
  archive=$(fetch mach9)
  tar -xJf "$archive" -C "$tmp" wine/wine.app
fi
mv "$tmp" "$dest"
som_part=""
