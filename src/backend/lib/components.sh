# shellcheck shell=bash
if [ "$(uname -s)" = Darwin ]; then SHA=(shasum -a 256); else SHA=(sha256sum); fi

# Compare the entire sorted inventory, including extra and missing files. Never
# give a checksum program paths read from a writable manifest.
inventory() (
  cd "$1" || exit 1
  local unsafe
  unsafe=$(find . ! -type d ! -type f -print) || exit 1
  [ -z "$unsafe" ] || exit 1
  local exclude=""
  if [ "${2:-}" = migrate ]; then exclude=ContextError.ini; fi
  find . -type f ! -name "$exclude" -exec "${SHA[@]}" {} + | sort
)

engine_inventory() (
  cd "$1" || exit 1
  local link target unsafe dir rest part
  local runtime=./wine.app/Contents/SharedSupport/wine
  local mono=$runtime/share/wine/mono
  unsafe=$(find . ! -type d ! -type f ! -type l -print) || exit 1
  [ -z "$unsafe" ] || exit 1
  find . -type l -print0 | while IFS= read -r -d '' link; do
    target=$(readlink -n "$link" && printf .) || exit 1
    target=${target%.}
    case "$link$target" in *[[:cntrl:]]*) exit 1 ;; esac
    case "$link:$target" in
      "$runtime"/bin/wine:../../../MacOS/wine|"$runtime"/lib/wine/aarch64-unix/wine:../../../../../MacOS/wine) ;;
      "$runtime"/bin/*:wine) [ "$target" = wine ] || exit 1 ;;
      "$mono"/*)
        case "$target" in /*) exit 1 ;; esac
        # I walk each directory so even a temporary escape or a second link fails.
        dir=${link%/*} rest=$target
        while [[ $rest = */* ]]; do
          part=${rest%%/*} rest=${rest#*/}
          case "$part" in
            .|'') ;;
            ..) [ "$dir" != "$mono" ] || exit 1; dir=${dir%/*} ;;
            *) dir=$dir/$part; [ -d "$dir" ] && [ ! -L "$dir" ] || exit 1 ;;
          esac
        done
        [ -f "$dir/$rest" ] && [ ! -L "$dir/$rest" ] || exit 1 ;;
      *) exit 1 ;;
    esac
    printf '%s -> %s\n' "$link" "$target"
  done | sort || exit 1
  find . -type f -exec "${SHA[@]}" {} + | sort
)

component_inventory() {
  local helper=$BACKEND/../helpers/hold-launcher
  if [ -n "$ROOT" ] && [ -n "${SWTOR_ON_MAC_COMPONENT_SOURCE:-}" ]; then helper=$SOURCE/hold-launcher; fi
  [ -d "$SOURCE" ] && [ ! -L "$SOURCE" ] && inventory "$SOURCE" &&
    cmp -s "$BACKEND/../prebuilt.lock" "$SOURCE/VERSION" && "${SHA[@]}" <"$helper"
}

components_match() {
  local lib=$RUNTIME/lib/wine
  [ -d "$ENGINE" ] && [ ! -L "$ENGINE" ] && [ -f "$MANIFEST" ] && [ ! -L "$MANIFEST" ] &&
    [ -x "$RUNTIME/bin/wine" ] && [ -x "$RUNTIME/bin/wineserver" ] && [ -x "$ENGINE/hold-launcher" ] &&
    [ ! "$lib/aarch64-unix/d9mtmetal.so" -ef "$lib/dxgi/dxmt/aarch64-unix/winemetal.so" ] &&
    [ -x "$ENGINE/launch-game.sh" ] && cmp -s "$BACKEND/launch-game.sh" "$ENGINE/launch-game.sh" &&
    [ -x "$ENGINE/blockmap.sh" ] && cmp -s "$BACKEND/blockmap.sh" "$ENGINE/blockmap.sh" &&
    component_inventory >"$WORK/payload" && cmp -s "$ENGINE/components.sha256" "$WORK/payload" &&
    engine_inventory "$ENGINE" >"$WORK/hashes" && cmp -s "$WORK/hashes" "$MANIFEST"
}

stage_components() {
  local tree=$WORK/engine lib dst file lock_hash helper=$BACKEND/../helpers/hold-launcher
  local tool=d9mt/aarch64-windows/d9mt-prewarm.exe tool_hash=""
  local seed=d9mt/swtor-seed-common.d9mtstate seed_hash=""
  local dx12_seed=mullion/swtor-dx12-seed.bin
  proto_step engine active "Checking components"
  if ! components_match; then
    [ -d "$SOURCE" ] && [ ! -L "$SOURCE" ] || die "Missing component payload"
    component_inventory >"$WORK/payload" || die "Invalid component payload"
    lock_hash=$(cd "$SOURCE" && "${SHA[@]}" VERSION)
    grep -Fxq "$lock_hash" "$SOURCE/MANIFEST" || die "Component lock mismatch"
    if [ -e "$SOURCE/$dx12_seed" ]; then
      [ -f "$SOURCE/$dx12_seed" ] && [ -s "$SOURCE/$dx12_seed" ] || die "Invalid DX12 seed"
    fi
    awk -v seed="$dx12_seed" '
      NR == FNR { if ($2 == "./" seed) hash = $1; next }
      $2 == seed { if (++seen > 1 || !hash || $0 != hash "  " seed) exit 1 }
      END { if (hash && !seen) exit 1 }
    ' "$WORK/payload" "$SOURCE/MANIFEST" || die "DX12 seed mismatch"
    mkdir "$tree"
    if [ -f "$SOURCE/$dx12_seed" ]; then
      mkdir -p "$tree/mullion"
      install -m 644 "$SOURCE/$dx12_seed" "$tree/$dx12_seed"
    fi
    if [ -e "$SOURCE/$seed" ]; then
      [ -f "$SOURCE/$seed" ] && [ -s "$SOURCE/$seed" ] || die "Invalid DX9 seed"
      mkdir "$tree/d9mt"
      install -m 644 "$SOURCE/$seed" "$tree/$seed"
      seed_hash=$(cd "$tree" && "${SHA[@]}" "$seed")
    fi
    awk -v seed="$seed" -v hash="$seed_hash" '
      $2 == seed { if (++seen > 1 || $0 != hash) exit 1 }
      END { if (!seen && hash != "") exit 1 }
    ' "$SOURCE/MANIFEST" || die "DX9 seed mismatch"
    if [ -e "$SOURCE/$tool" ]; then
      [ -f "$SOURCE/$tool" ] && [ -s "$SOURCE/$tool" ] || die "Empty DX9 helper"
      mkdir -p "$tree/d9mt"
      install -m 644 "$SOURCE/$tool" "$tree/d9mt/d9mt-prewarm.exe"
      tool_hash=$(cd "$tree" && "${SHA[@]}" <d9mt/d9mt-prewarm.exe)
    fi
    awk -v tool="$tool" -v hash="${tool_hash%% *}" '
      $2 == tool { if (++seen > 1 || $1 != hash) exit 1 }
      END { if (!seen && hash != "") exit 1 }
    ' "$SOURCE/MANIFEST" || die "DX9 helper mismatch"
    if [ -n "$ROOT" ] && [ -n "${SWTOR_ON_MAC_COMPONENT_SOURCE:-}" ]; then
      cp -RP "$SOURCE/wine.app" "$tree/"
      helper=$SOURCE/hold-launcher
    else
      [ ! -e "$SOURCE/STANDIN" ] || die "Fixture components cannot run the game"
      SWTOR_ON_MAC_CACHE_DIR="${CACHE%/*}" "$BACKEND/../scripts/stage-components.sh" --mach9 "$WORK/mach9" ||
        die "Cannot verify Mach9"
      mv "$WORK/mach9/wine/wine.app" "$tree/"
    fi
    install -m 755 "$helper" "$tree/hold-launcher"
    install -m 755 "$BACKEND/launch-game.sh" "$tree/launch-game.sh"
    install -m 755 "$BACKEND/blockmap.sh" "$tree/blockmap.sh"
    cp "$SOURCE/VERSION" "$SOURCE/MANIFEST" "$tree/"
    mv "$WORK/payload" "$tree/components.sha256"
    lib=$tree/wine.app/Contents/SharedSupport/wine/lib/wine
    dst=$lib/dxgi/dxmt
    # Mach9 links this bridge to its main tree. Never write through that link.
    rm -f "$dst/aarch64-unix/winemetal.so"
    install -m 755 "$SOURCE/wine/ntdll/ntdll.so" "$SOURCE/wine/macdrv/winemac.so" \
      "$SOURCE/fex/aarch64-unix/libarm64ecfex.so" "$SOURCE/d9mt/aarch64-unix/d9mtmetal.so" "$lib/aarch64-unix/"
    install -m 644 "$SOURCE/wine/d3dx9/d3dx9_43.dll" \
      "$SOURCE/fex/aarch64-windows/libarm64ecfex.dll" "$SOURCE/d9mt/aarch64-windows/d9mtmetal.dll" "$lib/aarch64-windows/"
    install -m 644 "$SOURCE/fex/aarch64-windows/libarm64ecfex.dll" "$lib/aarch64-windows/xtajit64.dll"
    install -m 644 "$SOURCE/d9mt/aarch64-windows/d3d9.dll" "$tree/d3d9.dll"
    if [ -n "$tool_hash" ]; then ln "$tree/d3d9.dll" "$tree/d9mt/d3d9.dll"; fi
    install -m 755 "$SOURCE/mullion/aarch64-unix/winemetal.so" "$dst/aarch64-unix/"
    for file in d3d12 d3d12core d3d11 d3d10core dxgi winemetal; do
      install -m 644 "$SOURCE/mullion/aarch64-windows/$file.dll" "$dst/aarch64-windows/"
    done
    [ -x "$tree/wine.app/Contents/SharedSupport/wine/bin/wine" ] &&
      [ -x "$tree/wine.app/Contents/SharedSupport/wine/bin/wineserver" ] &&
      engine_inventory "$tree" >"$WORK/hashes" || die "Invalid engine"
    replace "$ENGINE" "$tree"
    replace "$MANIFEST" "$WORK/hashes"
  fi
  proto_step engine "done" "Components verified"
}

install_d3d9() {
  local system=$PREFIX/drive_c/windows/system32
  ensure_dir "$PREFIX/drive_c/windows"
  ensure_dir "$system"
  safe_path "$system/d3d9.dll"
  if ! cmp -s "$ENGINE/d3d9.dll" "$system/d3d9.dll"; then
    cp "$ENGINE/d3d9.dll" "$WORK/d3d9.dll"
    replace "$system/d3d9.dll" "$WORK/d3d9.dll"
  fi
}
