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
    [ -x "$ENGINE/launch-game.sh" ] && [ ! -L "$ENGINE/launch-game.sh" ] &&
    cmp -s "$BACKEND/launch-game.sh" "$ENGINE/launch-game.sh" &&
    [ -x "$ENGINE/blockmap.sh" ] && [ ! -L "$ENGINE/blockmap.sh" ] &&
    cmp -s "$BACKEND/blockmap.sh" "$ENGINE/blockmap.sh" &&
    [ -f "$ENGINE/components.sha256" ] && [ ! -L "$ENGINE/components.sha256" ] &&
    component_inventory >"$WORK/payload" && cmp -s "$ENGINE/components.sha256" "$WORK/payload" &&
    engine_inventory "$ENGINE" >"$WORK/hashes" && cmp -s "$WORK/hashes" "$MANIFEST"
}

engine_sync_state() {
  local lib=$RUNTIME/lib/wine pin_old pin_new
  if [ ! -d "$ENGINE" ] || [ -L "$ENGINE" ] || [ ! -f "$MANIFEST" ] || [ -L "$MANIFEST" ] ||
     [ ! -x "$RUNTIME/bin/wine" ] || [ ! -x "$RUNTIME/bin/wineserver" ] ||
     [ ! -f "$ENGINE/VERSION" ] || [ -L "$ENGINE/VERSION" ] ||
     [ ! -d "$SOURCE" ] || [ -L "$SOURCE" ] ||
     [ ! -f "$SOURCE/VERSION" ] || [ -L "$SOURCE/VERSION" ] ||
     ! cmp -s "$BACKEND/../prebuilt.lock" "$SOURCE/VERSION" ||
     [ -L "$PREFIX" ] || [ -L "$PREFIX/drive_c" ] ||
     [ -L "$PREFIX/drive_c/windows" ] || [ -L "$PREFIX/drive_c/windows/system32" ] ||
     [ -L "$PREFIX/drive_c/windows/system32/d3d9.dll" ]; then
    echo needs_repair
    return 0
  fi
  pin_old=$(mach9_pin "$ENGINE/VERSION") || { echo needs_repair; return 0; }
  pin_new=$(mach9_pin "$SOURCE/VERSION") || { echo needs_repair; return 0; }
  if [ "$pin_old" != "$pin_new" ]; then
    echo needs_repair
    return 0
  fi
  if [ -x "$ENGINE/hold-launcher" ] &&
     [ ! "$lib/aarch64-unix/d9mtmetal.so" -ef "$lib/dxgi/dxmt/aarch64-unix/winemetal.so" ] &&
     [ -x "$ENGINE/launch-game.sh" ] && [ ! -L "$ENGINE/launch-game.sh" ] &&
     cmp -s "$BACKEND/launch-game.sh" "$ENGINE/launch-game.sh" &&
     [ -x "$ENGINE/blockmap.sh" ] && [ ! -L "$ENGINE/blockmap.sh" ] &&
     cmp -s "$BACKEND/blockmap.sh" "$ENGINE/blockmap.sh" &&
     [ -f "$ENGINE/components.sha256" ] && [ ! -L "$ENGINE/components.sha256" ] &&
     component_inventory | cmp -s - "$ENGINE/components.sha256" &&
     [ -f "$lib/aarch64-windows/kernel32.dll" ] && [ ! -L "$lib/aarch64-windows/kernel32.dll" ] &&
     cmp -s "$SOURCE/wine/kernel32/kernel32.dll" "$lib/aarch64-windows/kernel32.dll" &&
     [ -f "$PREFIX/drive_c/windows/system32/d3d9.dll" ] &&
     [ -f "$ENGINE/d3d9.dll" ] && [ ! -L "$ENGINE/d3d9.dll" ] &&
     cmp -s "$ENGINE/d3d9.dll" "$PREFIX/drive_c/windows/system32/d3d9.dll"; then
    echo ok
  else
    echo needs_sync
  fi
}

mach9_pin() {
  awk -F= '/^mach9_(version|url|sha256)=/ { seen[$1]++; val[$1]=$0 }
    END {
      if (seen["mach9_version"] != 1 || seen["mach9_url"] != 1 || seen["mach9_sha256"] != 1) exit 1
      print val["mach9_version"]
      print val["mach9_url"]
      print val["mach9_sha256"]
    }' "$1"
}

can_sync_bundled() {
  [ -d "$ENGINE" ] && [ ! -L "$ENGINE" ] && [ -f "$MANIFEST" ] && [ ! -L "$MANIFEST" ] &&
    [ -x "$RUNTIME/bin/wine" ] && [ -x "$RUNTIME/bin/wineserver" ] &&
    [ -f "$ENGINE/VERSION" ] && [ ! -L "$ENGINE/VERSION" ] &&
    [ -d "$SOURCE" ] && [ ! -L "$SOURCE" ] &&
    [ -f "$SOURCE/VERSION" ] && [ ! -L "$SOURCE/VERSION" ] &&
    cmp -s "$BACKEND/../prebuilt.lock" "$SOURCE/VERSION" &&
    mach9_pin "$ENGINE/VERSION" >"$WORK/pin-old" &&
    mach9_pin "$SOURCE/VERSION" >"$WORK/pin-new" &&
    cmp -s "$WORK/pin-old" "$WORK/pin-new" &&
    engine_inventory "$ENGINE" >"$WORK/hashes" && cmp -s "$WORK/hashes" "$MANIFEST"
}

consume_fetch_events() {
  local line rest got total got_kb total_kb got_mb total_mb frac_milli frac
  while IFS= read -r line; do
    case "$line" in
      '@fetch phase downloading')
        echo downloading >"$WORK/fetch.phase"
        proto_step engine active "Downloading engine"
        proto_progress 0.05 "Downloading engine" ;;
      '@fetch phase verifying')
        echo verifying >"$WORK/fetch.phase"
        proto_step engine active "Verifying engine"
        proto_progress 0.50 "Verifying engine" ;;
      '@fetch phase extracting'|'@fetch cached')
        echo extracting >"$WORK/fetch.phase"
        proto_step engine active "Extracting engine"
        proto_progress 0.55 "Extracting engine" ;;
      '@fetch progress '*)
        rest=${line#'@fetch progress '}
        got=${rest%% *} total=${rest#* }
        case "$got:$total" in
          :*|*:|*[!0-9:]*|*:*:*) continue ;;
        esac
        if [ "$total" -gt 0 ]; then
          if [ "$got" -gt "$total" ]; then got=$total; fi
          if [ "$total" -ge 1048576 ]; then
            got_kb=$((got / 1024)) total_kb=$((total / 1024))
            if [ "$total_kb" -le 0 ]; then total_kb=1; fi
            frac_milli=$((50 + got_kb * 430 / total_kb))
            got_mb=$(((got + 524288) / 1048576))
            total_mb=$(((total + 524288) / 1048576))
            if [ "$frac_milli" -gt 480 ]; then frac_milli=480; fi
            printf -v frac '0.%03d' "$frac_milli"
            proto_progress "$frac" "Downloading engine (${got_mb} / ${total_mb} MB)"
          else
            frac_milli=$((50 + got * 430 / total))
            got_kb=$(((got + 512) / 1024))
            total_kb=$(((total + 512) / 1024))
            if [ "$total_kb" -lt 1 ]; then total_kb=1; fi
            if [ "$frac_milli" -gt 480 ]; then frac_milli=480; fi
            printf -v frac '0.%03d' "$frac_milli"
            proto_progress "$frac" "Downloading engine (${got_kb} / ${total_kb} KB)"
          fi
        elif [ "$got" -gt 0 ]; then
          if [ "$got" -ge 1048576 ]; then
            got_mb=$(((got + 524288) / 1048576))
            proto_progress 0.20 "Downloading engine (${got_mb} MB)"
          else
            got_kb=$(((got + 512) / 1024))
            if [ "$got_kb" -lt 1 ]; then got_kb=1; fi
            proto_progress 0.20 "Downloading engine (${got_kb} KB)"
          fi
        fi ;;
    esac
  done
}

fetch_mach9() {
  local rc=0 reason="" phase=""
  rm -f "$WORK/fetch.error" "$WORK/fetch.phase"
  SWTOR_ON_MAC_CACHE_DIR="${CACHE%/*}" \
    SWTOR_ON_MAC_FETCH_PROTOCOL=1 \
    SWTOR_ON_MAC_FETCH_ERROR="$WORK/fetch.error" \
    "$BACKEND/../scripts/stage-components.sh" --mach9 "$WORK/mach9" 2>&1 >/dev/null |
    consume_fetch_events || rc=$?
  if [ "$rc" != 0 ]; then
    if [ -s "$WORK/fetch.error" ]; then
      IFS= read -r reason <"$WORK/fetch.error" || reason=""
    fi
    if [ -n "$reason" ]; then die "$reason"; fi
    if [ -f "$WORK/fetch.phase" ]; then IFS= read -r phase <"$WORK/fetch.phase" || phase=""; fi
    if [ "$phase" = extracting ]; then die "Cannot extract Mach9 engine"; fi
    die "Cannot verify Mach9"
  fi
}

stage_components() {
  local mode=${1:-stage}
  local tree=$WORK/engine lib dst file lock_hash helper=$BACKEND/../helpers/hold-launcher
  local tool=d9mt/aarch64-windows/d9mt-prewarm.exe tool_hash=""
  local seed=d9mt/swtor-seed-common.d9mtstate seed_hash=""
  local dx12_seed=mullion/swtor-dx12-seed.bin
  if [ -n "$ROOT" ] && [ -n "${SWTOR_ON_MAC_COMPONENT_SOURCE:-}" ]; then helper=$SOURCE/hold-launcher; fi
  if [ "$mode" != sync ]; then
    proto_step engine active "Checking components"
    proto_progress 0.02 "Checking components"
  fi
  if [ "$mode" = sync ] || ! components_match; then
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
    if [ -z "$ROOT" ] || [ -z "${SWTOR_ON_MAC_COMPONENT_SOURCE:-}" ]; then
      [ ! -e "$SOURCE/STANDIN" ] || die "Fixture components cannot run the game"
    fi
    if [ "$mode" = sync ]; then
      if [ "$(uname -s)" = Darwin ]; then
        cp -cRP "$ENGINE/wine.app" "$tree/" 2>/dev/null || { rm -rf "$tree/wine.app"; cp -RP "$ENGINE/wine.app" "$tree/"; }
      else
        cp -RP "$ENGINE/wine.app" "$tree/"
      fi
    elif [ -n "$ROOT" ] && [ -n "${SWTOR_ON_MAC_COMPONENT_SOURCE:-}" ]; then
      proto_step engine active "Preparing engine"
      proto_progress 0.30 "Preparing engine"
      cp -RP "$SOURCE/wine.app" "$tree/"
    else
      fetch_mach9
      mv "$WORK/mach9/wine/wine.app" "$tree/"
    fi
    if [ "$mode" != sync ]; then
      proto_step engine active "Verifying components"
      proto_progress 0.62 "Verifying components"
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
    if [ -f "$lib/aarch64-windows/kernel32.dll" ] && [ ! -L "$lib/aarch64-windows/kernel32.dll" ] &&
       [ ! -e "$lib/aarch64-windows/kernel32.dll.stock" ] && [ ! -L "$lib/aarch64-windows/kernel32.dll.stock" ] &&
       ! cmp -s "$SOURCE/wine/kernel32/kernel32.dll" "$lib/aarch64-windows/kernel32.dll"; then
      cp -p "$lib/aarch64-windows/kernel32.dll" "$lib/aarch64-windows/kernel32.dll.stock"
    fi
    install -m 755 "$SOURCE/wine/ntdll/ntdll.so" "$SOURCE/wine/macdrv/winemac.so" \
      "$SOURCE/fex/aarch64-unix/libarm64ecfex.so" "$SOURCE/d9mt/aarch64-unix/d9mtmetal.so" "$lib/aarch64-unix/"
    install -m 644 "$SOURCE/wine/d3dx9/d3dx9_43.dll" "$SOURCE/wine/kernel32/kernel32.dll" \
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
  if [ "$mode" != sync ]; then
    proto_step engine "done" "Components verified"
    proto_progress 0.66 "Components verified"
  fi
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
