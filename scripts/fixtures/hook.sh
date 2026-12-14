#!/bin/bash
fx_hook() {
  local script=$1 d=$2 state point cmd before rc b
  local home="$2/home" bin real som
  som="$home/Library/Application Support/SWTOR on Mac"
  bin="$home/Library/Application Support/com.broadsword.swtor/Star Wars - The Old Republic/swtor-precompiled/Libraries/Wine/bin"
  real="$bin-real"
  mkdir -p "$d/helpers" "$d/d9mt" "$bin"
  cp "${script%/*}/wine-wrapper.sh" "$d/"
  for b in setsid-exec hold-launcher; do echo new >"$d/helpers/$b"; done
  touch "$d/d9mt/winemetal.so" "$d/d9mt/winemetal.dll"
  sed '/^case "${1:-}" in$/,$d' "$script" >"$d/som.sh"
  cat >>"$d/som.sh" <<'EOF'
LAUNCHCTL=""
preflight() { :; }
backup_d9mt() { :; }
install_ntdll() { :; }
install_d3dx9() { :; }
install_prefix() { :; }
install_mullion() { :; }
install_gamemode() { :; }
write_env() { touch "$SOM/env"; }
write_dxvk_conf() { :; }
winemac_wanted() { echo off; }
if [ "$1" = install ]; then
  w="$ENG/lib/wine"
  mkdir -p "$ENG/bin" "$w/x86_64-unix" "$w/x86_64-windows"
  echo "$ENGINE_SHA256" >"$ENG/.som-source"
  touch "$ENG/bin/wine" "$w/x86_64-unix/"{ntdll,winemac}.so "$w/x86_64-windows/d3dx9_43.dll"
  chmod +x "$ENG/bin/wine"
  mkdir -p "$w/i386-windows"
  touch "$w/"{i386,x86_64}-windows/winemac.drv
  WINEMAC_FILES=$(echo "$WINEMAC_FILES" | sed "s/:[^:]*:/:$(sha256 "$w/x86_64-unix/winemac.so"):/")
  cmd_install
else
  cmd_rehook
fi
EOF
  cp /bin/echo "$bin/wine64"
  for b in wine-preloader wine64-preloader; do cp /bin/echo "$bin/$b"; done
  echo keep >"$bin/wine-preloader.new.other"
  home=$(cd "$home" && pwd -P)
  for state in first reinstall replaced rehook; do
    cmd=install
    case "$state" in
      reinstall)
        if HOME="$home" SWTOR_ON_MAC_TEST_FAIL=manifest env -u SWTOR_ON_MAC_ROOT /bin/bash "$d/som.sh" install >"$d/out" 2>&1; then
          ok "install ignores failure injection without SWTOR_ON_MAC_ROOT"
        else
          bad "install failed without SWTOR_ON_MAC_ROOT"
          tail "$d/out"
          return
        fi
        echo old >>"$bin/wine-preloader"
        chmod 711 "$bin/wine-preloader"
        echo old >"$real/setsid-exec"
        chmod 700 "$real/setsid-exec"
        rm "$real/hold-launcher"
        ln -s missing "$real/hold-launcher"
        echo keep >"$real/.test.new.other"
        plutil -replace winemac -string previous "$som/install-manifest.json" ;;
      replaced)
        for b in wine-preloader wine64-preloader; do cp /bin/ls "$bin/$b"; done ;;
      rehook) cmd=rehook ;;
    esac
    before=$(snap "${bin%/*}")
    if [ "$state" != first ]; then cp "$som/install-manifest.json" "$d/old"; fi
    for point in move-wine-preloader move-wine64-preloader wrapper-wine-preloader wrapper-wine64-preloader setsid-exec hold-launcher manifest; do
      rc=0
      SWTOR_ON_MAC_ROOT="$d" SWTOR_ON_MAC_TEST_FAIL="$point" SWTOR_ON_MAC_SETTLE=0 \
        /bin/bash "$d/som.sh" "$cmd" >"$d/out" 2>&1 || rc=$?
      if [ "$rc" = 0 ] || ! grep -qx "Injected failure at $point" "$d/out" ||
          [ "$before" != "$(snap "${bin%/*}")" ] || [ -d "$som/.lock" ]; then
        bad "$state at $point: expected failure and unchanged hook"
        tail "$d/out"
        return
      fi
      if [ "$state" = first ]; then
        check "$state at $point: no manifest or engine" test ! -e "$som/install-manifest.json" -a ! -e "$som/engine"
      else
        check "$state at $point: previous manifest" cmp -s "$d/old" "$som/install-manifest.json"
      fi
      if [ "$cmd" = rehook ]; then check "$state at $point: error" grep -q '^@error .*could not hook' "$d/out"; fi
    done
  done
}
