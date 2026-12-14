#!/bin/bash
fx_settings_rollback() {
  local script=$1 d=$2 key value point first rc link
  local home=$2/home
  local som="$home/Library/Application Support/SWTOR on Mac"
  mkdir -p "$d"
  cp "${script%/*}/dxvk.conf" "$d/"
  sed '/^case "${1:-}" in$/,$d' "$script" >"$d/som.sh"
  cat >>"$d/som.sh" <<'EOF'
end_leftovers() { :; }
running_now() { return 1; }
stock=$(printf 'stock\n' | shasum -a 256 | cut -d' ' -f1)
WINEMAC_FILES=$(echo "$WINEMAC_FILES" | sed "s/:[^:]*:/:$stock:/")
ENGINE_DXMT_FILES=$(echo "$ENGINE_DXMT_FILES" | sed "s/:.*/:$stock/")
if [ "$1" = plant ]; then
  w="$ENG/lib/wine"
  t="$w/dxgi/dxmt"
  mkdir -p "$w"/{i386-windows,x86_64-windows,x86_64-unix} "$t"/{x86_64-windows,x86_64-unix} \
    "$RES/wine"/{i386-windows,x86_64-windows} "$RES/mullion"/{x86_64-windows,x86_64-unix} "${SOM}/${MULLION_CORE_REL%/*}"
  echo "$ENGINE_SHA256" >"$ENG/.som-source"
  echo '{"settings_sets":"yes","winemac":"stock","winemac_sha256":"old"}' >"$MANIFEST"
  echo rawmouse=off >"$SETTINGS"
  echo original >"$SOM/prefix/user.reg"
  echo original >"$SOM/dxvk.conf"
  for e in $WINEMAC_FILES; do
    f=${e%%:*}
    echo stock >"$w/$f"
    echo app >"$RES/wine/${f#x86_64-unix/}"
  done
  for e in $ENGINE_DXMT_FILES; do echo stock >"$t/${e%%:*}"; done
  echo bridge >"$w/x86_64-unix/winemetal.so"
  ln -s "$ENGINE_DXMT_LINK" "$t/x86_64-unix/winemetal.so"
  for f in $MULLION_FILES; do echo bundled >"$RES/mullion/$f"; done
  echo "commit: $MULLION_COMMIT" >"$RES/mullion/VERSION"
  echo keep >"$SOM/$MULLION_CORE_REL.new.other"
  echo keep >"$t/foreign"
  exit 0
fi
mv() {
  command mv "$@" || return 1
  if [ "${!#}" = "$SOM/${FAIL_AFTER:-}" ] && [ ! -f "$ROOT/injected" ]; then
    touch "$ROOT/injected"
    if [ "$FAIL_AFTER" = engine/lib/wine/x86_64-windows/winemac.drv ]; then kill -TERM "$$"; fi
    return 1
  fi
}
cmd_set "$@"
EOF
  local SWTOR_ON_MAC_ROOT=$d SWTOR_ON_MAC_MACOS_VERSION=26.4
  export SWTOR_ON_MAC_ROOT SWTOR_ON_MAC_MACOS_VERSION
  "$BASH" "$d/som.sh" plant
  link=engine/lib/wine/dxgi/dxmt/x86_64-unix/winemetal.so
  for key in rawmouse dx12; do
    for value in on off; do
      case "$key:$value" in
        rawmouse:on) first=engine/lib/wine/x86_64-windows/winemac.drv ;;
        rawmouse:off) first=engine/lib/wine/x86_64-unix/winemac.so ;;
        dx12:*) first=engine/lib/wine/dxgi/dxmt/x86_64-windows/d3d10core.dll ;;
      esac
      echo '# keep exactly' >>"$som/env"
      cp -RPp "$som" "$d/before"
      for point in "$first" settings.conf prefix/user.reg env dxvk.conf; do
        rm -f "$d/injected"
        rc=0
        FAIL_AFTER=$point "$BASH" "$d/som.sh" "$key" "$value" >"$d/out" 2>&1 || rc=$?
        if [ "$rc" != 0 ] && [ -f "$d/injected" ] && diff -r "$d/before" "$som" &&
          [ "$(readlink "$d/before/$link" || true)" = "$(readlink "$som/$link" || true)" ]; then
          ok "set $key $value rolls back after $point"
        else
          bad "set $key $value rollback after $point"
          tail "$d/out"
          return
        fi
      done
      rm -rf "$d/before"
      "$BASH" "$d/som.sh" "$key" "$value" >/dev/null
    done
  done
}
