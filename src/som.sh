#!/bin/bash
# SWTOR on Mac: the install, uninstall and status logic behind the app's window.
#
#   som.sh status      KEY=VALUE lines describing this Mac (what the window shows)
#   som.sh install     install or update; idempotent, safe to run again
#   som.sh uninstall   revert everything (the official install goes back to stock)
#   som.sh settings    KEY=VALUE lines: the settings (Settings window) and whether they can change
#   som.sh set K V     change one setting (retina, hud, gamemode, vsync, debug, physkeys,
#                      rawmouse, fpsbattery, nativefs, dx12: on/off; memory: auto/low/medium/high/ultra/unlimited;
#                      updates: on/off; mousespeed: one of MOUSE_SPEEDS; hudpos: one of
#                      HUD_POSITIONS; fpslimit: one of FPS_LIMITS; dx12driver: one of DX12_DRIVERS,
#                      development builds only)
#   som.sh rehook      the app's check when it opens (and before Play SWTOR): hook the wrapper
#                      back in if a launcher update replaced it, and put the app's binaries
#                      back where the installed ones have other bytes (status:
#                      update_needed=yes); nothing runs while the app is closed (no launchd
#                      job, no login item)
#   som.sh fetch-engine  download and verify the Wine engine into the cache (an install takes
#                      it from there)
#   som.sh end-leftovers  end leftover Wine processes of the engine (only if no launcher,
#                      game or Wine session runs); install, uninstall and the settings in the
#                      prefix's registry (retina, physkeys, rawmouse, mousespeed, nativefs) do
#                      it too
#   som.sh btm-check [window]  the times macOS ended what the launcher left running because it
#                      is off in Login Items > App Background Activity, in the
#                      last <window> (24h): exit 0 found, 1 none, 2 the log could not be read
#   som.sh dx12-gptk <dmg>  development builds: D3DMetal for the DirectX 12 client from a Game
#                      Porting Toolkit disk image the user downloaded from Apple (gptk_import)
#   som.sh fit-window <screen>...  Play SWTOR's pre-launch screen sync: DirectX 9 Fullscreen
#                      (Windowed) resolution/origin in client_settings.ini, or DirectX 12 window
#                      and render size in client_settings_DX12.ini (cmd_fit_window)
#
# Environment:
#   SWTOR_ON_MAC_ROOT=/abs/dir  sandbox for tests: the official install, the app's own files,
#                               logs, caches and the per-user temp and cache dirs all live
#                               under it ($ROOT/Applications, $ROOT/home/Library/...,
#                               $ROOT/usertmp/, $ROOT/usercache/)
#   SWTOR_ON_MAC_DRY_RUN=1      print what would change and change nothing (no downloads,
#                               no Wine, no log file)
#   SWTOR_ON_MAC_FORCE=1        go ahead although Broadsword's Wine folder holds a Wine
#                               wrapper that is not SWTOR on Mac's (the app asks first)
#   SWTOR_ON_MAC_SETTLE=<s>     rehook: how long Broadsword's Wine/bin must have been quiet
#                               before the wrapper is put back (default 20); changed more
#                               recently, it is left alone (a launcher update may still write)
#   SWTOR_ON_MAC_BTM_LOG=<file> btm-check: read this file (compact style, a test's fixture)
#                               instead of macOS's unified log
#
# In a sandbox (SWTOR_ON_MAC_ROOT) notifications go to <logs>/notifications.log instead of
# Notification Center.
#
# Lines for the app start with "@": "@phase <n>" (the app's timeline: install 1 download,
# 2 game files, 3 d9mt, 4 launcher hook; uninstall 1 restore, 2 game settings, 3 remove),
# "@step <text>", "@progress <label> <bytes> <total>", "@warn <text>", "@error <text>",
# "@done <text>". Everything else is plain log text.
# Runs under macOS's /bin/bash 3.2.
set -euo pipefail
RES="$(cd "$(dirname "$0")" && pwd)"
VERSION="$(sed -n 's/^version=//p' "$RES/app.properties" 2>/dev/null || true)"
VERSION="${VERSION:-dev}"
# release, or dev: a development build (X.Y.Z-dev.N, GitHub pre-releases only). Dev builds turn
# Debug Logging on at their first install (dev_defaults) and never check for updates from the
# game's start.
CHANNEL="$(sed -n 's/^channel=//p' "$RES/app.properties" 2>/dev/null || true)"
CHANNEL="${CHANNEL:-release}"
D9MT_VERSION="$(cat "$RES/d9mt/VERSION" 2>/dev/null || echo unknown)"
# Sparkle's feed (the app's SUFeedURL, via app.properties): the wrapper's daily update check
FEED_URL="$(sed -n 's/^feed=//p' "$RES/app.properties" 2>/dev/null || true)"
FEED_URL="${FEED_URL:-https://github.com/jdrly/swtor-on-mac/releases/latest/download/appcast.xml}"

# --- Components: downloaded at install time (never bundled). Bump name, URL, size and sha256
# together.
# Wine engine: athei's build of CodeWeavers' CrossOver 26.3 (Wine 11.0, x86_64 WoW64), the
# engine SWGL on Mac uses. athei's release of it is gone; jdrly/wine-engine has the same file,
# byte for byte, next to the Wine source it was built from (ADR-0006).
# Self-contained (its libraries are in lib/external, found via @loader_path) and without a
# wine-preloader: every Wine process runs from its loader, lib/wine/x86_64-unix/wine.
ENGINE_ID=cx26
ENGINE_NAME=cx-26.3.0-8
ENGINE_TITLE="CrossOver 26.3 (Wine 11.0)"
ENGINE_URL=https://github.com/jdrly/wine-engine/releases/download/cx-26.3.0-8/wine-cx-26.3.0-8-macos-x86_64.tar.xz
# the same file through GitHub's API (the release asset's id): another signed URL on GitHub's
# asset servers, the download's second way (fetch)
ENGINE_API_URL=https://api.github.com/repos/jdrly/wine-engine/releases/assets/734819803
ENGINE_SIZE=234978748
ENGINE_SHA256=1976c3310a1f8be2f8e9a46fcb524f77b4316df3d281d94af2c8542bef60456d
# two of its files, checked after unpacking (the known-good engine); its ntdll.so is replaced
# by the app's build (Resources/wine/ntdll.so, scripts/build-ntdll.sh: the msync alert_fd fix)
ENGINE_LOADER_SHA256=2100dea802b2c560ba5d719c20ba1fcc1c8a09daf66580a4da6dd48e552d5a05
ENGINE_NTDLL_SHA256=f1ca0f092c9435299bb06f2e6e9c92b52b4b0ab5016a42c1a4ce01ccc18c9f4a
# its Mac driver (lib/wine/x86_64-unix/winemac.so and the PE sides lib/wine/x86_64-windows/
# and i386-windows/winemac.drv): the app's patched build (Resources/wine/,
# scripts/build-winemac.sh) replaces only these
ENGINE_WINEMAC_SHA256=e0ed7ac7405c21ae5644370aec778ff333c8ef6c27e45e6dd739ee83ad422001
ENGINE_WINEMAC_PE64_SHA256=eff4337246760e5752fe4bd19d729c860e8be0763f73f8787bb6543fcee9b43d
ENGINE_WINEMAC_PE32_SHA256=2de18f69739238fa5c6e1c4e9def2c153a7d96dd8502019d39778dc47a103054
# its d3dx9_43.dll (lib/wine/x86_64-windows): replaced by the app's build (Resources/wine/
# x86_64-windows/d3dx9_43.dll, scripts/build-d3dx9.sh: counters and copies that cost less)
ENGINE_D3DX9_SHA256=8c1a7c3a2a71ffb478eb427ebb564bce45d3f6e4efb98ae23449fba2f9cc830f
# Its compatdb (the per-process Direct3D tree picker) defaults 64-bit processes to Apple's
# D3DMetal for DXGI, and the DXMT tree it falls back to brings its own winemetal.dll, which
# would not match d9mt's bridge. SWTOR is Direct3D 9 (d9mt from the prefix): DXGI stays on
# wined3d for every process.
ENGINE_COMPATDB='v=5
name=swtor-on-mac;exe=*;dxgi=wined3d'
# The engine of SWTOR on Mac 0.0.1-0.0.6 (Sikarugir's CrossOver 24.0.7, with Sikarugir's
# template libraries in $SOM/frameworks): an install over it upgrades the prefix and removes
# both once it has gone through (upgrade_from_old_engine).
OLD_ENGINE_SHA256=203f9e9fd6c2cc77e6525d798a434ced326145db34a356355e05659d3445fd1c
# Mullion, the DirectX 12 driver (install_mullion): a build of my fork, jdrly/mullion, that its
# SWTOR workflow published to the swtor-builds pre-release, pinned by commit, size and sha256 (the
# Mullion pin; scripts/check-mullion-pin.sh checks it against the fork's CI). build.sh fetches,
# verifies and bundles it into Contents/Resources/mullion/ (signed and notarized with the app);
# install_mullion installs it into the engine's dxmt tree from there when DirectX 12 is on with a
# Mullion driver (no runtime download). Its source is this block: commit, name, URL, size, sha256
# and the files taken from it change together.
MULLION_COMMIT=376c6daefd72873533c5863cd0bae9e9925c9366
MULLION_TITLE="Mullion (jdrly/mullion 376c6da)"
# shellcheck disable=SC2034 # (read by build.sh and scripts/check-mullion-pin.sh)
MULLION_URL=https://github.com/jdrly/mullion/releases/download/swtor-builds/mullion-swtor-376c6daefd72873533c5863cd0bae9e9925c9366.tar.xz
# shellcheck disable=SC2034 # (read by scripts/check-mullion-pin.sh)
MULLION_API_URL=https://api.github.com/repos/jdrly/mullion/releases/assets/930767951
# shellcheck disable=SC2034 # (read by scripts/check-mullion-pin.sh)
MULLION_SIZE=9250872
# shellcheck disable=SC2034 # (read by build.sh and scripts/check-mullion-pin.sh)
MULLION_SHA256=19abdd1c8a7964cdb5dc643bf210737ddfe89f5bc7c5f0405911bb38f86e1603
# what of it goes into the engine's dxmt tree (lib/wine/dxgi/dxmt), as the archive has them
# (x86_64 only: the engine is x86_64, and Mullion has no 32-bit build)
MULLION_FILES="x86_64-windows/d3d10core.dll x86_64-windows/d3d11.dll x86_64-windows/d3d12.dll
x86_64-windows/d3d12core.dll x86_64-windows/dxgi.dll x86_64-windows/winemetal.dll
x86_64-unix/winemetal.so"
# Files an earlier Mullion pin put into that tree that this one doesn't have (Mullion
# v0.5-alpha.3's NVIDIA shims; the engine has none there either): removed when Mullion is
# installed or taken out
MULLION_OLD_FILES="x86_64-windows/nvapi64.dll x86_64-windows/nvngx.dll"
# Wine's compatdb dxgi=dxmt tree redirects dxgi, d3d10core, d3d11, d3d12 and winemetal, but not
# d3d12core.dll (which has no placeholder/builtin in the stock engine). Because Mullion's
# d3d12.dll imports d3d12core.dll, install_mullion also installs d3d12core.dll into the prefix's
# system32 while Mullion is active, and removes it when Mullion is turned off.
MULLION_CORE_REL=prefix/drive_c/windows/system32/d3d12core.dll
# The engine's own files of that tree which Mullion replaces (<path>:<sha256>), and its
# x86_64-unix/winemetal.so, a link to the main tree's file, which is d9mt's bridge after install:
# it is replaced, never written through
ENGINE_DXMT_FILES="x86_64-windows/d3d10core.dll:833d26971abc8661efc8b5cc18548c70ce8e482e4ea4b1d3f69a367612264d26
x86_64-windows/d3d11.dll:7ca382af0eb32d8a432f6efb14d594fefb45673663be1f7e6682254bff885c47
x86_64-windows/dxgi.dll:fc58aae0aba511a1ec4d2417e5bba6adb888bb14315d0f59cccdfd27f670d544
x86_64-windows/winemetal.dll:514245d533c750599614311a792c45ed600aef52948571d98c0fc70fd3df16e0"
ENGINE_DXMT_LINK=../../../x86_64-unix/winemetal.so

# --- Paths
ROOT="${SWTOR_ON_MAC_ROOT:-}"
DRY="${SWTOR_ON_MAC_DRY_RUN:-}"
FORCE="${SWTOR_ON_MAC_FORCE:-}"
if [ -n "$ROOT" ]; then
  case "$ROOT" in /*) ;; *) echo "@error SWTOR_ON_MAC_ROOT must be an absolute path"; exit 2 ;; esac
  # the real path (/tmp is /private/tmp): process paths are matched against it
  if [ -d "$ROOT" ]; then ROOT="$(cd "$ROOT" && pwd -P)"; fi
  H="$ROOT/home"
  APPS="$ROOT/Applications"
  USER_TMP="$ROOT/usertmp/"
  USER_CACHE="$ROOT/usercache/"
else
  H="$HOME"
  APPS=/Applications
  USER_TMP="$(getconf DARWIN_USER_TEMP_DIR)"
  # the per-user cache dir (/var/folders/.../C/), where d9mt keeps its caches in d9mt/:
  # air-cache.sqlite3 (compiled shaders), pso/ (pipeline archives) and state/ (the pipeline
  # state cache, D9MT_STATE_CACHE). They are d9mt's, shared with any other d9mt setup of this
  # user, and stay when SWTOR on Mac is uninstalled (macOS clears them when it needs space).
  USER_CACHE="$(getconf DARWIN_USER_CACHE_DIR)"
fi
BS_APP="$APPS/Star Wars - The Old Republic.app"
BS_DATA="$H/Library/Application Support/com.broadsword.swtor/Star Wars - The Old Republic"
BS_WINE="$BS_DATA/swtor-precompiled/Libraries/Wine"   # Broadsword's Wine, also its WINEPREFIX
SOM="$H/Library/Application Support/SWTOR on Mac"
LOGS="$H/Library/Logs/SWTOR on Mac"
CACHE="$H/Library/Caches/SWTOR on Mac"
# The Game Mode bundle. The Dock shows its file name as the game's name, and macOS keeps "no icon"
# for a bundle identifier it once saw without one: 0.1.17 and older had GAME_APP_OLD, without an
# icon, so this one has an identifier of its own (also in the wrapper and App.swift).
GAME_APP="$SOM/gamemode/Star Wars - The Old Republic.app"
GAME_APP_ID=cz.jandrly.swtoronmac.swtor
GAME_APP_OLD="$SOM/gamemode/SWTOR.app"
MANIFEST="$SOM/install-manifest.json"
SETTINGS="$SOM/settings.conf"
PRELOADERS="wine-preloader wine64-preloader"
HELPERS="setsid-exec hold-launcher"
# The launchd job that SWTOR on Mac 0.1.3 and earlier set up to put the wrapper back after a
# launcher update (with a copy of this script in $AGENT_DIR). Since 0.1.4 nothing runs while the
# app is closed: the app checks the hook when it opens (rehook); Install and Uninstall remove the
# job if an older version left it (unload_agent first, then remove_agent_files).
AGENT_LABEL=cz.jandrly.swtoronmac.watch
AGENT_PLIST="$H/Library/LaunchAgents/$AGENT_LABEL.plist"
AGENT_DIR="$SOM/agent"
# launchctl for removing it; in a sandbox none (the job was never loaded there), or a test's
# stand-in (SWTOR_ON_MAC_LAUNCHCTL)
if [ -n "$ROOT" ]; then LAUNCHCTL="${SWTOR_ON_MAC_LAUNCHCTL:-}"; else LAUNCHCTL=/bin/launchctl; fi
# lsregister, for the Game Mode bundle's icon; in a sandbox none (its bundle must not become the
# registered one), or a test's stand-in (SWTOR_ON_MAC_LSREGISTER)
if [ -n "$ROOT" ]; then LSREGISTER="${SWTOR_ON_MAC_LSREGISTER:-}"
else LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister; fi
# What SWTOR on Mac keeps in $SOM (removed by uninstall; backup/ stays). frameworks: the old
# engine's libraries (0.0.x installs, until an install upgrades them); upgrade-backup: what an
# upgrade from 0.0.x keeps until it has gone through (begin_upgrade); d9mt-backup: d9mt's files
# and the engine's d3dx9_43.dll as an install found them, until it has gone through
# (backup_d9mt); d9mt-ab.env: development
# builds' d9mt A/B switches (Resources/d9mt-ab.sh, see write_env); fit-dx9, fit-dx12: the
# full-screen size fit-window last left in each client's settings (fit_window)
APP_FILES="engine prefix gamemode dxvk.conf env settings.conf agent last-update-check update-available dev-defaults frameworks upgrade-backup d9mt-backup d9mt-ab.env fit-dx9 fit-dx12"
LOGFILE=/dev/null
DIED="" LAST_ERR_LINE="" LAST_ERR_CMD=""

# The engine (one at a time) and the file every Wine process of it runs from: its loader
# (CrossOver's ntdll names its winetemp-<inode>-<size>-... links after that file).
# engine_loader <engine dir>: lib/wine/x86_64-unix/wine, or bin/wine-preloader in the CrossOver
# 24 engine of an install from 0.0.x that has not been upgraded yet
ENG="$SOM/engine"
engine_loader() {
  if [ -f "$1/bin/wine-preloader" ]; then echo "$1/bin/wine-preloader"; else echo "$1/lib/wine/x86_64-unix/wine"; fi
}
# Is the installed engine this version's? (no: SWTOR on Mac 0.0.x's, until Reinstall)
engine_current() { [ "$(cat "$ENG/.som-source" 2>/dev/null || true)" = "$ENGINE_SHA256" ]; }

# --- Output and logging
log() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >>"$LOGFILE"; }
say() { echo "$*"; log "$*"; }
step() { echo "@step $*"; log "== $*"; }
phase() { echo "@phase $1"; }
warn() { echo "@warn $*"; log "WARNING: $*"; }
die() { DIED=1; echo "@error $*"; log "ERROR: $*"; exit 1; }

watch_errors() {
  set -E
  trap 'LAST_ERR_LINE=$LINENO LAST_ERR_CMD=$BASH_COMMAND' ERR
}

log_unexpected() {
  local cmd=${LAST_ERR_CMD%%[[:space:]]*}
  [ "$2" -ne 0 ] && [ -z "$DIED" ] || return 0
  case $cmd in ''|*[!a-zA-Z0-9_-]*) cmd=unknown ;; esac
  log "ERROR: $1 failed (status $2) at line ${LAST_ERR_LINE:-unknown}: $cmd" || true
}

# run <command...>: a change to the system (only printed in a dry run)
run() {
  if [ -n "$DRY" ]; then
    printf '[dry-run]'; printf ' %q' "$@"; printf '\n'
  else
    { printf '+'; printf ' %q' "$@"; printf '\n'; } >>"$LOGFILE"
    "$@"
  fi
}

# put <file> <mode>: writes stdin to <file> atomically (a running bash may be reading it)
put() {
  if [ -n "$DRY" ]; then
    cat >/dev/null
    echo "[dry-run] write $1"
    return
  fi
  log "+ write $1"
  # (chained: where set -e doesn't hold, a failed step still fails it, and nothing is renamed)
  cat >"$1.new.$$" && chmod "$2" "$1.new.$$" && mv -f "$1.new.$$" "$1"
}

# copy_atomic <src> <dst> <mode> (chained as put is)
copy_atomic() { run cp "$1" "$2.new.$$" && run chmod "$3" "$2.new.$$" && run mv -f "$2.new.$$" "$2"; }

sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
is_macho() { [ -f "$1" ] && file -b "$1" 2>/dev/null | grep -q '^Mach-O'; }
json_get() { plutil -extract "$2" raw -o - "$1" 2>/dev/null || true; }   # <file> <keypath>

# --- Detection

# What sits at Broadsword's preloaders:
#   stock     the real preloaders, no bin-real
#   ours      SWTOR on Mac's wrapper
#   replaced  real preloaders back in bin, but bin-real still there (a launcher update
#             replaced the wrapper)
#   personal  the developer's own setup (swtor-mac-proper, reads ~/.config/swtor-mac/env)
#   foreign   some other wrapper
#   missing   no official Wine
wrapper_state_of() {
  local f="$BS_WINE/bin/$1"
  if [ ! -e "$f" ]; then echo missing
  elif is_macho "$f"; then
    if [ -e "$BS_WINE/bin-real/$1" ]; then echo replaced; else echo stock; fi
  elif grep -q 'SWTOR_ON_MAC_WRAPPER' "$f" 2>/dev/null; then
    # ours only if it reads this install's settings: a copy of the template with @CONF@ not
    # filled in (or one naming another env) finds none and runs Broadsword's Wine, so it is
    # repaired like a wrapper a launcher update replaced
    if grep -qxF "CONF=\"$SOM/env\"" "$f"; then echo ours; else echo replaced; fi
  elif grep -q '\.config/swtor-mac/env' "$f" 2>/dev/null; then echo personal
  else echo foreign
  fi
}
wrapper_state() {
  local a b
  a=$(wrapper_state_of wine64-preloader)
  b=$(wrapper_state_of wine-preloader)
  if [ "$a" = "$b" ]; then echo "$a"
  elif [ "$a" = missing ] || [ "$b" = missing ]; then echo missing
  else echo foreign
  fi
}

# The processes that matter for install/uninstall, one per line, "<kind> <pid> <program>":
#   helper    Broadsword's mac_wine (registry token, graphics settings): it can outlive the
#             launcher, waiting for its last Wine calls; Broadsword's, never ended, keeps
#             nothing from going ahead
#   launcher  the official launcher (anything else in its app)
#   game      the game, swtor.exe or its DirectX 12 client swtor_RC2.exe (any engine)
#   wine      a wineserver of Broadsword's Wine: a Wine session of it is running
#   bswine    any other process of Broadsword's Wine (without its wineserver: a leftover,
#             e.g. of a game start while the hook was not active)
#   session   a wineserver of SWTOR on Mac's engine: a Wine session of it is running
#   engine    any other process of SWTOR on Mac's engine (its folder, or CrossOver's
#             winetemp-<loader inode>-... hard links of its loader)
# Programs are matched by their real executable (proc_pidpath, from hold-launcher --paths):
# Wine 11 rewrites argv[0], so ps shows C:\...\name.exe for its processes. The game is still
# found by that name (C:\...\swtor.exe, or a winetemp/... or Game Mode .../swtor.exe path).
# In a sandbox only the sandbox's launcher and game count (another sandbox's test run, or the
# real game, must not stop this one).
proc_list() {
  local helper="$RES/helpers/hold-launcher" r="" rr=""
  if [ -n "$ROOT" ]; then r="$ROOT/"; rr="$(cd "$ROOT" 2>/dev/null && pwd -P)"; rr="${rr:+$rr/}"; rr="${rr:-$r}"; fi
  { if [ -x "$helper" ]; then "$helper" --paths 2>/dev/null | sed 's/^/P /'; fi
    ps -axww -o pid=,comm= 2>/dev/null | sed 's/^ */C /'; } |
  awk -v a="$BS_APP/" -v w="$BS_WINE/" -v e="$ENG/" -v s="$ENG/bin/wineserver" -v t="$(winetemp_tag)" -v r="$r" -v rr="$rr" '
    $1 == "P" { x = $0; sub(/^P [0-9]+ /, "", x); real[$2] = x; next }
    { pid = $2; prog = $0; sub(/^C [0-9]+ /, "", prog)
      exe = (pid in real) ? real[pid] : prog
      sub(/\/lib\/wine\/\.\.\/\.\.\/bin\//, "/bin/", exe) }   # a wineserver started by wine
    { ours = r == "" || index(exe, r) == 1 || index(exe, rr) == 1 || index(prog, r) == 1 || index(prog, rr) == 1 ||
        (t != "" && index(exe, t)) }
    exe == a "Contents/MacOS/mac_wine" { print "helper", pid, prog; next }
    index(prog, a) || index(exe, a) || (ours && prog ~ /\/Star Wars - The Old Republic Launcher$/) { print "launcher", pid, prog; next }
    ours && (tolower(prog) ~ /[\/\\]swtor(_rc2)?\.exe$/ || tolower(exe) ~ /\/swtor(_rc2)?\.exe$/) { print "game", pid, prog; next }
    index(exe, w) && exe ~ /\/wineserver$/ { print "wine", pid, prog; next }
    index(exe, w) { print "bswine", pid, prog; next }
    exe == s { print "session", pid, prog; next }
    index(exe, e) == 1 || (t != "" && index(exe, t)) { print "engine", pid, prog }' || true
}

# busy_of <proc_list output>: what keeps install/uninstall from going ahead, the first of
# launcher, game, wine, session; else leftovers (only processes of SWTOR on Mac's engine
# without its wineserver, or of Broadsword's Wine without its wineserver: what is left of a
# session whose server is gone), else none. (Broadsword's mac_wine counts for none of them.)
busy_of() {
  local k
  for k in launcher game wine session; do
    if printf '%s\n' "$1" | grep -q "^$k "; then echo "$k"; return; fi
  done
  if printf '%s\n' "$1" | grep -q -e '^engine ' -e '^bswine '; then echo leftovers; else echo none; fi
}

# proc_names <proc_list output> <kind>...: the programs' names, "a, b"
proc_names() {
  local l=$1; shift
  printf '%s\n' "$l" | awk -v k=" $* " 'index(k, " " $1 " ") { $1 = ""; $2 = ""; sub(/^ +/, ""); n = split($0, p, /[\/\\]/); print p[n] }' |
    sort -u | tr '\n' ',' | sed 's/,$//; s/,/, /g'
}

# busy_message <kind> <proc_list output>: why install/uninstall cannot go ahead
busy_message() {
  case "$1" in
    launcher) echo "Quit the SWTOR launcher first. Still running: $(proc_names "$2" launcher)" ;;
    game) echo "Quit the game first. Still running: $(proc_names "$2" game)" ;;
    wine) echo "Quit the SWTOR launcher and the game first: Broadsword's Wine is still running ($(proc_names "$2" wine bswine))." ;;
    session) echo "SWTOR on Mac's Wine is still running (a Wine session: $(proc_names "$2" session)$(n=$(proc_names "$2" engine); [ -z "$n" ] || echo ", $n")). It ends by itself about 10 seconds after the launcher and the game have quit; try again then." ;;
  esac
}

# Is anything running that install/uninstall must wait for? (leftovers do not count: they
# are ended first, see end_leftovers)
running_now() { case "$(busy_of "$(proc_list)")" in launcher|game|wine|session) return 0 ;; esac; return 1; }

# Ends leftover Wine processes of SWTOR on Mac's engine and of Broadsword's Wine: only when
# nothing else of SWTOR runs (no launcher, game, or wineserver of either), so they cannot
# belong to a Wine session. Only processes running from the engine's folder or from hard links
# of its loader, or from Broadsword's Wine folder (Broadsword's mac_wine is left alone); each
# is logged.
end_leftovers() {
  local l pids names
  l=$(proc_list)
  [ "$(busy_of "$l")" = leftovers ] || return 0
  pids=$(printf '%s\n' "$l" | awk '$1 == "engine" || $1 == "bswine" { print $2 }' | tr '\n' ' ')
  names=$(proc_names "$l" engine bswine)
  if [ -n "$DRY" ]; then echo "[dry-run] end leftover Wine processes: $names (${pids% })"; return 0; fi
  # shellcheck disable=SC2086
  kill -9 $pids 2>/dev/null || true
  say "Ended leftover Wine processes (no Wine session was running): $names (pids ${pids% })"
}

# CrossOver's ntdll runs Wine processes of an engine from hard links in
# winetemp-<loader inode>-<size>-... (CrossOver 26: only while WINEDLLPATH is set, as the
# wrapper does for the game with Game Mode on; CrossOver 24: always): the part of that name
# that is this engine's (nothing if there is no engine)
winetemp_tag() {
  local pre
  pre=$(engine_loader "$ENG")
  if [ -f "$pre" ]; then echo "/winetemp-$(stat -f '%i-%z' "$pre")-"; fi
}

rosetta_ok() { /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null; }

# macos_version: macOS's productVersion (in a sandbox, SWTOR_ON_MAC_MACOS_VERSION may stand in
# for it so tests can exercise the DirectX 12 macOS floor)
macos_version() {
  if [ -n "$ROOT" ] && [ -n "${SWTOR_ON_MAC_MACOS_VERSION:-}" ]; then
    echo "$SWTOR_ON_MAC_MACOS_VERSION"
  else
    sw_vers -productVersion 2>/dev/null || echo unknown
  fi
}

# dx12_supported: DirectX 12 (Mullion feature level 12_0, placement sparse resources) requires
# macOS 26.4 or later. DirectX 9 stays on macOS 26.0+.
MACOS_DX12_MIN=26.4
dx12_supported() {
  local v maj min
  v=$(macos_version)
  case "$v" in
    [0-9]*) ;;
    *) return 1 ;;
  esac
  IFS=. read -r maj min _ <<<"$v"
  case "$maj" in ''|*[!0-9]*) return 1 ;; esac
  case "${min:-0}" in ''|*[!0-9]*) min=0 ;; esac
  [ "$maj" -gt 26 ] || { [ "$maj" -eq 26 ] && [ "${min:-0}" -ge 4 ]; }
}

status() {
  local s l b
  echo "version=$VERSION"
  echo "d9mt=$D9MT_VERSION"
  # this version's engine (what Install puts in place)
  echo "engine=$ENGINE_NAME"
  echo "engine_id=$ENGINE_ID"
  echo "engine_title=$ENGINE_TITLE"
  echo "root=${ROOT:-/}"
  echo "official_app=$([ -d "$BS_APP" ] && echo yes || echo no)"
  echo "official_app_path=$BS_APP"
  echo "official_wine=$([ -x "$BS_WINE/bin/wine64" ] && echo yes || echo no)"
  echo "official_wine_path=$BS_WINE"
  echo "rosetta=$(rosetta_ok && echo yes || echo no)"
  echo "arch=$(uname -m)"
  echo "macos=$(macos_version)"
  echo "dx12_supported=$(dx12_supported && echo yes || echo no)"
  s=$(wrapper_state)
  echo "wrapper=$s"
  if [ -f "$MANIFEST" ]; then
    echo "installed=yes"
    echo "installed_version=$(json_get "$MANIFEST" version)"
    # whether Install wrote the files of the settings sets, and whether the installed env starts
    # DirectX 12 (and with which driver): Play waits for Update or Reinstall while that env runs
    # on files without the sets (sets_installed) or with a different DirectX 12 driver than this
    # build uses (e.g. a release app over a development build's gptk/mullion env)
    echo "settings_sets=$(sets_installed && echo yes || echo no)"
    echo "dx12=$(grep -qx 'SWTOR_DX12=1' "$SOM/env" 2>/dev/null && echo on || echo off)"
    echo "dx12_driver=$(dx12_driver)"
    echo "installed_dx12_driver=$({ [ ! -f "$SOM/env" ] || sed -n 's/^SWTOR_DX12_DRIVER=//p' "$SOM/env" 2>/dev/null | tail -1; } || true)"
    echo "installed_d9mt=$(json_get "$MANIFEST" d9mt)"
    # the engine in place (an install from 0.0.x: CrossOver 24.0.7 until Reinstall upgrades it)
    echo "installed_engine=$(json_get "$MANIFEST" engine)"
    echo "engine_current=$(engine_current && echo yes || echo no)"
    # whether the installed binaries are this app's: another version, or the same one with other
    # bytes (rehook puts those right; Install and Reinstall always do)
    echo "update_needed=$({ ! same_version || binaries_stale; } && echo yes || echo no)"
    # a newer version the wrapper's daily check found (the app then offers it through Sparkle)
    echo "update_available=$(head -1 "$SOM/update-available" 2>/dev/null || true)"
  else
    echo "installed=no"
  fi
  # busy: launcher, game, wine, session (install/uninstall wait for those: running=yes),
  # leftovers (they end them first), none; busy_detail: the programs' names
  l=$(proc_list)
  b=$(busy_of "$l")
  echo "busy=$b"
  case "$b" in
    launcher|game|wine) echo "busy_detail=$(proc_names "$l" "$b")"; echo "running=yes" ;;
    session) echo "busy_detail=$(proc_names "$l" session)"; echo "running=yes" ;;
    leftovers) echo "busy_detail=$(proc_names "$l" engine bswine)"; echo "running=no" ;;
    *) echo "busy_detail="; echo "running=no" ;;
  esac
  echo "app_dir=$SOM"
  echo "log_dir=$LOGS"
}

# --- Settings (the app's Settings window): $SETTINGS holds them as key=value; the env file,
# dxvk.conf, the prefix's Mac driver options (RetinaMode; for swtor.exe PhysicalKeyboard,
# RawMouseWhenCursorHidden, RawMouseGameControllerScale, NativeFullscreen) and the engine's Mac
# driver are made from it. They survive a reinstall.
#   physkeys    "Game keys by keyboard position": swtor.exe gets PhysicalKeyboard=y
#   rawmouse    "Raw mouse-look": swtor.exe gets RawMouseWhenCursorHidden=y (while the game
#               hides the cursor: the mouse's own moves, from GCMouse, sent by the driver's
#               input thread, the macOS cursor frozen; patches/winemac-swgl-*.patch)
#   mousespeed  "Mouse-Look Speed": RawMouseGameControllerScale for swtor.exe, a factor on the
#               macOS pointer's speed (1: as with SWTOR on Mac 0.0.x)
#   hudpos      "Metal HUD Position" (with hud on): MTL_HUD_ALIGNMENT, one of HUD_POSITIONS
#               (libMTLHud's values). A triple-click inside the HUD's area opens macOS's HUD
#               settings panel, also while Shift+F9 hides the HUD: top center by default, where
#               SWTOR has no buttons that get clicked quickly (top right, libMTLHud's own
#               default, has character creation's Randomize and sliders)
#   fpslimit    "Frame Rate Limit": off or a rate; the wrapper sets d9mt's D9MT_FPS_CAP for the
#               game from SWTOR_FPS_LIMIT in the env file
#   fpsbattery  "Only on battery": the limit only if the Mac runs on battery when the game
#               starts (SWTOR_FPS_LIMIT_BATTERY=1; the wrapper asks pmset once)
#   nativefs    "Native fullscreen (own Space)": swtor.exe gets NativeFullscreen=y (the app's Mac
#               driver moves the game's borderless screen-covering window into a fullscreen Space
#               of its own); the wrapper turns on the driver's nativefs debug channel for the game
#               from SWTOR_NATIVE_FULLSCREEN=1 in the env file (its NATIVEFS: lines). Off by
#               default; Settings shows it in every build
#   dx12        "DirectX 12 (experimental)", macOS 26.4 or later (dx12_on): the wrapper starts
#               Broadsword's DirectX 12 client, swtor_RC2.exe, instead of swtor.exe
#   dx12driver  its driver, one of DX12_DRIVERS: mullion-mtl3 (default; bundled Mullion on
#               Metal 3, MULLION_D3D12_METAL4=0), mullion (bundled Mullion, Metal 4 where macOS
#               has it), gptk (Apple's D3DMetal from the engine) or gptk-mtl3 (D3DMetal on Metal 3,
#               D3DM_MTL4=0). Development builds only: release builds always use mullion-mtl3
#               regardless of any value carried over in settings.conf
#   dx12fps     "DirectX 12 Frame Rate Limit": off or one of FPS_LIMITS; with a Mullion driver,
#               Mullion's d3d12.preferredMaxFrameRate in env's MULLION_CONFIG
#   dx12fit     "Fit the game window to the screen at each start", on by default: Play SWTOR runs
#               fit-window (cmd_fit_window) before it opens the launcher; nothing in env
# With physkeys, rawmouse or nativefs on, the engine's Mac driver is the app's patched build
# (Resources/wine/), else the engine's own (install_winemac).
# A key that left this list is read nowhere, and write_settings leaves it out of the file: flushcap
# ("Fewer GPU Batches", 0.1.7 to 0.1.9; d9mt's swtor profile caps flushes itself since d9mt #222,
# so the app never sets D9MT_FLUSH_CAP)
SETTING_KEYS="retina metalfx hud gamemode vsync debug memory updates physkeys rawmouse mousespeed hudpos fpslimit fpsbattery overlay overlaylines overlaypos overlayoffset nativefs dx12 dx12driver dx12fps dx12fit"
METALFX_MODES="off quality balanced performance"
MOUSE_SPEEDS="0.5 0.75 1 1.25 1.5 1.75 2 2.5 3"
HUD_POSITIONS="topleft topcenter topright centerleft centered centerright bottomleft bottomcenter bottomright"
OVERLAY_POSITIONS="top-left top-center top-right center-left center center-right bottom-left bottom-center bottom-right"
FPS_LIMITS="off 30 40 45 60"
DX12_DRIVERS="mullion mullion-mtl3 gptk gptk-mtl3"
setting_default() {
  case "$1" in
    retina|gamemode|vsync|updates|rawmouse|dx12fit) echo on ;;
    debug) if [ "$CHANNEL" = dev ]; then echo on; else echo off; fi ;;
    metalfx|hud|overlay|physkeys|fpslimit|fpsbattery|nativefs|dx12|dx12fps) echo off ;;
    dx12driver) echo mullion-mtl3 ;;
    memory) echo auto ;;
    mousespeed) echo 1 ;;
    hudpos) echo topcenter ;;
    overlaylines) echo fps,frametime,draws,version ;;
    overlaypos) echo top-right ;;
    overlayoffset) echo 0,0 ;;
  esac
}
# in_list <value> <list>: the value is exactly one of the list's words (not two of them with a
# space between, which env would then run as a command)
in_list() { local w; for w in $2; do [ "$w" = "$1" ] && return 0; done; return 1; }
setting_valid() { # <key> <value>
  case "$1:$2" in
    retina:on|retina:off|hud:on|hud:off|gamemode:on|gamemode:off|vsync:on|vsync:off) return 0 ;;
    debug:on|debug:off|updates:on|updates:off|physkeys:on|physkeys:off) return 0 ;;
    rawmouse:on|rawmouse:off|fpsbattery:on|fpsbattery:off|dx12:on|dx12:off) return 0 ;;
    overlay:on|overlay:off) return 0 ;;
    metalfx:*) in_list "$2" "$METALFX_MODES" && return 0 ;;
    overlaypos:*) in_list "$2" "$OVERLAY_POSITIONS" && return 0 ;;
    nativefs:on|nativefs:off|dx12fit:on|dx12fit:off) return 0 ;;
    memory:auto|memory:low|memory:medium|memory:high|memory:ultra|memory:unlimited) return 0 ;;
    mousespeed:*) in_list "$2" "$MOUSE_SPEEDS" && return 0 ;;
    hudpos:*) in_list "$2" "$HUD_POSITIONS" && return 0 ;;
    fpslimit:*|dx12fps:*) in_list "$2" "$FPS_LIMITS" && return 0 ;;
    dx12driver:*) in_list "$2" "$DX12_DRIVERS" && return 0 ;;
  esac
  return 1
}
validated_setting() {
  local rest line lines="" x y pair='^[+-]?[0-9]{1,4},[+-]?[0-9]{1,4}$'
  case "$1" in
    overlaylines)
      rest=$2,
      while [ -n "$rest" ]; do
        line=${rest%%,*}
        rest=${rest#*,}
        in_list "$line" "fps frametime gpu draws cpu switches version" || return 1
        case ",$lines," in *",$line,"*) ;; *) lines="${lines:+$lines,}$line" ;; esac
      done
      echo "$lines" ;;
    overlayoffset)
      [[ $2 =~ $pair ]] || return 1
      x=${2%,*} y=${2#*,}
      [ "$x" -ge -4096 ] && [ "$x" -le 4096 ] && [ "$y" -ge -4096 ] && [ "$y" -le 4096 ] || return 1
      echo "$x,$y" ;;
    *) setting_valid "$1" "$2" && echo "$2" ;;
  esac
}
# Settings per renderer (development builds): DirectX 9 and DirectX 12 each keep a set of their
# own, and the dx12 switch picks the one in effect; turning it on or off swaps the whole set.
#   global       the same for both: Debug Logging, the update check, and the DirectX 12
#                settings themselves (only the DirectX 12 set reads its driver, frame limit and
#                window fit)
#   DX9 only     d9mt's settings, and the ones that don't work with the DirectX 12 client (Jan's
#                list, 2026-11-26): off in the DirectX 12 set, which doesn't keep them, and
#                greyed out in Settings while it is in effect
#   the rest     per renderer: hud, hudpos (Retina mode is global: Wine's Mac driver reads it
#                for the whole prefix, not per program)
# settings.conf keeps the DirectX 9 set as before (key=value, which a release build reads as
# its own) and the DirectX 12 set's as dx12.<key>=value. A DirectX 12 set not written yet starts
# as the DirectX 9 set (a file of an earlier version), its DX9-only settings off.
SETTINGS_GLOBAL="debug updates retina metalfx dx12 dx12driver dx12fps dx12fit"
SETTINGS_DX9_ONLY="gamemode vsync memory physkeys rawmouse mousespeed fpslimit fpsbattery overlay overlaylines overlaypos overlayoffset nativefs"
# load_settings: settings.conf read once, into SETTINGS_TEXT, which every setting this command
# reads comes from; status 1 if it is there but the read failed. settings.conf is written only
# from a read that succeeded (at som.sh's start, and again under the lock before a change), so a
# read error never turns into defaults written over it.
load_settings() {
  SETTINGS_TEXT=""
  [ -e "$SETTINGS" ] || return 0
  SETTINGS_TEXT=$(cat "$SETTINGS" 2>/dev/null) || return 1
}
SETTINGS_ERROR="Settings can't be read: $SETTINGS. Fix its permissions, then try again."
# has_two_sets: settings.conf (as read) has the DirectX 12 set's lines
has_two_sets() { printf '%s\n' "$SETTINGS_TEXT" | grep -q '^dx12\.'; }
# stored <name>: the value settings.conf has for <key> or dx12.<key>, if it is a valid one
stored() {
  local v
  # (the name compared as it is: no pattern; the last line of it counts)
  v=$(printf '%s\n' "$SETTINGS_TEXT" | awk -v k="$1" 'index($0, k "=") == 1 { v = substr($0, length(k) + 2) } END { print v }')
  validated_setting "${1#dx12.}" "$v" || true
}
# off_value <key>: a DX9-only setting's value in the DirectX 12 set (what does nothing)
off_value() {
  case "$1" in memory|mousespeed|overlaylines|overlaypos|overlayoffset) setting_default "$1" ;; *) echo off ;; esac
}
# set_value <dx9|dx12> <key>: that set's value: the DirectX 12 set's own (a global setting's,
# or a DX9-only one's off value), else the DirectX 9 set's, else the default
set_value() {
  local v=""
  if [ "$1" = dx12 ] && ! in_list "$2" "$SETTINGS_GLOBAL"; then
    if in_list "$2" "$SETTINGS_DX9_ONLY"; then off_value "$2"; return; fi
    v=$(stored "dx12.$2")
  fi
  [ -n "$v" ] || v=$(stored "$2")
  [ -n "$v" ] || v=$(setting_default "$2")
  echo "$v"
}
# sets_installed: Install (or Update) of a build with the settings sets wrote the wrapper, env and
# the prefix's values (the manifest's settings_sets); before, they are an earlier build's, which
# start swtor_RC2.exe with the DirectX 9 set's values whatever the window shows
sets_installed() { [ "$(json_get "$MANIFEST" settings_sets)" = yes ]; }
# settings_set: the set chosen in Settings, dx12 with DirectX 12 on (macOS 26.4+), else dx9
settings_set() { if dx12_supported && [ "$(set_value dx9 dx12)" = on ]; then echo dx12; else echo dx9; fi; }
# The files made from the settings hold both sets where they differ: env's game settings,
# dxvk.conf and the prefix's values for every program and for swtor.exe are the DirectX 9 set's;
# swtor_RC2.exe's values (dx12_reg) and env's DirectX 12 lines are the DirectX 12 set's. So the
# wrapper runs the set of the client that actually starts: swtor.exe, also when DirectX 12 falls
# back to it (no swtor_RC2.exe, no driver, macOS below 26.4), with the DirectX 9 set.
setting() { set_value dx9 "$1"; }   # <key>: the DirectX 9 set's value (a global one's too)
# shown <key>: its value in the set chosen in Settings (what the window shows and set changes);
# release builds always report the effective DirectX 12 driver (mullion-mtl3)
shown() {
  if [ "$1" = dx12driver ]; then dx12_driver
  elif in_list "$1" "$SETTINGS_GLOBAL"; then set_value dx9 "$1"
  else set_value "$(settings_set)" "$1"
  fi
}

# Is DirectX 12 in effect? Needs macOS 26.4 or later (dx12_supported): below that, a carried-over
# dx12=on in settings.conf falls back cleanly to DirectX 9 (swtor.exe).
dx12_on() { dx12_supported && [ "$(setting dx12)" = on ]; }
# Effective DirectX 12 driver: release builds always use Mullion on Metal 3 (mullion-mtl3),
# ignoring any other value carried over in settings.conf from a development build.
dx12_driver() { if [ "$CHANNEL" != dev ]; then echo mullion-mtl3; else setting dx12driver; fi; }
# Is the effective DirectX 12 driver there to run? (D3DMetal comes with the engine)
dx12_driver_ok() {
  case "$(dx12_driver)" in
    gptk*) return 0 ;;
    mullion*) mullion_ready ;;
    *) return 1 ;;
  esac
}

# write_settings [<key> <value>]: settings.conf with every key of both sets, one of them changed
# in the set in effect (a global one in the DirectX 9 set's lines, which hold them)
write_settings() {
  local k v in=dx9 text
  if [ -n "${1:-}" ] && ! in_list "$1" "$SETTINGS_GLOBAL"; then in=$(settings_set); fi
  text=$({
    echo "# SWTOR on Mac settings (change them in the app: SWTOR on Mac > Settings…)"
    for k in $SETTING_KEYS; do
      v=$(set_value dx9 "$k")
      if [ "$k" = "${1:-}" ] && [ "$in" = dx9 ]; then v=$2; fi
      echo "$k=$v"
    done
    echo "# the DirectX 12 set: its own values of the settings above that"
    echo "# aren't global or DX9 only, in effect while dx12=on"
    for k in $SETTING_KEYS; do
      in_list "$k" "$SETTINGS_GLOBAL $SETTINGS_DX9_ONLY" && continue
      v=$(set_value dx12 "$k")
      if [ "$k" = "${1:-}" ] && [ "$in" = dx12 ]; then v=$2; fi
      echo "dx12.$k=$v"
    done
  })
  printf '%s\n' "$text" | put "$SETTINGS" 644 || return 1
  SETTINGS_TEXT=$text
}

# A development build's first install (and Reinstall) turns Debug Logging on once per dev
# version, so every test session logs STATS/HITCH/DIAG MEM; Settings can still turn it off,
# and it stays off until the next dev version. Release builds keep the setting as it is.
dev_defaults() {
  local mark="$SOM/dev-defaults"
  if [ "$CHANNEL" = dev ] && [ "$(sed -n 's/^debug-on=//p' "$mark" 2>/dev/null)" != "$VERSION" ]; then
    say "Development build $VERSION: Debug Logging on (Settings can turn it off)"
    write_settings debug on
    [ -n "$DRY" ] || echo "debug-on=$VERSION" | put "$mark" 644
  else
    write_settings
  fi
}

settings() {
  local k
  echo "installed=$([ -f "$MANIFEST" ] && echo yes || echo no)"
  if running_now; then echo "running=yes"; else echo "running=no"; fi
  for k in $SETTING_KEYS; do echo "$k=$(shown "$k")"; done
  # the set chosen (dx9, or dx12: DirectX 12 on), whether this macOS supports DirectX 12 (26.4+),
  # and the settings that don't work with DirectX 12 (Settings greys them out while its set is chosen)
  echo "dx12_supported=$(dx12_supported && echo yes || echo no)"
  echo "settings_set=$(settings_set)"
  echo "dx9_only=$SETTINGS_DX9_ONLY"
}

# set_reg <key> <name> <value>: a REG_SZ value in HKCU, written straight into the prefix's
# user.reg (Wine reads it when its wineserver starts; none may run now, see cmd_set). <key> as
# in user.reg's section headers, with doubled backslashes: Software\\Wine\\Mac Driver
set_reg() {
  local reg="$SOM/prefix/user.reg"
  [ -f "$reg" ] || die "The Wine prefix is missing ($reg). Reinstall SWTOR on Mac."
  if [ -n "$DRY" ]; then echo "[dry-run] $2=$3 under $1 in $reg"; return; fi
  log "+ $2=$3 under $1 in $reg"
  # the section header in user.reg is [<key>] <time>
  K="[$1]" N="\"$2\"=" V="$3" T="$(date +%s)" awk '
    BEGIN { k = ENVIRON["K"]; n = ENVIRON["N"]; line = n "\"" ENVIRON["V"] "\"" }
    index($0, "[") == 1 {
      if (pending) { print line; pending = 0 }
      insec = (substr($0, 1, length(k)) == k && substr($0, length(k) + 1, 1) == " ")
      if (insec) { found = 1; pending = 1 }
      print; next
    }
    insec && index($0, n) == 1 { next }
    pending && index($0, "#time=") == 1 { print; next }
    pending { print line; pending = 0 }
    { print }
    END {
      if (pending) print line
      if (!found) { print ""; print k " " ENVIRON["T"]; print line }
    }' "$reg" >"$reg.new.$$"
  mv -f "$reg.new.$$" "$reg"
}

# DirectX 12's per-program Wine settings, straight in the prefix's user.reg (no Wine may run, as
# for set_reg). With dx12_on, swtor_RC2.exe gets the DirectX 12 set's values (the mouse-look
# fix, game keys by position, raw mouse-look and its speed and native fullscreen: DX9 only, so
# off; ThreadCpuStats) and Wine's builtin d3d9, so d9mt and its Metal bridge stay out of the Direct3D 12 process.
# Otherwise every AppDefaults\swtor_RC2.exe key goes. (The DllOverrides value only counts without a d3d9 entry in
# WINEDLLOVERRIDES, which Wine asks first: env has d3d9=n,b for every process, so the wrapper
# also sets WINEDLLOVERRIDES=d3d9=b for swtor_RC2.exe. That one is what keeps d9mt out.)
dx12_reg() {
  local reg="$SOM/prefix/user.reg" k='Software\\Wine\\AppDefaults\\swtor_RC2.exe'
  if [ -n "$DRY" ]; then echo "[dry-run] DirectX 12's Wine settings for swtor_RC2.exe: $(dx12_on && echo written || echo removed) in $reg"; return; fi
  if dx12_on; then
    set_reg "$k\\\\X11 Driver" GrabPointer n
    set_reg "$k\\\\Mac Driver" PhysicalKeyboard "$([ "$(set_value dx12 physkeys)" = on ] && echo y || echo n)"
    set_reg "$k\\\\Mac Driver" RawMouseWhenCursorHidden "$([ "$(set_value dx12 rawmouse)" = on ] && echo y || echo n)"
    set_reg "$k\\\\Mac Driver" RawMouseGameControllerScale "$(set_value dx12 mousespeed)"
    set_reg "$k\\\\Mac Driver" NativeFullscreen "$([ "$(set_value dx12 nativefs)" = on ] && echo y || echo n)"
    set_reg "$k\\\\Mac Driver" ThreadCpuStats y
    set_reg "$k\\\\DllOverrides" d3d9 builtin
  elif [ -f "$reg" ] && grep -qiF "[$k" "$reg"; then
    log "+ removing $k from $reg"
    # every section of that key or below it, up to the next section header, with the blank
    # line before it (blank lines wait for the next line to say whether they stay)
    K="[$k" awk 'BEGIN { k = tolower(ENVIRON["K"]) }
      index($0, "[") == 1 { h = tolower($0); c = substr(h, length(k) + 1, 1); drop = substr(h, 1, length(k)) == k && (c == "]" || c == "\\")
        if (!drop) { printf "%s", blank; print }
        blank = ""; next }
      drop { next }
      $0 == "" { blank = blank "\n"; next }
      { printf "%s", blank; blank = ""; print }
      END { printf "%s", blank }' "$reg" >"$reg.new.$$"
    mv -f "$reg.new.$$" "$reg"
  fi
}

SET_KEPT="" SET_COPIED="" SET_PATHS="" SET_DRIVER=""

keep_settings() {
  local w=engine/lib/wine t=engine/lib/wine/dxgi/dxmt e f files="" saved
  SET_KEPT=$(mktemp -d "$SOM/.set.XXXXXX")
  case "$1" in
    physkeys|rawmouse|nativefs)
      for e in $WINEMAC_FILES; do files="$files $w/${e%%:*}.stock"; done
      for f in $(winemac_order "$SET_DRIVER"); do files="$files $w/$f"; done
      files="$files install-manifest.json prefix/user.reg settings.conf env" ;;
    dx12|dx12driver)
      if [ "$SET_DRIVER" = on ]; then
        for e in $ENGINE_DXMT_FILES; do files="$files $t/${e%%:*}.stock"; done
        for f in $MULLION_FILES; do files="$files $t/$f"; done
        files="$files $MULLION_CORE_REL"
        for f in $MULLION_OLD_FILES; do files="$files $t/$f"; done
        files="$files $t/.mullion settings.conf prefix/user.reg env"
      else
        files="$t/.mullion env $MULLION_CORE_REL"
        for e in $ENGINE_DXMT_FILES; do files="$files $t/${e%%:*}"; done
        for f in $(mullion_only_files); do files="$files $t/$f"; done
        files="$files $t/x86_64-unix/winemetal.so settings.conf prefix/user.reg"
      fi ;;
    *) files="settings.conf prefix/user.reg" ;;
  esac
  for f in $files dxvk.conf; do
    [ ! -e "$SOM/$f.new.$$" ] && [ ! -L "$SOM/$f.new.$$" ] || die "Cannot stage $SOM/$f."
    saved="$SET_KEPT/${f//\//_}"
    if [ -e "$SOM/$f" ] || [ -L "$SOM/$f" ]; then
      [ ! -d "$SOM/$f" ] && { [ -f "$SOM/$f" ] || [ -L "$SOM/$f" ]; } ||
        die "Unexpected file at $SOM/$f."
      case "$f" in *.stock) [ ! -L "$SOM/$f" ] || die "Unexpected link at $SOM/$f." ;; esac
      cp -RPp "$SOM/$f" "$saved" || die "Could not keep a copy of $SOM/$f."
    fi
    SET_PATHS="$f $SET_PATHS"
  done
  SET_COPIED=1
}

on_set_exit() {
  local st=$? f saved failed=""
  trap '' TERM INT HUP
  set +e
  [ -z "$DRY" ] || return $st
  if [ $st -ne 0 ] && [ -n "$SET_COPIED" ]; then
    for f in $SET_PATHS; do
      rm -f "$SOM/$f.new.$$"
      saved="$SET_KEPT/${f//\//_}"
      if [ -e "$saved" ] || [ -L "$saved" ]; then
        if [ ! -L "$saved" ] && [ ! -L "$SOM/$f" ] && cmp -s "$saved" "$SOM/$f"; then continue; fi
        mv -f "$saved" "$SOM/$f" || failed=1
      elif [ -n "$SET_DRIVER" ]; then
        rm -f "$SOM/$f" || failed=1
      fi
    done
    if [ -z "$SET_DRIVER" ]; then
      load_settings && ( set -e; write_env >/dev/null )
    fi
    log "set failed (status $st)"
  fi
  if [ -n "$failed" ]; then
    warn "Could not restore all settings. Kept the remaining backups in $SET_KEPT."
  elif [ -n "$SET_KEPT" ]; then
    rm -rf "$SET_KEPT"
  fi
  rmdir "$SOM/.lock" 2>/dev/null || true
}

cmd_set() {
  local key="${1:-}" value="${2:-}"
  value=$(validated_setting "$key" "$value") || { echo "@error Unknown setting: $key=${2:-}"; exit 2; }
  if [ "$key" = dx12driver ] && [ "$CHANNEL" != dev ]; then
    die "DirectX 12 Driver selection is in development builds only; releases use Mullion (Metal 3)."
  fi
  case "$key" in dx12|dx12driver|dx12fps|dx12fit) dx12_supported || die "DirectX 12 requires macOS $MACOS_DX12_MIN or later." ;; esac
  [ -f "$MANIFEST" ] || die "SWTOR on Mac is not installed."
  # an install from 0.0.x runs on its own engine until Reinstall upgrades it: settings written
  # for this version's engine would break it
  engine_current || die "SWTOR on Mac $(json_get "$MANIFEST" version) is installed. Click Reinstall to update it to $VERSION (with its new Wine engine) first, then change the settings."
  if [ -z "$DRY" ]; then mkdir -p "$LOGS"; LOGFILE="$LOGS/install.log"; fi
  log "---- set $key=$value"
  case "$key" in
    retina|physkeys|rawmouse|mousespeed|nativefs|dx12|dx12driver)
      # Wine keeps the registry in its wineserver and writes it back on exit
      end_leftovers
      ! running_now || die "Quit the SWTOR launcher and the game to change $([ "$key" = retina ] && echo "Retina mode" || echo "this setting")." ;;
  esac
  lock
  trap on_set_exit EXIT
  trap 'exit 143' TERM INT HUP
  # (read again with the lock: a change that finished since som.sh started is kept)
  load_settings || die "$SETTINGS_ERROR"
  # (with the lock: the DirectX 12 switch can't change meanwhile)
  if [ "$(settings_set)" = dx12 ] && in_list "$key" "$SETTINGS_DX9_ONLY"; then
    die "This setting doesn't work with DirectX 12. Turn DirectX 12 off to change it (it keeps its value for DirectX 9)."
  fi
  # an earlier build's install runs its own wrapper and files, which don't know the DirectX 12
  # set (sets_installed)
  if ! sets_installed && { [ "$key" = dx12 ] || { [ "$(settings_set)" = dx12 ] && ! in_list "$key" "$SETTINGS_GLOBAL"; }; }; then
    if [ "$(json_get "$MANIFEST" version)" != "$VERSION" ]; then
      die "SWTOR on Mac $(json_get "$MANIFEST" version) is installed. Click Update to $VERSION first, then change DirectX 12's settings."
    fi
    die "The installed SWTOR on Mac is an earlier build of $VERSION. Click Reinstall first, then change DirectX 12's settings."
  fi
  case "$key" in
    physkeys|rawmouse|nativefs) SET_DRIVER=$(winemac_wanted "$key" "$value") ;;
    dx12|dx12driver) SET_DRIVER=$(mullion_wanted "$key" "$value") ;;
  esac
  if [ -z "$DRY" ]; then keep_settings "$key"; fi
  # (a setting of the DirectX 12 set changes only its lines and env's DirectX 12 ones)
  if [ "$(settings_set)" = dx12 ] && ! in_list "$key" "$SETTINGS_GLOBAL"; then
    write_settings "$key" "$value"
    write_env >/dev/null
    SET_COPIED=""
    echo "@done $key=$value (DirectX 12). It takes effect the next time the game starts."
    return 0
  fi
  case "$key" in
    retina) set_reg 'Software\\Wine\\Mac Driver' RetinaMode "$([ "$value" = on ] && echo y || echo n)" ;;
    physkeys)
      install_winemac "$SET_DRIVER"
      set_reg 'Software\\Wine\\AppDefaults\\swtor.exe\\Mac Driver' PhysicalKeyboard "$([ "$value" = on ] && echo y || echo n)" ;;
    rawmouse)
      install_winemac "$SET_DRIVER"
      set_reg 'Software\\Wine\\AppDefaults\\swtor.exe\\Mac Driver' RawMouseWhenCursorHidden "$([ "$value" = on ] && echo y || echo n)" ;;
    mousespeed) set_reg 'Software\\Wine\\AppDefaults\\swtor.exe\\Mac Driver' RawMouseGameControllerScale "$value" ;;
    nativefs)
      install_winemac "$SET_DRIVER"
      set_reg 'Software\\Wine\\AppDefaults\\swtor.exe\\Mac Driver' NativeFullscreen "$([ "$value" = on ] && echo y || echo n)" ;;
    dx12|dx12driver) install_mullion "$SET_DRIVER" ;;
  esac
  write_settings "$key" "$value"
  # (swtor_RC2.exe's values: the DirectX 12 set's, from the settings just written)
  case "$key" in physkeys|rawmouse|mousespeed|nativefs|dx12) dx12_reg ;; esac
  write_env >/dev/null
  write_dxvk_conf
  SET_COPIED=""
  echo "@done $key=$value. It takes effect the next time the game starts."
}

# --- Install steps

preflight() {
  [ "$(uname -m)" = arm64 ] || die "SWTOR on Mac needs a Mac with Apple Silicon."
  [ -d "$BS_APP" ] && [ -x "$BS_WINE/bin/wine64" ] ||
    die "The official SWTOR Mac app was not found. Install SWTOR from the official website (https://www.swtor.com) first, start it once so it sets up the game, then try again."
  rosetta_ok || die "Rosetta is not installed. Start the official SWTOR app once (macOS offers to install Rosetta), then try again."
  check_not_running
}

# Refuses while the launcher, the game or a Wine session runs; leftover Wine processes of the
# engine are ended first (logged)
check_not_running() {
  local l b
  end_leftovers
  l=$(proc_list)
  b=$(busy_of "$l")
  case "$b" in launcher|game|wine|session) die "$(busy_message "$b" "$l")" ;; esac
}

# check_wrapper <install|uninstall>: refuse over a wrapper that is not ours unless forced
check_wrapper() {
  WRAPPER_STATE=$(wrapper_state)
  case "$WRAPPER_STATE" in
    missing) die "Broadsword's Wine folder is incomplete ($BS_WINE/bin). Repair the official install first." ;;
    personal|foreign)
      if [ -z "$FORCE" ]; then
        [ "$WRAPPER_STATE" = personal ] &&
          die "Broadsword's Wine folder has a different Wine wrapper installed: the developer setup from swtor-mac-proper (it reads ~/.config/swtor-mac/env). SWTOR on Mac leaves it alone unless you confirm."
        die "Broadsword's Wine folder has a different Wine wrapper installed (not SWTOR on Mac's). SWTOR on Mac leaves it alone unless you confirm."
      fi
      warn "Replacing a $WRAPPER_STATE Wine wrapper (confirmed); a copy is kept in $SOM/backup"
      backup_foreign "$1" ;;
    replaced)
      # (our own wrapper not filled in for this install, see wrapper_state_of: ours to repair)
      [ -f "$MANIFEST" ] || [ -n "$FORCE" ] || grep -q SWTOR_ON_MAC_WRAPPER "$BS_WINE/bin/wine64-preloader" 2>/dev/null ||
        die "Broadsword's Wine folder has leftovers of a Wine wrapper that is not SWTOR on Mac's ($BS_WINE/bin-real). SWTOR on Mac leaves them alone unless you confirm." ;;
  esac
}

# A copy of a wrapper that is not ours (and its helpers), so it can be put back by hand
backup_foreign() {
  local dst f
  dst="$SOM/backup/wrapper-before-$1-$(date +%Y%m%d-%H%M%S)"
  run mkdir -p "$dst/bin" "$dst/bin-real"
  for f in $PRELOADERS; do
    if [ -f "$BS_WINE/bin/$f" ] && ! is_macho "$BS_WINE/bin/$f"; then run cp -p "$BS_WINE/bin/$f" "$dst/bin/"; fi
  done
  for f in $HELPERS; do
    if [ -f "$BS_WINE/bin-real/$f" ]; then run cp -p "$BS_WINE/bin-real/$f" "$dst/bin-real/"; fi
  done
  say "Copy of the previous wrapper: $dst"
}

# fetch <url> <sha256> <size> <label> [<second url>]: verified download into the cache; sets
# FETCHED. A file of that name already in the cache is used if its checksum is right (one
# downloaded by hand, e.g. in a browser, works too). Up to FETCH_TRIES attempts at <url>, then,
# if that did not bring the file (anything but a full disk), FETCH_SECOND_TRIES at <second url>
# (the engine through GitHub's API, Accept: application/octet-stream: the same file at another
# signed address, which gets around a damaged copy on the way). An attempt that stops early (a
# dropped connection, a stall: under 10 KB/s for a minute) is resumed where it stopped; one
# that brought something else than the file (more than its size, or not an archive: a
# captive portal's or a proxy's page) starts over. Each attempt is logged (curl's status, the
# HTTP code, the size; the first bytes if they are not an archive; the checksum), and the
# message says what went wrong, with what arrived, and what to do. (curl alone reports success
# for a page sent with HTTP 200 and for a transfer without a length that breaks off: both used
# to end in "damaged (checksum mismatch)" with nothing in the log.) An incomplete download stays
# for the next try.
FETCH_TRIES=4
FETCH_SECOND_TRIES=2
in_downloads() ( cd "$dir" 2>/dev/null && "$@" ) 2>>"$LOGFILE"

download_unavailable() {
  die "The $label download was removed or cannot be read. Check your security software or antivirus exclusions for ~/Library/Caches/SWTOR on Mac/downloads and ~/Library/Application Support/SWTOR on Mac, then try again."
}

is_archive() {
  local magic
  magic=$(in_downloads head -c 6 "$part" | od -An -tx1 | tr -d ' \n') || download_unavailable
  [ "$magic" = fd377a585a00 ]
}

download_hash_failed() {
  in_downloads head -c 1 "$1" >/dev/null || download_unavailable
  die "Could not verify the $label download with shasum. Check install.log for details and try again."
}

mb() { echo $((($1 + 524288) / 1048576)); }
thousands() { echo "$1" | sed -e :a -e 's/^\([0-9]\{1,\}\)\([0-9]\{3\}\)/\1,\2/;ta'; }   # 234978748 -> 234,978,748

# fetch_source <url> <tries> [<header>]: attempts at <url> into $f.part (fetch's locals f, sha,
# size, label, dir); sets OUT: ok ($f.part is the file, verified), empty, page (a web page),
# notfile (something else), stopped (an incomplete archive, kept), wrong (another file of the
# size or bigger), and GOT, CURL_RC, START, ACTUAL
fetch_source() {
  local url=$1 tries=$2 hdr=${3:-} try pid http info="$dir/.curl-info" h=()
  [ -z "$hdr" ] || h=(-H "$hdr")
  CURL_RC=0 GOT=0 START="" ACTUAL=""
  for try in $(seq 1 "$tries"); do
    # a partial download is resumed only if it is the start of the archive
    if [ -f "$f.part" ]; then
      GOT=$(in_downloads stat -f %z "$part") || download_unavailable
      if [ "$GOT" -gt "$size" ] || ! is_archive; then
        log "attempt $try: the partial download ($GOT bytes) is not the start of the file; starting over"
        rm -f "$f.part"
      elif [ "$GOT" -eq "$size" ]; then
        break
      else
        log "attempt $try: resuming at $GOT of $size bytes"
      fi
    fi
    CURL_RC=0
    curl -fsSL --connect-timeout 20 --speed-limit 10240 --speed-time 60 -C - ${h[@]+"${h[@]}"} \
      -w '%{http_code}' -o "$f.part" "$url" >"$info" 2>>"$LOGFILE" &
    pid=$!
    FETCH_PID=$pid
    while kill -0 "$pid" 2>/dev/null; do
      echo "@progress $label $(stat -f %z "$f.part" 2>/dev/null || echo 0) $size"
      sleep 1
    done
    wait "$pid" || CURL_RC=$?
    FETCH_PID=
    GOT=$(stat -f %z "$f.part" 2>/dev/null || echo 0)
    http=$(cat "$info" 2>/dev/null || true)
    log "attempt $try: curl status $CURL_RC, HTTP ${http:-none}, $GOT of $size bytes"
    case "$CURL_RC" in
      23) rm -f "$f.part" "$info"; die "Not enough free disk space for the $label download ($(mb "$size") MB). Free some space and try again." ;;
      33) log "attempt $try: the server can't resume; starting over"; rm -f "$f.part"; GOT=0; continue ;;
    esac
    if [ ! -s "$f.part" ]; then
      [ "$CURL_RC" -ne 0 ] || [ -r "$f.part" ] || download_unavailable
      # nothing arrived (no connection, a timeout, a server error): try again, unless the
      # server said the file isn't there (HTTP 4xx)
      case "$http" in 4??) break ;; esac
    else
      [ "$GOT" -lt "$size" ] && is_archive || break   # complete, or not the file: judged below
    fi
    [ "$try" -eq "$tries" ] || sleep 2
  done
  rm -f "$info"
  if [ ! -s "$f.part" ]; then
    [ "$CURL_RC" -ne 0 ] || [ -r "$f.part" ] || download_unavailable
    rm -f "$f.part"; OUT=empty
  elif ! is_archive; then
    START=$(in_downloads head -c 200 "$part" | LC_ALL=C tr -c '[:print:]' ' ' | tr -s ' ') || download_unavailable
    log "not the file: $GOT bytes starting with: $START"
    rm -f "$f.part"
    case "$START" in *[Hh][Tt][Mm][Ll]*|*'<?xml'*) OUT=page ;; *) OUT=notfile ;; esac
  elif [ "$GOT" -lt "$size" ]; then
    OUT=stopped
  else
    ACTUAL=$(in_downloads sha256 "$part") || download_hash_failed "$part"
    if [ "$GOT" -eq "$size" ] && [ "$ACTUAL" = "$sha" ]; then
      OUT=ok
    else
      log "not the expected file: $GOT bytes (expected $size), sha256 $ACTUAL (expected $sha)"
      rm -f "$f.part"; OUT=wrong
    fi
  fi
}

fetch() {
  local url=$1 sha=$2 size=$3 label=$4 second=${5:-} dir="$CACHE/downloads" f manual have=""
  local name part
  f="$dir/$(basename "$url")"
  name="./${f##*/}"
  part="$name.part"
  FETCHED=$f
  [ ! -f "$f" ] || have=$(in_downloads sha256 "$name") || download_hash_failed "$name"
  if [ "$have" = "$sha" ]; then
    say "$label: using the verified download in the cache"
    return
  fi
  if [ -n "$DRY" ]; then
    echo "[dry-run] download $url ($size bytes, sha256 $sha) to $f"
    return
  fi
  mkdir -p "$dir"
  # A file that isn't the one expected, often one the player put here by hand: named in the
  # window and moved aside as .wrong (replacing an earlier one), not deleted. A finished install
  # still removes the downloads folder with it (cmd_install)
  if [ -n "$have" ]; then
    log "$f in the cache is not the expected file ($(stat -f %z "$f") bytes, sha256 $have); moved to $f.wrong"
    warn "$(basename "$f") in $dir is not the $label. It has $(thousands "$(stat -f %z "$f")") bytes and a sha256 starting ${have:0:12}, the $label has $(thousands "$size") bytes and a sha256 starting ${sha:0:12}. SWTOR on Mac renamed your file to $(basename "$f").wrong and downloads the $label itself. When the install finishes, it removes the downloads folder, your file included."
    mv -f "$f" "$f.wrong"
  fi
  say "Downloading $label from $url"
  fetch_source "$url" "$FETCH_TRIES"
  if [ "$OUT" != ok ] && [ -n "$second" ]; then
    say "The download from $url did not bring the file ($OUT); trying GitHub's other address for it, $second"
    fetch_source "$second" "$FETCH_SECOND_TRIES" "Accept: application/octet-stream"
  fi
  echo "@progress $label $GOT $size"
  manual="Or download $url in your browser, put the file into $dir and try again. It must be that exact file: $(thousands "$size") bytes, with the sha256 $sha."
  case "$OUT" in
    ok)
      [ -r "$f.part" ] || download_unavailable
      if ! in_downloads mv -f "$part" "$name"; then
        [ -r "$f.part" ] || download_unavailable
        die "Could not save the verified $label download. Check permissions in ~/Library/Caches/SWTOR on Mac/downloads and try again."
      fi
      log "verified $f (sha256 $sha)"
      return ;;
    empty)
      die "The download of $label failed (curl status $CURL_RC). Check your internet connection and try again. $manual" ;;
    page)
      die "The download of $label brought a web page instead of the file. A captive portal (hotel or public Wi-Fi), a proxy, a VPN or a content filter is in the way: log in to the network or turn it off, then try again. $manual" ;;
    notfile)
      die "The download of $label brought something else than the file ($(mb "$GOT") MB, not an archive). A proxy, VPN or content filter may be in the way. Try again. $manual" ;;
    stopped)
      die "The download of $label stopped at $(mb "$GOT") of $(mb "$size") MB (curl status $CURL_RC). Check your internet connection and click Update again: it continues where it stopped. $manual" ;;
    wrong)
      die "The download of $label is not the expected file: got $(mb "$GOT") MB of $(mb "$size") MB, sha256 ${ACTUAL:0:12}… (expected ${sha:0:12}…), also through GitHub's second address. Something on the way changes it (a proxy, VPN, antivirus or content filter). $manual" ;;
  esac
}

# winetemp_link <loader> <name>: a link in the winetemp folder CrossOver's ntdll starts Wine
# processes from, for that loader
winetemp_link() {
  local pre=$1 m
  m=$(stat -f '%Fm' "$pre")
  echo "${USER_TMP}winetemp-$(stat -f '%i-%z' "$pre")-${m%.*}-$((10#${m#*.}))/$2"
}
# The Game Mode links of the engine in place (symlinks only: ntdll's own entries are hard
# links): "wine" (the game as the first process of the wrapper's wine command) or "swtor.exe"
# (started through start.exe; CrossOver 24 always; swtor_RC2.exe for DirectX 12), see the wrapper
remove_gamemode_link() {
  local pre n l
  pre=$(engine_loader "$ENG")
  [ -f "$pre" ] || return 0
  for n in swtor.exe swtor_RC2.exe wine; do
    l=$(winetemp_link "$pre" "$n")
    if [ -L "$l" ]; then run rm -f "$l"; say "Removed the Game Mode link $l"; fi
  done
}

# engine_dxgi_ok <engine dir>: the unpacked engine keeps both DXGI trees the DirectX 12 drivers
# use (dxmt with its stock files and winemetal.so link; gptk with its D3D12 shim and link to
# lib/external/libd3dshared.dylib, both links resolving to existing files)
ENGINE_GPTK_LINK=../../../../external/libd3dshared.dylib
engine_dxgi_ok() {
  local t="$1/lib/wine/dxgi" e f sha
  for e in $ENGINE_DXMT_FILES; do
    f=${e%%:*} sha=${e#*:}
    [ -f "$t/dxmt/$f" ] && [ "$(sha256 "$t/dxmt/$f")" = "$sha" ] || return 1
  done
  [ "$(readlink "$t/dxmt/x86_64-unix/winemetal.so" 2>/dev/null)" = "$ENGINE_DXMT_LINK" ] &&
    [ -f "$t/dxmt/x86_64-unix/winemetal.so" ] || return 1
  [ -f "$t/gptk/x86_64-windows/d3d12.dll" ] &&
    [ "$(readlink "$t/gptk/x86_64-unix/d3d12.so" 2>/dev/null)" = "$ENGINE_GPTK_LINK" ] &&
    [ -f "$t/gptk/x86_64-unix/d3d12.so" ]
}

install_engine() {
  local dst="$ENG"
  if engine_current && [ -x "$dst/bin/wine" ]; then
    say "Wine engine $ENGINE_TITLE ($ENGINE_NAME) is already in place"
  else
    fetch "$ENGINE_URL" "$ENGINE_SHA256" "$ENGINE_SIZE" "Wine engine" "$ENGINE_API_URL"
    say "Unpacking the Wine engine ($ENGINE_TITLE)"
    run rm -rf "$dst.new"
    run mkdir -p "$dst.new"
    run tar -xJf "$FETCHED" -C "$dst.new" --strip-components 1 wine
    if [ -z "$DRY" ]; then
      [ "$(sha256 "$dst.new/lib/wine/x86_64-unix/wine")" = "$ENGINE_LOADER_SHA256" ] &&
        [ "$(sha256 "$dst.new/lib/wine/x86_64-unix/ntdll.so")" = "$ENGINE_NTDLL_SHA256" ] &&
        engine_dxgi_ok "$dst.new" ||
        die "The unpacked Wine engine does not match the expected build."
      # its SDK (headers, Wine's conformance tests, man pages) is not needed to run it
      rm -rf "$dst.new/include" "$dst.new/lib/wine/tests" "$dst.new/share/man"
      echo "$ENGINE_SHA256" >"$dst.new/.som-source"
    fi
    remove_gamemode_link   # it names the old engine's loader
    if [ -n "${UPGRADE:-}" ] && [ -d "$dst" ]; then
      # 0.0.x's engine waits in upgrade-backup until the install has gone through
      run mv "$dst" "$SOM/upgrade-backup/engine"
    else
      run rm -rf "$dst"
    fi
    run mv "$dst.new" "$dst"
    CREATED="$CREATED engine"
  fi
  install_engine_parts
  gptk_restore
}

# The app's binaries in the engine (all but DirectX 12's Mullion, install_mullion)
install_engine_parts() {
  local w="$ENG/lib/wine"
  # d9mt's winemetal bridge replaces the engine's builtin winemetal (this copy only). Its
  # x86_64-windows winemetal.dll is only a placeholder (the real DXMT one lives in the
  # dxgi/dxmt tree, which DXGI never gets here: ENGINE_COMPATDB); the dxgi/dxmt tree's
  # winemetal.so is a link to the x86_64-unix one.
  say "Installing the d9mt bridge (winemetal) into the engine"
  copy_atomic "$RES/d9mt/winemetal.so" "$w/x86_64-unix/winemetal.so" 755
  copy_atomic "$RES/d9mt/winemetal.dll" "$w/x86_64-windows/winemetal.dll" 644
  install_ntdll
  install_d3dx9
  install_winemac "$(winemac_wanted)" install
}

# The engine's ntdll.so (the unix side of ntdll, which every Wine process of the engine loads):
# the app's build of it (Resources/wine/ntdll.so; scripts/build-ntdll.sh with
# patches/ntdll-msync-alert-fd.patch: an exiting thread no longer closes an unrelated file
# descriptor), the engine's own kept next to it as ntdll.so.stock. Only over the engine build
# the patched one was made from (ENGINE_NTDLL_SHA256). The Game Mode bundle links to this file,
# so it gets the same. (A Reinstall with SWTOR on Mac 0.1.0 or 0.1.1, the same engine, leaves
# this one in place: they only check the file when they unpack the engine.)
install_ntdll() {
  local f="$ENG/lib/wine/x86_64-unix/ntdll.so"
  if [ -n "$DRY" ]; then echo "[dry-run] engine's ntdll.so: the app's build"; return; fi
  if [ ! -f "$f.stock" ]; then
    [ "$(sha256 "$f")" = "$ENGINE_NTDLL_SHA256" ] ||
      die "The Wine engine's ntdll.so is not the expected build. Uninstall SWTOR on Mac and install it again."
    run cp -p "$f" "$f.stock"
  fi
  [ "$(sha256 "$f.stock")" = "$ENGINE_NTDLL_SHA256" ] ||
    die "The Wine engine's copy of its ntdll.so (ntdll.so.stock) is damaged. Uninstall SWTOR on Mac and install it again."
  [ -f "$RES/wine/ntdll.so" ] || die "This app has no ntdll.so build ($RES/wine/ntdll.so)."
  if cmp -s "$RES/wine/ntdll.so" "$f"; then
    say "The engine has the app's ntdll.so (msync fix)"
  else
    say "Installing the app's ntdll.so (msync fix) into the engine"
    copy_atomic "$RES/wine/ntdll.so" "$f" 755
  fi
}

# The engine's d3dx9_43.dll (the PE side of Wine's D3DX9, lib/wine/x86_64-windows; the prefix's
# system32 copy is a builtin, so Wine loads this one): the app's build of it
# (Resources/wine/x86_64-windows/d3dx9_43.dll; scripts/build-d3dx9.sh with patches/d3dx9-*.patch:
# fixed-size copies, no walk over a constant table nothing changed in, and the
# WINE_D3DX9_COUNTERS line), the engine's own kept next to it as d3dx9_43.dll.stock. Only over
# the engine build the patched one was made from (ENGINE_D3DX9_SHA256). The one an install
# found goes back if the install fails or is cancelled (backup_d9mt).
install_d3dx9() {
  local f="$ENG/lib/wine/x86_64-windows/d3dx9_43.dll"
  if [ -n "$DRY" ]; then echo "[dry-run] engine's d3dx9_43.dll: the app's build"; return; fi
  if [ ! -f "$f.stock" ]; then
    [ "$(sha256 "$f")" = "$ENGINE_D3DX9_SHA256" ] ||
      die "The Wine engine's d3dx9_43.dll is not the expected build. Uninstall SWTOR on Mac and install it again."
    copy_atomic "$f" "$f.stock" 644
  fi
  [ "$(sha256 "$f.stock")" = "$ENGINE_D3DX9_SHA256" ] ||
    die "The Wine engine's copy of its d3dx9_43.dll (d3dx9_43.dll.stock) is damaged. Uninstall SWTOR on Mac and install it again."
  [ -f "$RES/wine/x86_64-windows/d3dx9_43.dll" ] || die "This app has no d3dx9_43.dll build ($RES/wine/x86_64-windows/d3dx9_43.dll)."
  if cmp -s "$RES/wine/x86_64-windows/d3dx9_43.dll" "$f"; then
    say "The engine has the app's d3dx9_43.dll"
  else
    say "Installing the app's d3dx9_43.dll into the engine"
    copy_atomic "$RES/wine/x86_64-windows/d3dx9_43.dll" "$f" 644
  fi
}

# winemac_wanted [<key> <value>]: on if the engine needs the app's Mac driver (game keys by
# keyboard position, raw mouse-look or native fullscreen on: the engine's own driver knows none
# of their options; <key> about to be set to <value>), else off
winemac_wanted() {
  local pk rm nf
  # (the DirectX 9 set's: these are DX9-only settings, off in the DirectX 12 set, and the app's
  # driver with its options off in the prefix does what the engine's own does, so switching
  # renderers leaves the driver as it is)
  pk=$(set_value dx9 physkeys) rm=$(set_value dx9 rawmouse) nf=$(set_value dx9 nativefs)
  case "${1:-}" in physkeys) pk=$2 ;; rawmouse) rm=$2 ;; nativefs) nf=$2 ;; esac
  if [ "$pk" = on ] || [ "$rm" = on ] || [ "$nf" = on ]; then echo on; else echo off; fi
}

# The engine's Mac driver, three files that go together (the PE sides start the raw mouse
# input thread of the unix side): <path in lib/wine> <the engine's sha256> <mode>
WINEMAC_FILES="x86_64-unix/winemac.so:$ENGINE_WINEMAC_SHA256:755
x86_64-windows/winemac.drv:$ENGINE_WINEMAC_PE64_SHA256:644
i386-windows/winemac.drv:$ENGINE_WINEMAC_PE32_SHA256:644"

winemac_order() {
  if [ "$1" = on ]; then
    echo "x86_64-windows/winemac.drv i386-windows/winemac.drv x86_64-unix/winemac.so"
  else
    echo "x86_64-unix/winemac.so x86_64-windows/winemac.drv i386-windows/winemac.drv"
  fi
}

# install_winemac <on|off>: the engine's Mac driver. On: the app's build of it
# (Resources/wine/: winemac.so, x86_64-windows/ and i386-windows/winemac.drv; scripts/
# build-winemac.sh with patches/ in the repository: the PhysicalKeyboard, raw mouse-look and
# NativeFullscreen options, all off unless the prefix turns them on); off: the engine's own files, kept next
# to them as <name>.stock. Only over the engine build the patched one was made from
# (ENGINE_WINEMAC_*SHA256), so another engine never gets a mismatched driver. The PE sides go
# first when switching to the app's build and last when switching back (a PE side of the
# app's build only uses what the unix side says it has, see patches/winemac-swtor-mouse.patch).
install_winemac() {
  local w="$ENG/lib/wine" e f sha mode src manifest driver
  if [ -n "$DRY" ]; then echo "[dry-run] engine's Mac driver: $([ "$1" = on ] && echo "the app's" || echo "the engine's own")"; return; fi
  for e in $WINEMAC_FILES; do
    f=${e%%:*} sha=${e#*:} sha=${sha%%:*}
    if [ ! -f "$w/$f.stock" ]; then
      [ "$(sha256 "$w/$f")" = "$sha" ] ||
        die "The Wine engine's Mac driver ($f) is not the expected build. Uninstall SWTOR on Mac and install it again."
      run cp -p "$w/$f" "$w/$f.stock"
    fi
    [ "$(sha256 "$w/$f.stock")" = "$sha" ] ||
      die "The Wine engine's copy of its Mac driver ($f.stock) is damaged. Uninstall SWTOR on Mac and install it again."
  done
  if [ "$1" = on ]; then
    for e in $WINEMAC_FILES; do
      f=${e%%:*}
      [ -f "$RES/wine/${f#x86_64-unix/}" ] || die "This app has no Mac driver build ($RES/wine/${f#x86_64-unix/})."
    done
    say "Installing the app's Mac driver (game keys by keyboard position, raw mouse-look, native fullscreen) into the engine"
  else
    say "Using the engine's own Mac driver"
  fi
  for f in $(winemac_order "$1"); do
    mode=$(printf '%s\n' "$WINEMAC_FILES" | awk -F: -v f="$f" '$1 == f { print $3 }')
    if [ "$1" = on ]; then src="$RES/wine/${f#x86_64-unix/}"; else src="$w/$f.stock"; fi
    cmp -s "$src" "$w/$f" || copy_atomic "$src" "$w/$f" "$mode" || die "Could not install $f into $w."
  done
  # the manifest says which (written by install; a settings change updates it)
  if [ "${2:-}" != install ] && [ -f "$MANIFEST" ]; then
    manifest="$SET_KEPT/manifest.new"
    cp -p "$MANIFEST" "$manifest"
    driver=$(sha256 "$w/x86_64-unix/winemac.so")
    plutil -replace winemac -string "$([ "$1" = on ] && echo app || echo stock)" "$manifest"
    plutil -replace winemac_sha256 -string "$driver" "$manifest"
    mv -f "$manifest" "$MANIFEST"
  fi
}

# mullion_wanted [<key> <value>]: on if the engine's dxmt tree should be Mullion's (macOS 26.4+,
# DirectX 12 on, a Mullion driver; <key> about to be set to <value>), else off
mullion_wanted() {
  local x d
  dx12_supported || { echo off; return; }
  x=$(setting dx12) d=$(dx12_driver)
  case "${1:-}" in
    dx12) x=$2 ;;
    dx12driver) [ "$CHANNEL" != dev ] || d=$2 ;;
  esac
  case "$x:$d" in on:mullion*) echo on ;; *) echo off ;; esac
}
# mullion_id: the mark recorded in $ENG/lib/wine/dxgi/dxmt/.mullion (line 1) for this app's
# bundled Mullion: "bundle-<sha256>" over VERSION and every file in MULLION_FILES (covering the
# signed winemetal.so bytes too, so legacy pre-bundle marks, re-signed bundles and local dev
# overrides all get installed cleanly).
mullion_id() {
  local src="$RES/mullion" f h
  for f in VERSION $MULLION_FILES; do
    [ -f "$src/$f" ] || return 1
  done
  h=$(for f in VERSION $MULLION_FILES; do printf '%s  %s\n' "$(sha256 "$src/$f")" "$f"; done | shasum -a 256 | cut -d' ' -f1)
  [ -n "$h" ] || return 1
  echo "bundle-$h"
}
# mullion_ready: the dxmt tree has this app's bundled Mullion, every file of it in place (its
# mark, written last: mullion_id, then the build as its VERSION names it) and still the bundle's
# byte for byte, and Mullion's d3d12core.dll is in the prefix's system32 where Wine's loader
# resolves it for d3d12.dll
mullion_ready() {
  local want got f
  for f in $MULLION_FILES; do
    cmp -s "$RES/mullion/$f" "$ENG/lib/wine/dxgi/dxmt/$f" || return 1
  done
  want=$(mullion_id) || return 1
  got=$(sed -n 1p "$ENG/lib/wine/dxgi/dxmt/.mullion" 2>/dev/null)
  [ -n "$want" ] && [ "$got" = "$want" ] &&
    cmp -s "$RES/mullion/x86_64-windows/d3d12core.dll" "$SOM/$MULLION_CORE_REL"
}
# mullion_version: the installed build, for wine.log (SWTOR_DX12_DRIVER_VERSION)
mullion_version() {
  local v title="$MULLION_TITLE"
  [ ! -f "$RES/mullion/LOCAL" ] || title="Mullion (local build)"
  v=$(sed -n 2p "$ENG/lib/wine/dxgi/dxmt/.mullion" 2>/dev/null)
  echo "$title${v:+, $v}"
}

mullion_only_files() {
  local f
  for f in $MULLION_FILES $MULLION_OLD_FILES; do
    case " $(printf '%s ' $ENGINE_DXMT_FILES)x86_64-unix/winemetal.so: " in *" $f:"*) continue ;; esac
    echo "$f"
  done
}

# install_mullion <on|off>: the engine's dxmt tree, which only the DirectX 12 rule for
# swtor_RC2.exe gives a process (write_env; the rule for every other process says wined3d), plus
# Mullion's d3d12core.dll in prefix/drive_c/windows/system32 (compatdb's dxgi=dxmt tree does not
# route d3d12core.dll, and the stock engine has no placeholder for it). On: Mullion's files
# bundled in Resources/mullion/ (build.sh verified and signed them; VERSION must name
# MULLION_COMMIT unless it is a local dev build with LOCAL), the files of an earlier pin it
# doesn't have gone (MULLION_OLD_FILES), the engine's own kept next to them as <name>.stock,
# checked by sha256, and the tree's winemetal.so link replaced by Mullion's file, so d9mt's
# bridge in the main tree stays as it is.
# Off: the engine's own files back, Mullion's extra ones (including system32/d3d12core.dll) gone
# and the link back; nothing to do when Mullion was never installed. The mark (.mullion) goes
# first and comes last, so a tree that is half done is never taken for Mullion's (mullion_ready).
# Fails with die, also where set -e doesn't hold: Install runs it in a subshell and goes on
# without Mullion (cmd_install).
install_mullion() {
  local t="$ENG/lib/wine/dxgi/dxmt" src="$RES/mullion" core="$SOM/$MULLION_CORE_REL" e f sha mode v id changed=""
  if [ -n "$DRY" ]; then echo "[dry-run] engine's dxmt tree: $([ "$1" = on ] && echo "$MULLION_TITLE" || echo "the engine's own")"; return 0; fi
  if [ "$1" != on ]; then
    # the mark first, and an env that no longer starts the game on Mullion (also when a try
    # before stopped after the mark), so a restore that stops halfway never leaves the game on a
    # mixed tree
    if [ -e "$t/.mullion" ] || grep -q '^SWTOR_DX12_DRIVER=mullion' "$SOM/env" 2>/dev/null; then
      run rm -f "$t/.mullion" || die "Could not change $t."
      write_env >/dev/null || die "Could not write $SOM/env."
      changed=1
    fi
    if [ -e "$core" ]; then
      run rm -f "$core" || die "Could not remove $core."
      changed=1
    fi
    for e in $ENGINE_DXMT_FILES; do
      f=${e%%:*}
      [ -f "$t/$f.stock" ] && ! cmp -s "$t/$f.stock" "$t/$f" || continue
      copy_atomic "$t/$f.stock" "$t/$f" 644 || die "Could not put the engine's $f back in $t."
      changed=1
    done
    # (Mullion's own files, this pin's and an earlier one's: not the engine's, and not the
    # link, put back below)
    for f in $(mullion_only_files); do
      if [ -e "$t/$f" ]; then run rm -f "$t/$f" || die "Could not remove $t/$f."; changed=1; fi
    done
    f="$t/x86_64-unix/winemetal.so"
    if [ -d "${f%/*}" ] && [ "$(readlink "$f" 2>/dev/null)" != "$ENGINE_DXMT_LINK" ]; then
      { run ln -s "$ENGINE_DXMT_LINK" "$f.new.$$" && run mv -f "$f.new.$$" "$f"; } || die "Could not put the link $f back."
      changed=1
    fi
    [ -z "$changed" ] || say "The engine's DXMT tree is the engine's own again (no Mullion)"
    return 0
  fi
  if mullion_ready; then say "The engine has $MULLION_TITLE (DirectX 12)"; return 0; fi
  [ -d "$t/x86_64-windows" ] || die "The Wine engine has no DXMT tree ($t). Reinstall SWTOR on Mac."
  [ -d "${core%/*}" ] || die "The Wine prefix is missing (${core%/*}). Reinstall SWTOR on Mac."
  for f in $MULLION_FILES VERSION; do
    [ -f "$src/$f" ] || die "This app has no $MULLION_TITLE file ($src/$f); nothing was changed in the engine."
  done
  if [ ! -f "$src/LOCAL" ]; then
    # the fork's build of the pinned commit, as its VERSION says (commit: <40 hex>)
    v=$(sed -n 's/^commit: //p' "$src/VERSION" 2>/dev/null)
    [ "$v" = "$MULLION_COMMIT" ] ||
      die "$MULLION_TITLE's bundle is a build of another commit (${v:-its VERSION names none}); nothing was changed in the engine."
  fi
  # the engine's own files, kept once (a .stock is never made from another file than the engine's)
  for e in $ENGINE_DXMT_FILES; do
    f=${e%%:*} sha=${e#*:}
    if [ ! -f "$t/$f.stock" ]; then
      [ "$(sha256 "$t/$f")" = "$sha" ] ||
        die "The Wine engine's DXMT tree ($f) is not the expected build, so $MULLION_TITLE is not installed. Reinstall SWTOR on Mac."
      run cp -p "$t/$f" "$t/$f.stock" || die "Could not keep a copy of $t/$f."
    fi
    [ "$(sha256 "$t/$f.stock")" = "$sha" ] ||
      die "The Wine engine's copy of its $f ($f.stock) is damaged, so $MULLION_TITLE is not installed. Uninstall SWTOR on Mac and install it again."
  done
  say "Installing $MULLION_TITLE (DirectX 12) into the engine's DXMT tree"
  # (and the build wine.log names: VERSION's git describe line and AIR codegen, in characters
  # env can hold between quotes)
  v="$(sed -n 1p "$src/VERSION"), codegen $(sed -n 's/^codegen: //p' "$src/VERSION")"
  v=$(printf '%s' "$v" | LC_ALL=C tr -cd 'A-Za-z0-9 ,._+-')
  id=$(mullion_id) || die "Could not fingerprint $MULLION_TITLE's bundle ($src)."
  run rm -f "$t/.mullion" || die "Could not change $t."
  for f in $MULLION_FILES; do
    case "$f" in *.so) mode=755 ;; *) mode=644 ;; esac
    # (a new name, then a rename: the link is replaced, d9mt's bridge behind it is not touched)
    copy_atomic "$src/$f" "$t/$f" "$mode" || die "Could not install $f into $t."
  done
  copy_atomic "$src/x86_64-windows/d3d12core.dll" "$core" 644 || {
    rm -f "$core.new.$$"
    die "Could not install d3d12core.dll into ${core%/*}."
  }
  for f in $MULLION_OLD_FILES; do
    [ ! -e "$t/$f" ] || run rm -f "$t/$f" || die "Could not remove $t/$f."
  done
  printf '%s\n%s\n' "$id" "$v" | put "$t/.mullion" 644 || die "Could not write $t/.mullion."
}

# --- D3DMetal from a Game Porting Toolkit (development builds, the DirectX 12 client)
# The engine's D3DMetal is its gptk DXGI tree (lib/wine/dxgi/gptk: Apple's PE shims in
# x86_64-windows, links to lib/external/libd3dshared.dylib in x86_64-unix) with lib/external's
# libd3dshared.dylib and D3DMetal.framework; only swtor_RC2.exe gets that tree (write_env's
# compatdb rule). som.sh dx12-gptk <dmg> puts a D3DMetal from Apple's Game Porting Toolkit there,
# from the disk image the user downloaded from Apple: the app never downloads, bundles or uploads
# Apple's files. lib/external's pair stays the engine's, because CrossOver's ntdll loads that
# libd3dshared.dylib into every Wine process, the launcher and the DirectX 9 game too (its
# init_non_native_support, CW HACK 22434). The imported pair goes to a folder of its own
# (GPTK_IMPORT), the tree's links point there, and the wrapper gives the swtor_RC2.exe start
# CX_APPLEGPTK_LIBD3DSHARED_PATH to it (SWTOR_DX12_LIBD3DSHARED in env), so that process loads one
# libd3dshared. The tree's own shims stay as <name>.stock. Install (also Reinstall, and a release
# build over a development build) puts the engine's own back; Uninstall removes the engine.
GPTK_TREE="$ENG/lib/wine/dxgi/gptk"
GPTK_IMPORT="$ENG/lib/external/gptk-import"
# The layout cmd_dx12_gptk knows, Game Porting Toolkit 4.0 beta 3's: the downloaded image holds
# "Evaluation environment for Windows games <version>.dmg", whose redist/lib has
# external/libd3dshared.dylib, external/D3DMetal.framework (both signed by Apple) and one shim
# per line below, wine/x86_64-windows/<name>.dll and wine/x86_64-unix/<name>.so. Beta 3 added
# d3d12core; nvngx-on-metalfx is the shim this engine (like CrossOver) has as nvngx, the rename
# Apple's Read Me gives to turn MetalFX on. The shims are Windows DLLs, which no Apple signature
# covers, so each must be beta 3's by its sha256 (BCD1210/soju's scripts/get-gptk.sh at bd0d1e3,
# taken from Apple's image). Any other set of shims, or another build of one, is refused. A test
# sandbox (SWTOR_ON_MAC_ROOT) may name its own list in SWTOR_ON_MAC_GPTK_SHIMS.
GPTK_SHIMS_SHA256="d3d10:78c2cd82697dde7081bae72c0ebd82eb41131e7c80b1f99d16ca5f54e5e962e1
d3d11:39b05a887598697d46225f998354c41582d12b3d35fceb4509df9b2386a10b2e
d3d12:3174fac027d3ff10971645ac41b665cd53949c87d6d2d7d53b0073bf4bb36981
d3d12core:8fee579ce538f5a56de72d8ff64dec9d2f018496358069a0216f29a9330ff7fd
dxgi:d53d9ea91935f0de126ba528264fc4c9b4dfea8bfe43f3f1256bd3e8963d67ee
nvapi64:de4872e71e6b3f54775b3e564cc487d984c52fec6711bfee250228843ba762d0
nvngx-on-metalfx:2e522873d2dec412c29f73096f1c1dc6bd8016dc40fd76fbeddd2eb7e226d3cb"
[ -z "$ROOT" ] || GPTK_SHIMS_SHA256="${SWTOR_ON_MAC_GPTK_SHIMS:-$GPTK_SHIMS_SHA256}"
GPTK_SHIMS=$(printf '%s\n' "$GPTK_SHIMS_SHA256" | sed 's/:.*//' | tr '\n' ' ')
gptk_target() { if [ "$1" = nvngx-on-metalfx ]; then echo nvngx; else echo "$1"; fi; }
# gptk_link <target> <link>: the link replaced in one step (never missing in between)
gptk_link() { run ln -s "$1" "$2.new.$$" && run mv -f "$2.new.$$" "$2"; }
# gptk_names <dir> <extension>: what the folder holds, one name a line, sorted, the extension
# left out (anything else stays as it is, and so doesn't match)
gptk_names() { ls -A "$1" 2>/dev/null | sed "s/\\.$2\$//" | LC_ALL=C sort; }
gptk_signed() { codesign --verify --strict ${2:+--deep} -R '=anchor apple' "$1" >/dev/null 2>&1; }

# gptk_restore: the engine's own D3DMetal again (nothing to do without an import). The import's
# record goes in before the tree changes, so this also undoes an import that stopped halfway.
# Every step returns on failure by itself (an import's EXIT trap calls this where set -e doesn't
# act), and the import and its record go last, so a failed restore can be run again (Reinstall).
gptk_restore() {
  local f n
  [ -d "$GPTK_IMPORT" ] || [ -d "$GPTK_IMPORT.new" ] || return 0
  if [ -n "$DRY" ]; then echo "[dry-run] the engine's own D3DMetal again"; return 0; fi
  # an interrupted copy, backup or link (<name>.new.<pid>)
  for f in "$GPTK_TREE"/x86_64-windows/*.new.* "$GPTK_TREE"/x86_64-unix/*.new.*; do
    if [ -e "$f" ] || [ -L "$f" ]; then run rm -f "$f" || return 1; fi
  done
  for n in $(sed -n 's/^added=//p' "$GPTK_IMPORT/IMPORTED" 2>/dev/null); do
    run rm -f "$GPTK_TREE/x86_64-windows/$n.dll" "$GPTK_TREE/x86_64-unix/$n.so" || return 1
  done
  for f in "$GPTK_TREE"/x86_64-windows/*.dll.stock; do
    if [ -f "$f" ]; then run mv -f "$f" "${f%.stock}" || return 1; fi
  done
  for f in "$GPTK_TREE"/x86_64-unix/*.so; do
    case "$(readlink "$f" 2>/dev/null || true)" in
      */gptk-import/*) gptk_link ../../../../external/libd3dshared.dylib "$f" || return 1 ;;
    esac
  done
  run rm -rf "$GPTK_IMPORT" "$GPTK_IMPORT.new" || return 1
  say "D3DMetal: the engine's own again"
}

# gptk_version: the D3DMetal the gptk tree has, for wine.log (SWTOR_DX12_DRIVER_VERSION)
gptk_version() {
  local v
  if [ -f "$GPTK_IMPORT/IMPORTED" ]; then
    echo "D3DMetal $(sed -n 's/^version=//p' "$GPTK_IMPORT/IMPORTED") (imported: $(sed -n 's/^image=//p' "$GPTK_IMPORT/IMPORTED"))"
  else
    v=$(json_get "$ENG/lib/external/D3DMetal.framework/Versions/A/Resources/Info.plist" CFBundleShortVersionString | tr -cd 'A-Za-z0-9._-')
    echo "D3DMetal ${v:-unknown} (the engine's)"
  fi
}

# Disk images attached by gptk_import, the last one first, detached when it ends
GPTK_MOUNTS=""
gptk_attach() { # <image> <mount point>
  # (noted first: a failed attach leaves the folder to remove)
  GPTK_MOUNTS="$2
$GPTK_MOUNTS"
  mkdir -p "$2"
  # (no -quiet, and the terminal stays its input: an image with Apple's licence agreement shows it
  # and asks there)
  hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$2" "$1" ||
    die "Could not open $(basename "$1") (if it showed Apple's licence agreement, run this again in Terminal and agree). Nothing was changed."
}
gptk_detach() {
  local m
  printf '%s' "$GPTK_MOUNTS" | while IFS= read -r m; do
    [ -n "$m" ] || continue
    hdiutil detach -quiet "$m" 2>/dev/null || hdiutil detach -quiet -force "$m" 2>/dev/null || true
    rmdir "$m" 2>/dev/null || true
  done
  GPTK_MOUNTS=""
}

# som.sh dx12-gptk <dmg>: D3DMetal from that Game Porting Toolkit image into the engine's gptk
# tree; an image of another layout is refused before anything changes
cmd_dx12_gptk() {
  local dmg="${1:-}" v img lib fw ver id n t f e added="" want
  [ "$CHANNEL" = dev ] || die "Importing D3DMetal is for development builds of SWTOR on Mac only."
  [ -n "$dmg" ] && [ -f "$dmg" ] || die "Usage: som.sh dx12-gptk <the Game Porting Toolkit .dmg from Apple>"
  [ -f "$MANIFEST" ] || die "SWTOR on Mac is not installed."
  engine_current || die "Click Reinstall to update SWTOR on Mac to $VERSION (with its new Wine engine) first."
  [ -f "$GPTK_TREE/x86_64-windows/d3d12.dll" ] && [ -d "$GPTK_TREE/x86_64-unix" ] ||
    die "The Wine engine has no D3DMetal tree ($GPTK_TREE). Uninstall SWTOR on Mac and install it again."
  if [ -z "$DRY" ]; then mkdir -p "$LOGS"; LOGFILE="$LOGS/install.log"; fi
  # (the image's name only: its path names the user's folders)
  log "---- dx12-gptk ${dmg##*/}"
  # the game's files are about to change
  check_not_running
  lock
  GPTK_TMP="" GPTK_CHANGING=""
  # (an import that stops once it has begun to change the engine puts the engine's own D3DMetal
  # back, and env with it: never half an import, nor env naming files that are gone)
  trap 'gptk_detach; [ -z "$GPTK_TMP" ] || rmdir "$GPTK_TMP" 2>/dev/null || true
    [ -z "$GPTK_CHANGING" ] || ( gptk_restore && write_env >/dev/null ) || true
    rmdir "$SOM/.lock" 2>/dev/null || true' EXIT
  GPTK_TMP=$(mktemp -d "${TMPDIR:-/tmp}/som-gptk.XXXXXX")

  gptk_attach "$dmg" "$GPTK_TMP/outer"
  v="$GPTK_TMP/outer"
  img=${dmg##*/}
  # the download holds the evaluation environment's image; that image itself is taken too
  if [ ! -d "$v/redist/lib" ]; then
    set -- "$v"/Evaluation\ environment\ for\ Windows\ games\ *.dmg
    [ $# = 1 ] && [ -f "$1" ] ||
      die "${dmg##*/} is not a Game Porting Toolkit image this version knows: no single \"Evaluation environment for Windows games\" image at its top. Nothing was changed."
    img=${1##*/}
    gptk_attach "$1" "$GPTK_TMP/inner"
    v="$GPTK_TMP/inner"
  fi
  img=$(printf '%s' "${img%.dmg}" | tr -cd 'A-Za-z0-9 ._()-')
  lib="$v/redist/lib"
  fw="$lib/external/D3DMetal.framework"
  unknown() { die "$img is not a Game Porting Toolkit layout this version knows ($1). Nothing was changed."; }
  [ -f "$lib/external/libd3dshared.dylib" ] && [ -f "$fw/Versions/A/D3DMetal" ] && [ -f "$fw/Versions/A/Resources/Info.plist" ] ||
    unknown "no redist/lib/external with libd3dshared.dylib and D3DMetal.framework"
  want=$(printf '%s\n' $GPTK_SHIMS | LC_ALL=C sort)
  [ "$(gptk_names "$lib/wine/x86_64-windows" dll)" = "$want" ] ||
    unknown "redist/lib/wine/x86_64-windows has $(gptk_names "$lib/wine/x86_64-windows" dll | tr '\n' ' ')where it should have $(echo $want)"
  [ "$(gptk_names "$lib/wine/x86_64-unix" so)" = "$want" ] ||
    unknown "redist/lib/wine/x86_64-unix has $(gptk_names "$lib/wine/x86_64-unix" so | tr '\n' ' ')where it should have $(echo $want)"
  for e in $GPTK_SHIMS_SHA256; do
    n=${e%%:*}
    [ "$(sha256 "$lib/wine/x86_64-windows/$n.dll")" = "${e#*:}" ] || unknown "$n.dll is not beta 3's build"
  done
  id=$(json_get "$fw/Versions/A/Resources/Info.plist" CFBundleIdentifier)
  ver=$(json_get "$fw/Versions/A/Resources/Info.plist" CFBundleShortVersionString)
  [ "$id" = com.apple.D3DMetal ] || unknown "D3DMetal.framework's identifier is \"$id\""
  case "$ver" in ''|*[!A-Za-z0-9._-]*) unknown "D3DMetal.framework's version is \"$ver\"" ;; esac
  gptk_signed "$lib/external/libd3dshared.dylib" && gptk_signed "$fw" deep ||
    die "$img: libd3dshared.dylib or D3DMetal.framework is not signed by Apple. Nothing was changed."
  if [ -n "$DRY" ]; then echo "[dry-run] D3DMetal $ver from $img into $GPTK_TREE and $GPTK_IMPORT"; return 0; fi

  say "Importing D3DMetal $ver from $img"
  GPTK_CHANGING=1
  gptk_restore
  for n in $GPTK_SHIMS; do
    t=$(gptk_target "$n")
    [ -e "$GPTK_TREE/x86_64-windows/$t.dll" ] || added="$added${added:+ }$t"
  done
  run mkdir -p "$GPTK_IMPORT.new"
  run ditto "$lib/external/libd3dshared.dylib" "$GPTK_IMPORT.new/libd3dshared.dylib"
  run ditto "$fw" "$GPTK_IMPORT.new/D3DMetal.framework"
  gptk_signed "$GPTK_IMPORT.new/libd3dshared.dylib" && gptk_signed "$GPTK_IMPORT.new/D3DMetal.framework" deep ||
    die "The copy of D3DMetal in the engine does not verify. Nothing in the engine's D3DMetal tree was changed."
  printf 'version=%s\nimage=%s\nadded=%s\n' "$ver" "$img" "$added" | put "$GPTK_IMPORT.new/IMPORTED" 644
  run mv "$GPTK_IMPORT.new" "$GPTK_IMPORT"
  for n in $GPTK_SHIMS; do
    t=$(gptk_target "$n")
    f="$GPTK_TREE/x86_64-windows/$t.dll"
    # (the backup complete before it counts: gptk_restore puts every .stock back)
    if [ -f "$f" ] && [ ! -f "$f.stock" ]; then run cp -p "$f" "$f.stock.new.$$"; run mv -f "$f.stock.new.$$" "$f.stock"; fi
    copy_atomic "$lib/wine/x86_64-windows/$n.dll" "$f" 644
    gptk_link ../../../../external/gptk-import/libd3dshared.dylib "$GPTK_TREE/x86_64-unix/$t.so"
  done
  # (with DirectX 12 on: the version for wine.log, the import's libd3dshared for the game)
  write_env >/dev/null
  GPTK_CHANGING=""
  echo "@done D3DMetal $ver ($img) is in the engine for the DirectX 12 client. Reinstall puts the engine's own back."
}

# wine <args...> with SWTOR on Mac's engine and prefix (output goes to the log). The engine is
# self-contained (no library path); its compatdb rule as in the env file.
wine_do() {
  if [ -n "$DRY" ]; then echo "[dry-run] wine $*"; return; fi
  log "+ wine $*"
  env -u WINELOADER -u WINESERVER -u WINEDLLOVERRIDES -u WINEDLLPATH -u SWTOR_WRAPPED -u DYLD_FALLBACK_LIBRARY_PATH \
    WINEPREFIX="$SOM/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml=" WINE_COMPATDB="$ENGINE_COMPATDB" \
    "$ENG/bin/wine" "$@" </dev/null >>"$LOGFILE" 2>&1
}

# End this prefix's Wine session and make sure nothing of it stays running: a leftover
# wineserver started from here would break the next game start from the launcher.
stop_wine() {
  [ -n "$DRY" ] && { echo "[dry-run] wineserver -k"; return; }
  [ -x "$ENG/bin/wineserver" ] || return 0
  # (0.0.x's engine, until upgraded, needs its libraries for wineserver: libinotify)
  local fb=/usr/lib
  [ ! -d "$SOM/frameworks" ] || fb="$SOM/frameworks:/usr/lib"
  WINEPREFIX="$SOM/prefix" DYLD_FALLBACK_LIBRARY_PATH="$fb" "$ENG/bin/wineserver" -k >>"$LOGFILE" 2>&1 || true
  WINEPREFIX="$SOM/prefix" DYLD_FALLBACK_LIBRARY_PATH="$fb" "$ENG/bin/wineserver" -w >>"$LOGFILE" 2>&1 || true
  local left
  for _ in 1 2 3 4 5; do
    # (by real executable: Wine 11's processes show C:\... names in ps)
    left=$(proc_list | awk '$1 == "engine" || $1 == "session" { print $2 }')
    [ -z "$left" ] && return 0
    sleep 1
  done
  warn "Ending leftover Wine processes: $(echo "$left" | tr '\n' ' ')"
  echo "$left" | xargs kill -9 2>/dev/null || true
}

install_prefix() {
  local p="$SOM/prefix" sys u item
  if [ ! -d "$p" ]; then
    say "Creating SWTOR on Mac's Wine prefix (an APFS clone of Broadsword's, nothing is copied)"
    run rm -rf "$p.new"
    run mkdir -p "$p.new"
    for item in drive_c dosdevices system.reg user.reg userdef.reg .update-timestamp; do
      [ -e "$BS_WINE/$item" ] || [ -L "$BS_WINE/$item" ] || continue
      run cp -c -R -P -p "$BS_WINE/$item" "$p.new/"
    done
    run mv "$p.new" "$p"
    CREATED="$CREATED prefix"
    NEW_PREFIX=1
  else
    say "Updating the existing Wine prefix (your game settings in it are kept)"
  fi
  say "Updating the prefix for the new engine (wineboot, about a minute)"
  wine_do wineboot -u || { stop_wine; die "Wine could not set up the prefix (details in $LOGS/install.log)."; }
  say "Setting Wine options: Retina mode, emulated display modes, mouse-look fix, game keys by position, raw mouse-look and its speed, native fullscreen, d9mt for swtor.exe"
  # EmulateModeset: Wine scales a resolution change instead of switching the Mac's display mode.
  # The game in fullscreen asks for one whenever its resolution differs from the desktop's (a lower
  # one in the game, or 4K with Retina mode off); a real switch left its window at the old size, a
  # quarter of the screen, with the mouse off by the same factor. For the whole prefix: Wine
  # builds the display mode list in whichever process looks first.
  wine_do reg add 'HKCU\Software\Wine\Mac Driver' /v RetinaMode /t REG_SZ /d "$([ "$(setting retina)" = on ] && echo y || echo n)" /f &&
    wine_do reg add 'HKCU\Software\Wine\X11 Driver' /v EmulateModeset /t REG_SZ /d y /f &&
    wine_do reg add 'HKCU\Software\Wine\AppDefaults\swtor.exe\X11 Driver' /v GrabPointer /t REG_SZ /d n /f &&
    wine_do reg add 'HKCU\Software\Wine\AppDefaults\swtor.exe\Mac Driver' /v PhysicalKeyboard /t REG_SZ /d "$([ "$(setting physkeys)" = on ] && echo y || echo n)" /f &&
    wine_do reg add 'HKCU\Software\Wine\AppDefaults\swtor.exe\Mac Driver' /v RawMouseWhenCursorHidden /t REG_SZ /d "$([ "$(setting rawmouse)" = on ] && echo y || echo n)" /f &&
    wine_do reg add 'HKCU\Software\Wine\AppDefaults\swtor.exe\Mac Driver' /v RawMouseGameControllerScale /t REG_SZ /d "$(setting mousespeed)" /f &&
    wine_do reg add 'HKCU\Software\Wine\AppDefaults\swtor.exe\Mac Driver' /v NativeFullscreen /t REG_SZ /d "$([ "$(setting nativefs)" = on ] && echo y || echo n)" /f &&
    wine_do reg add 'HKCU\Software\Wine\AppDefaults\swtor.exe\Mac Driver' /v ThreadCpuStats /t REG_SZ /d y /f &&
    wine_do reg add 'HKCU\Software\Wine\AppDefaults\swtor.exe\DllOverrides' /v d3d9 /t REG_SZ /d native,builtin /f ||
    { stop_wine; die "Wine could not write the settings (details in $LOGS/install.log)."; }
  stop_wine
  dx12_reg

  # Game settings (graphics, UI layouts, key bindings) the official setup already has:
  # this engine runs as Wine user "crossover", so a new prefix starts with a clone of them.
  if [ -n "${NEW_PREFIX:-}" ] && [ ! -e "$p/drive_c/users/crossover/AppData/Local/SWTOR" ]; then
    for u in "$p"/drive_c/users/*; do
      case "${u##*/}" in Public|crossover) continue ;; esac
      if [ -d "$u/AppData/Local/SWTOR" ]; then
        say "Taking over the game settings of Wine user ${u##*/}"
        SETTINGS_USER=${u##*/}
        run mkdir -p "$p/drive_c/users/crossover/AppData/Local"
        run cp -c -R -p "$u/AppData/Local/SWTOR" "$p/drive_c/users/crossover/AppData/Local/"
        break
      fi
    done
  fi

  sys="$p/drive_c/windows/system32"
  phase 3
  say "Installing d9mt ($D9MT_VERSION) as the game's Direct3D 9"
  if [ -z "$DRY" ] && [ ! -e "$sys/d3d9.dll.wine" ]; then
    [ -f "$sys/d3d9.dll" ] || die "Wine's d3d9.dll is missing in the prefix."
    # (Wine's own: a builtin copy, or the engine's "Wine placeholder DLL", its compatdb picks
    # the d3d9 tree)
    if dd if="$sys/d3d9.dll" bs=1 skip=64 count=24 2>/dev/null | grep -q 'Wine builtin\|Wine placeholder'; then
      run mv "$sys/d3d9.dll" "$sys/d3d9.dll.wine"
    else
      warn "system32/d3d9.dll is not Wine's own; replacing it without keeping a copy"
    fi
  fi
  install_d3d9
}

install_d3d9() {
  copy_atomic "$RES/d9mt/d3d9.dll" "$SOM/$D3D9_REL" 644
  D9MT_SAVED=""   # (the three are this version's now: a later failure keeps them, see backup_d9mt)
}

# The Game Mode bundle (as SWGL on Mac makes it for this engine): a clone of the engine's loader
# as the bundle's executable, and an ntdll.so link next to it (the loader looks for ntdll.so
# beside its resolved path; ntdll then finds the rest of the engine from its own real path).
# No LSUIElement (the loader has its own embedded Info.plist anyway).
# Its icon is a copy of the official app's (this app's own if that has none): macOS's Game Mode
# banner looks it up by the bundle identifier in LaunchServices, so the bundle is registered there.
install_gamemode() {
  local new pre icon="$BS_APP/Contents/Resources/app.icns"
  [ -f "$icon" ] || icon="$RES/AppIcon.icns"
  pre=$(engine_loader "$ENG")
  say "Creating the Game Mode bundle"
  new="$SOM/gamemode/.new.$$"
  run rm -rf "$new"
  run mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources"
  run cp "$icon" "$new/Contents/Resources/app.icns"
  put "$new/Contents/Info.plist" 644 <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key><string>swtor.exe</string>
	<key>CFBundleIconFile</key><string>app.icns</string>
	<key>CFBundleIdentifier</key><string>$GAME_APP_ID</string>
	<key>CFBundleName</key><string>Star Wars - The Old Republic</string>
	<key>CFBundleDisplayName</key><string>Star Wars - The Old Republic</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
	<key>CFBundleShortVersionString</key><string>$VERSION</string>
	<key>CFBundleVersion</key><string>$VERSION</string>
	<key>LSApplicationCategoryType</key><string>public.app-category.role-playing-games</string>
	<key>LSSupportsGameMode</key><true/>
	<key>GCSupportsGameMode</key><true/>
</dict>
</plist>
EOF
  # An APFS clone of the loader, not a re-signed copy: the same bytes keep the same code
  # identity and Rosetta cache. Must stay byte-identical to the engine's loader: the wrapper
  # checks. (relative link: Contents/MacOS -> $SOM/engine/lib/wine/x86_64-unix/ntdll.so)
  run cp -c "$pre" "$new/Contents/MacOS/swtor.exe"
  run ln -s "../../../../engine/lib/wine/x86_64-unix/ntdll.so" "$new/Contents/MacOS/ntdll.so"
  run rm -rf "$GAME_APP"
  run mv "$new" "$GAME_APP"
  if [ -x "$LSREGISTER" ]; then run "$LSREGISTER" -f "$GAME_APP" || log "could not register $GAME_APP with LaunchServices"; fi
}

# retire_old_gamemode: env names the new Game Mode bundle (only that line changes, a # before it
# stays), then the old bundle goes, with the links to it and its LaunchServices entry. Only with the
# new one in place. A failure is only logged: the old bundle stays while env names it, and the next
# hook check tries again.
retire_old_gamemode() {
  local env="$SOM/env" new="$SOM/env.new.$$"
  if env_names_old_gamemode; then
    if [ -n "$DRY" ]; then echo "[dry-run] name $GAME_APP in $env"
    elif sed "/^#*SWTOR_GAMEMODE_APP=/s|/gamemode/SWTOR\.app\"|/gamemode/${GAME_APP##*/}\"|" "$env" >"$new" &&
      chmod 644 "$new" && mv -f "$new" "$env"; then log "+ $env names $GAME_APP"
    else
      rm -f "$new" || true
      log "could not name $GAME_APP in $env"
      return 0
    fi
  fi
  [ -e "$GAME_APP_OLD" ] || return 0
  remove_gamemode_link || true   # (it names the old bundle; the wrapper makes it again)
  if [ -x "$LSREGISTER" ]; then run "$LSREGISTER" -u "$GAME_APP_OLD" || log "could not unregister $GAME_APP_OLD"; fi
  run rm -rf "$GAME_APP_OLD" || log "could not remove $GAME_APP_OLD"
}
env_names_old_gamemode() { grep -q '^#*SWTOR_GAMEMODE_APP=.*/gamemode/SWTOR\.app"' "$SOM/env" 2>/dev/null; }

# refresh_gamemode: rehook's repair of an older version's Game Mode bundle (no icon, or the old name
# and identifier). Left for the next check while something of SWTOR runs; a failure is only logged.
refresh_gamemode() {
  local c="$GAME_APP/Contents" make=1 rc
  if [ -f "$c/Resources/app.icns" ] && grep -q CFBundleIconFile "$c/Info.plist" 2>/dev/null &&
    grep -qF "<string>$GAME_APP_ID</string>" "$c/Info.plist"; then make=""; fi
  if [ -z "$make" ] && [ ! -e "$GAME_APP_OLD" ] && ! env_names_old_gamemode; then return 0; fi
  mkdir "$SOM/.lock" 2>/dev/null || return 0
  # (not in an || list: set -e would be off in install_gamemode, and a failed copy moved in place)
  set +e
  ( set -e
    if [ ! -f "$MANIFEST" ] || ! engine_current || running_now; then log "the Game Mode bundle is an older one; left alone for now"
    else
      [ -z "$make" ] || install_gamemode
      retire_old_gamemode
    fi ) >/dev/null 2>&1
  rc=$?
  set -e
  if [ "$rc" != 0 ]; then
    rm -rf "$SOM/gamemode/.new.$$" 2>/dev/null || true
    log "could not make the Game Mode bundle again (status $rc)" || true
  fi
  rmdir "$SOM/.lock" 2>/dev/null || true
}

write_env() {
  local gm hud dbg upd fps notify_log="" ab="" dx12_rule="" dx12_env="" tree drv="" mcfg="" eff_drv=""
  say "Writing the settings file $SOM/env"
  # (an older version's bundle until there is a new one, see retire_old_gamemode)
  gm=$GAME_APP
  [ -d "$gm" ] || [ ! -d "$GAME_APP_OLD" ] || gm=$GAME_APP_OLD
  gm="SWTOR_GAMEMODE_APP=\"$gm\""
  [ "$(setting gamemode)" = on ] || gm="#$gm   (Game Mode is off in Settings)"
  if [ "$(setting hud)" = on ]; then
    hud="MTL_HUD_ENABLED=1
# where the HUD sits (Settings: Metal HUD Position); Shift+F9 hides and shows it in the game,
# Shift+F12 or a triple-click inside its area opens macOS's HUD settings panel
MTL_HUD_ALIGNMENT=$(setting hudpos)"
  else
    hud="#MTL_HUD_ENABLED=1   (off in Settings)"
  fi
  local scale="" scene_env=""
  case "$(setting metalfx)" in
    quality) scale=0.75 ;;
    balanced) scale=0.67 ;;
    performance) scale=0.50 ;;
  esac
  if [ -n "$scale" ]; then
    scene_env="
D9MT_SCENE_SCALE=$scale
MULLION_SWTOR_SCENE_SCALE=$scale"
  fi
  fps=$(setting fpslimit)
  [ "$fps" != off ] || fps=0
  if [ "$(setting debug)" = on ]; then
    dbg="# Debug logging is on in Settings: d9mt's info messages, per-frame timing (HITCH, PSOBUILD,
# STATS and RESTORE once a second) and memory statistics (DIAG MEM) in wine.log. Costs some
# performance.
DXVK_LOG_LEVEL=info
D9MT_PROFILE=1
D9MT_MEMSTATS=1
# d9mt's live debug flags, read once a second while the game runs: $D9MT_FLAGS_FILE
# (one flag per line, # comments; the file lists them)
D9MT_DEBUG_FILE='C:\\d9mt\\flags.txt'
# Wine debug output of the game (the wrapper uses it for swtor.exe only): RAWMOUSE (raw
# mouse-look, once a second while it moves) and THREADCPU (CPU time of the game's busiest
# threads and of the wineserver, once a second; ThreadCpuStats=y for swtor.exe in the prefix,
# so not from the session's other processes) from the app's Mac driver
SWTOR_GAME_WINEDEBUG=-all,warn+rawmouse,warn+threadcpu"
    write_d9mt_flags
  else
    dbg="# d9mt's own warnings and errors only (cheap); Debug logging in Settings adds more
DXVK_LOG_LEVEL=warn"
  fi
  upd=$([ "$(setting updates)" = on ] && echo 1 || echo 0)
  # development builds: no update check from the game's start (Updates.swift: no automatic
  # Sparkle checks either; Check for Updates… still works)
  [ "$CHANNEL" = release ] || upd=0
  # in a sandbox, the wrapper's notifications go to a file, and its btm-check never reads macOS's
  # log
  [ -z "$ROOT" ] || notify_log="SWTOR_NOTIFY_LOG=\"$LOGS/notifications.log\"
SWTOR_ON_MAC_ROOT=\"$ROOT\""
  # Development builds: d9mt's A/B switches for the next game starts (Resources/d9mt-ab.sh) live
  # in a file of their own, so rewriting this one (Settings, Reinstall) keeps them. Release
  # builds never read it.
  if [ "$CHANNEL" = dev ]; then
    ab="
# Development build: d9mt's A/B switches set by d9mt-ab.sh in the app's Resources (its status
# shows them), until it resets them
[ ! -f \"$SOM/d9mt-ab.env\" ] || . \"$SOM/d9mt-ab.env\""
  fi
  # DirectX 12 (experimental, macOS 26.4+): a compatdb rule that gives swtor_RC2.exe its
  # driver's DXGI tree (a rule naming an exe applies after the exe=* ones, whatever the line
  # order), and the wrapper's switch. Off, env is the same as without the setting.
  if [ "$(setting dx12)" = on ] && ! dx12_supported; then
    local os_v
    os_v=$(macos_version | LC_ALL=C tr -cd 'A-Za-z0-9._-')
    dx12_env="
# DirectX 12 is on in Settings, but requires macOS $MACOS_DX12_MIN or later (this Mac runs ${os_v:-unknown}): the game starts as swtor.exe
SWTOR_DX12_FALLBACK=\"requires macOS $MACOS_DX12_MIN or later (this Mac runs ${os_v:-unknown}): starting swtor.exe\""
  elif dx12_on && ! dx12_driver_ok; then
    dx12_env="
# DirectX 12 is on in Settings, but driver $(dx12_driver) is not ready: the game starts as swtor.exe"
  elif dx12_on; then
    eff_drv=$(dx12_driver)
    case "$eff_drv" in
      gptk*) tree=gptk
        drv="
# the D3DMetal in its DXGI tree, which wine.log names
SWTOR_DX12_DRIVER_VERSION=\"$(gptk_version)\""
        # D3DMetal from som.sh dx12-gptk: the wrapper has the game's ntdll load the import's
        # libd3dshared (the one the tree's links name), not lib/external's
        [ ! -f "$GPTK_IMPORT/IMPORTED" ] || drv="$drv
SWTOR_DX12_LIBD3DSHARED=\"$GPTK_IMPORT/libd3dshared.dylib\"" ;;
      mullion*) tree=dxmt
        # Mullion's options for the client (option=value pairs, ; between them, all in the one
        # MULLION_CONFIG line): the DirectX 12 Frame Rate Limit, if one is set
        [ "$(setting dx12fps)" = off ] || mcfg="${mcfg:+$mcfg;}d3d12.preferredMaxFrameRate=$(setting dx12fps)"
        [ -z "$mcfg" ] || drv="
# Mullion's options (Settings: DirectX 12 Frame Rate Limit)
MULLION_CONFIG=\"$mcfg\"" ;;
    esac
    dx12_rule="
name=swtor-dx12;exe=swtor_RC2.exe;dxgi=$tree"
    dx12_env="
# DirectX 12 (experimental, Settings): the wrapper starts swtor_RC2.exe instead of swtor.exe,
# on this driver (compatdb's swtor-dx12 rule above names its DXGI tree)
SWTOR_DX12=1
SWTOR_DX12_DRIVER=$eff_drv$drv
# the DirectX 12 set's Metal HUD for swtor_RC2.exe (the lines above are the DirectX 9 set's,
# which swtor.exe gets, also when DirectX 12 falls back to it)
SWTOR_DX12_HUD=$([ "$(set_value dx12 hud)" = on ] && echo 1 || echo 0)
SWTOR_DX12_HUD_POS=$(set_value dx12 hudpos)"
    # (the driver's build, which wine.log names)
    [ "$tree" != dxmt ] || dx12_env="$dx12_env
SWTOR_DX12_DRIVER_VERSION=\"$(mullion_version)\""
  fi
  put "$SOM/env" 644 <<EOF
# SWTOR on Mac $VERSION: settings the Wine wrapper in Broadsword's Wine folder reads at every
# Wine start. Made from settings.conf by the installer and the app's Settings window, which
# overwrite this file: change the settings there.

# Faster Wine thread sync, no Wine debug output
WINEMSYNC=1
WINEDEBUG=-all

# SWTOR on Mac's Wine engine ($ENGINE_TITLE, self-contained) and prefix
SWTOR_ENGINE="$ENG"
SWTOR_ENGINE_ID=$ENGINE_ID
SWTOR_ENGINE_NAME=$ENGINE_NAME
SWTOR_PREFIX="$SOM/prefix"
SWTOR_D9MT=$D9MT_VERSION
# the engine's compatdb: DXGI on wined3d for every process (no D3DMetal, no DXMT winemetal)
WINE_COMPATDB='$ENGINE_COMPATDB$dx12_rule'$dx12_env
# macOS Game Mode: the game runs from a bundle copy of the engine's loader
$gm
# the official app's icon: the game's in the Dock and Cmd+Tab if the Game Mode bundle has none
SWTOR_OFFICIAL_ICON="$BS_APP/Contents/Resources/app.icns"
SWTOR_LOG_DIR="$LOGS"
SWTOR_LOG_FILTER=.

# d9mt: Direct3D 9 straight to Metal (d3d9.dll in the prefix, winemetal bridge in the engine)
WINEDLLOVERRIDES="d3d9=n,b"
DXVK_CONFIG_FILE="$SOM/dxvk.conf"
# how much video memory d9mt keeps in use: auto (by the Mac's memory), low, medium, high,
# ultra, unlimited
D9MT_MEMORY_PROFILE=$(setting memory)
# d9mt's pipeline state cache: the pipelines the game used, rebuilt in the background at the
# next start; in the per-user cache dir, next to d9mt's shader cache and pipeline archives
D9MT_STATE_CACHE="${USER_CACHE}d9mt/state"
$dbg

# Apple's Metal HUD (FPS, frame times)
$hud$scene_env

# Frame Rate Limit (0: off): the wrapper gives the game d9mt's cap, D9MT_FPS_CAP (even frame
# times; at 30 on a 60 Hz display every frame stays on screen for two refreshes). Only on
# battery (1): only if the Mac runs on battery when the game starts (one look, nothing watches
# it later).
SWTOR_FPS_LIMIT=$fps
SWTOR_FPS_LIMIT_BATTERY=$([ "$(setting fpsbattery)" = on ] && echo 1 || echo 0)

SWTOR_OVERLAY_ENABLED=$([ "$(setting overlay)" = on ] && echo 1 || echo 0)
SWTOR_OVERLAY_LINES=$(setting overlaylines)
SWTOR_OVERLAY_POS=$(setting overlaypos)
SWTOR_OVERLAY_OFFSET=$(setting overlayoffset)

# Native fullscreen (1: on): NativeFullscreen=y for swtor.exe in the prefix, the app's Mac
# driver; the wrapper turns on the driver's nativefs debug channel for the game (NATIVEFS: lines
# in wine.log) and names the setting there
SWTOR_NATIVE_FULLSCREEN=$([ "$(setting nativefs)" = on ] && echo 1 || echo 0)

# At most once a day, when the game starts: look for a newer SWTOR on Mac (a notification
# if there is one; the app updates itself)
SWTOR_ON_MAC_VERSION=$VERSION
SWTOR_APP_DIR="$SOM"
SWTOR_UPDATE_FEED="$FEED_URL"
SWTOR_UPDATE_CHECK=$upd
# the settings set chosen (one per renderer: dx9, dx12); the wrapper names in wine.log the one
# the game ran with
SWTOR_SETTINGS_SET=$(settings_set)

# When the Wine session's start had to end leftover Wine processes: did macOS end the last
# session because the launcher is not allowed in the background? (this app's som.sh btm-check;
# a notification if so)
SWTOR_SOM_SH="$RES/som.sh"
$notify_log$ab
EOF
}

# Debug Logging: d9mt's live debug flags file in the prefix (D9MT_DEBUG_FILE=C:\d9mt\flags.txt).
# Written once, with every flag commented out; edits are kept. d9mt also writes its frame
# dumps (flag dump) and d9mt-debug.log into that folder. Gone with the prefix at Uninstall.
D9MT_FLAGS_FILE="$SOM/prefix/drive_c/d9mt/flags.txt"
write_d9mt_flags() {
  [ -d "$SOM/prefix/drive_c" ] || return 0
  [ -f "$D9MT_FLAGS_FILE" ] && return 0
  run mkdir -p "${D9MT_FLAGS_FILE%/*}"
  put "$D9MT_FLAGS_FILE" 644 <<'EOF'
# d9mt live debug flags (SWTOR on Mac, Debug Logging on). d9mt reads this file once a second
# while the game runs; a flag is on while its line is here without the leading #. Output goes
# to ~/Library/Logs/SWTOR on Mac/wine.log.
#
# no_attach_opt   attachment load/store optimization off (the previous Load/Store actions), for A/B
# att_trace       log up to 400 render-pass load/store decisions and re-clears (D9MT-ATT lines);
#                 remove the line and add it again for the next 400
# dump            dump the next frame's draws to d9mt-dump-<n>.txt in this folder (re-save the
#                 file for another; ignored if already here when the game starts)
EOF
}

# d9mt's options: Resources/dxvk.conf, with vsync (d3d9.presentInterval = 1) unless it is
# off in Settings
write_dxvk_conf() {
  if [ "$(setting vsync)" = on ]; then
    put "$SOM/dxvk.conf" 644 <"$RES/dxvk.conf"
  else
    sed 's/^d3d9\.presentInterval = 1$/# d3d9.presentInterval = 1   (vsync is off in Settings)/' "$RES/dxvk.conf" |
      put "$SOM/dxvk.conf" 644
  fi
}

HOOK_DIR="" HOOK_PATHS="" HOOK_READY="" HOOK_COMMITTED="" MANIFEST_TMP=""

hook_checkpoint() {
  if [ -n "$ROOT" ] && [ "${SWTOR_ON_MAC_TEST_FAIL:-}" = "$1" ]; then
    echo "Injected failure at $1"
    return 1
  fi
}

begin_hook() {
  local f
  BIN_REAL_EXISTED=$([ -d "$BS_WINE/bin-real" ] && echo true || echo false)
  if [ -z "$DRY" ]; then
    [ ! -L "$BS_WINE/bin-real" ] && [ ! -L "$BS_WINE/bin" ] || die "Unexpected link in Broadsword's Wine folder."
    [ -w "$BS_WINE/bin" ] || die "Cannot write to Broadsword's Wine folder."
    if [ -e "$BS_WINE/bin-real" ]; then
      [ -d "$BS_WINE/bin-real" ] && [ -w "$BS_WINE/bin-real" ] || die "Cannot write to bin-real in Broadsword's Wine folder."
    fi
    HOOK_DIR=$(mktemp -d "$BS_WINE/.som.XXXXXX")
    mkdir "$HOOK_DIR/bin" "$HOOK_DIR/bin-real"
    for f in $HOOK_PATHS; do
      if [ -e "$BS_WINE/$f" ] || [ -L "$BS_WINE/$f" ]; then
        [ ! -d "$BS_WINE/$f" ] && { [ -f "$BS_WINE/$f" ] || [ -L "$BS_WINE/$f" ]; } ||
          die "Unexpected file in Broadsword's Wine folder ($f)."
        cp -R -P -p "$BS_WINE/$f" "$HOOK_DIR/$f"
      fi
    done
    HOOK_READY=1
  fi
  run mkdir -p "$BS_WINE/bin-real"
}

finish_hook() {
  local f failed=""
  if [ -n "$HOOK_READY" ] && [ -z "$HOOK_COMMITTED" ]; then
    for f in $HOOK_PATHS; do
      if [ -e "$HOOK_DIR/$f" ] || [ -L "$HOOK_DIR/$f" ]; then
        mv -f "$HOOK_DIR/$f" "$BS_WINE/$f" || failed=1
      else
        rm -f "$BS_WINE/$f" || failed=1
      fi
    done
    if [ "$BIN_REAL_EXISTED" = false ]; then rmdir "$BS_WINE/bin-real" 2>/dev/null || true; fi
  fi
  if [ -n "$failed" ]; then
    warn "Could not restore the whole launcher hook. Kept its backup in $HOOK_DIR." || true
  elif [ -n "$HOOK_DIR" ]; then
    rm -rf "$HOOK_DIR" || true
  fi
  if [ -n "$MANIFEST_TMP" ]; then rm -f "$MANIFEST_TMP" || true; fi
}

install_helpers() {
  local h
  for h in $1; do
    if [ -n "$DRY" ]; then copy_atomic "$RES/helpers/$h" "$BS_WINE/bin-real/$h" 755; continue; fi
    copy_atomic "$RES/helpers/$h" "$HOOK_DIR/new" 755
    run mv -f "$HOOK_DIR/new" "$BS_WINE/bin-real/$h"
    hook_checkpoint "$h"
  done
}

# Puts the wrapper in place of Broadsword's preloaders; the real ones go to bin-real.
install_wrapper() {
  local bin="$BS_WINE/bin" real="$BS_WINE/bin-real" b h conf_esc
  for b in $PRELOADERS; do HOOK_PATHS="$HOOK_PATHS bin/$b bin-real/$b"; done
  for h in $HELPERS; do HOOK_PATHS="$HOOK_PATHS bin-real/$h"; done
  begin_hook
  ORIG_SHAS=""
  for b in $PRELOADERS; do
    if is_macho "$bin/$b"; then
      # Broadsword's real preloader: first install, or the launcher updated its Wine since
      run mv -f "$bin/$b" "$real/$b"
    fi
    hook_checkpoint "move-$b"
    if [ -z "$DRY" ]; then
      is_macho "$real/$b" || die "Broadsword's real $b is missing (neither in bin nor in bin-real). Repair the official install first."
      ORIG_SHAS="$ORIG_SHAS $b=$(sha256 "$real/$b")"
    fi
  done
  conf_esc=$(printf '%s' "$SOM/env" | sed 's/[&|\\]/\\&/g')
  for b in $PRELOADERS; do
    if [ -n "$DRY" ]; then echo "[dry-run] write $bin/$b"; continue; fi
    sed "s|@CONF@|$conf_esc|" "$RES/wine-wrapper.sh" | put "$HOOK_DIR/new" 755
    run mv -f "$HOOK_DIR/new" "$bin/$b"
    hook_checkpoint "wrapper-$b"
  done
  install_helpers "$HELPERS"
  if [ -z "$DRY" ]; then MANIFEST_TMP=$(mktemp "$SOM/.manifest.XXXXXX"); fi
}

commit_manifest() {
  [ -z "$DRY" ] || return 0
  [ ! -d "$MANIFEST" ] || die "Cannot replace the install manifest."
  local pair
  for pair in $ORIG_SHAS; do
    [ "$(json_get "$MANIFEST_TMP" "original_preloaders_sha256.${pair%%=*}")" = "${pair#*=}" ] ||
      die "Could not verify the install manifest."
  done
  chmod 644 "$MANIFEST_TMP"
  trap '' TERM INT HUP
  mv -f "$MANIFEST_TMP" "$MANIFEST"
  HOOK_COMMITTED=1 MANIFEST_TMP=""
}

write_manifest() {
  local pair pre="" first=1 user
  # the Wine user in Broadsword's prefix whose game settings were taken over (Uninstall
  # copies them back there); kept from an earlier install
  user=${SETTINGS_USER:-$(json_get "$MANIFEST" settings_user)}
  user=${user:-$(bs_settings_user)}
  for pair in $ORIG_SHAS; do
    [ $first = 1 ] || pre="$pre,"
    pre="$pre
    \"${pair%%=*}\": \"${pair#*=}\""
    first=0
  done
  if [ -n "$DRY" ]; then echo "[dry-run] write $MANIFEST"; return; fi
  local driver ntdll d3dx9
  driver=$(sha256 "$ENG/lib/wine/x86_64-unix/winemac.so")
  ntdll=$(sha256 "$ENG/lib/wine/x86_64-unix/ntdll.so")
  d3dx9=$(sha256 "$ENG/lib/wine/x86_64-windows/d3dx9_43.dll")
  cat >"$MANIFEST_TMP" <<EOF
{
  "app": "SWTOR on Mac",
  "version": "$VERSION",
  "installed": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "d9mt": "$D9MT_VERSION",
  "engine_id": "$ENGINE_ID",
  "engine": "$ENGINE_NAME",
  "engine_sha256": "$ENGINE_SHA256",
  "winemac": "$([ "$(winemac_wanted)" = on ] && echo app || echo stock)",
  "winemac_sha256": "$driver",
  "ntdll": "app",
  "ntdll_sha256": "$ntdll",
  "d3dx9": "app",
  "d3dx9_sha256": "$d3dx9",
  "broadsword_wine": "$BS_WINE",
  "previous_wrapper": "$WRAPPER_STATE",
  "bin_real_created": $([ "$BIN_REAL_EXISTED" = false ] && echo true || echo false),
  "settings_user": "$user",
  "settings_sets": "yes",
  "original_preloaders_sha256": {$pre
  },
  "helpers": ["setsid-exec", "hold-launcher"],
  "app_files": ["$(echo $APP_FILES | sed 's/ /", "/g')"]
}
EOF
  hook_checkpoint manifest
  commit_manifest
}

# --- Game settings (graphics options, UI layouts, key bindings): a new prefix starts with a
# clone of those in Broadsword's prefix (install_prefix); Uninstall copies them back.
GAME_SETTINGS_REL="AppData/Local/SWTOR/swtor/settings"

# The Wine user in Broadsword's prefix that has SWTOR's settings (Broadsword's Wine names it
# after the Mac user)
bs_settings_user() {
  local u
  for u in "$BS_WINE"/drive_c/users/*; do
    case "${u##*/}" in Public|crossover|\*) continue ;; esac
    if [ -d "$u/AppData/Local/SWTOR" ]; then echo "${u##*/}"; return; fi
  done
}

# Copies the game settings of SWTOR on Mac's prefix (Wine user crossover) back to
# Broadsword's prefix, so changes made while using SWTOR on Mac stay. Broadsword's previous
# folder is kept as settings-backup-<time> next to it (an APFS clone); files only it has stay.
# ContextError.ini (the game's last error) is not copied. Nothing happens if they are equal.
restore_game_settings() {
  local src="$SOM/prefix/drive_c/users/crossover/$GAME_SETTINGS_REL" user dst bak item changed=""
  if [ ! -d "$src" ]; then say "No game settings in SWTOR on Mac's prefix to copy back"; return 0; fi
  user=$(json_get "$MANIFEST" settings_user)
  user=${user:-$(bs_settings_user)}
  user=${user:-$(id -un)}
  case "$user" in */*|.|..|"") warn "Game settings not copied back (no Wine user in Broadsword's prefix)"; return 0 ;; esac
  [ -d "$BS_WINE/drive_c/users" ] ||
    { warn "Game settings not copied back: Broadsword's prefix has no drive_c/users"; return 0; }
  dst="$BS_WINE/drive_c/users/$user/$GAME_SETTINGS_REL"
  # anything to copy? (ContextError.ini aside)
  for item in "$src"/* "$src"/.[!.]*; do
    [ -e "$item" ] || continue
    # (and a write of som.sh fit-window's that didn't finish)
    case "${item##*/}" in ContextError.ini|client_settings.ini.new.*|client_settings_DX12.ini.new.*) continue ;; esac
    if ! diff -r -q "$item" "$dst/${item##*/}" >/dev/null 2>&1; then changed=1; break; fi
  done
  if [ -z "$changed" ]; then say "Game settings are the same in both prefixes"; return 0; fi
  say "Copying your game settings back to Broadsword's prefix (Wine user $user)"
  if [ -d "$dst" ]; then
    bak="$dst-backup-$(date +%Y%m%d-%H%M%S)"
    run cp -c -R -p "$dst" "$bak"
    say "Broadsword's previous game settings: ${bak#"$BS_WINE/"}"
  fi
  run mkdir -p "$dst"
  for item in "$src"/* "$src"/.[!.]*; do
    [ -e "$item" ] || continue
    # (and a write of som.sh fit-window's that didn't finish)
    case "${item##*/}" in ContextError.ini|client_settings.ini.new.*|client_settings_DX12.ini.new.*) continue ;; esac
    if [ -d "$item" ]; then
      run mkdir -p "$dst/${item##*/}"
      run cp -c -R -p "$item/." "$dst/${item##*/}/"
    else
      run cp -c -p "$item" "$dst/"
    fi
  done
}

# --- 0.1.3's launcher-update guard, a launchd job: Install (an update over 0.1.3 or older) and
# Uninstall remove it, idempotently (unloaded if it is loaded; in a sandbox it never was).
# agent_state: the old launchd job as launchctl reports it: loaded (print succeeds), absent
# (print's 113, "could not find service"), or unknown (any other answer: not to be taken for
# absent). Without launchctl (a sandbox without a stand-in): absent.
agent_state() {
  local rc=0
  [ -n "$LAUNCHCTL" ] || { echo absent; return; }
  "$LAUNCHCTL" print "gui/$(id -u)/$AGENT_LABEL" >/dev/null 2>&1 || rc=$?
  case "$rc" in 0) echo loaded ;; 113) echo absent ;; *) echo "unknown (launchctl print: status $rc)" ;; esac
}

# unload_agent: the job unloaded if it is loaded; dies (before anything has changed) if it stays
# loaded or its state can't be told. Install and Uninstall call it first, right after the lock.
unload_agent() {
  local svc st
  svc="gui/$(id -u)/$AGENT_LABEL"
  st=$(agent_state)
  case "$st" in
    absent) return 0 ;;
    unknown*) die "SWTOR on Mac could not check whether the launcher-update guard of an older version (the launchd job $AGENT_LABEL) still runs ($st), so nothing was changed. Try again; if it keeps failing, run this in Terminal: launchctl bootout $svc" ;;
  esac
  run "$LAUNCHCTL" bootout "$svc" 2>/dev/null || true
  [ -z "$DRY" ] || return 0
  st=$(agent_state)
  case "$st" in
    absent) log "unloaded the launchd job $AGENT_LABEL" ;;
    *) die "The launcher-update guard of an older SWTOR on Mac (the launchd job $AGENT_LABEL) could not be stopped ($st), so nothing was changed. Run this in Terminal, then try again: launchctl bootout $svc" ;;
  esac
}

# remove_agent_files: the job's plist and agent/ copy, once it is unloaded (unload_agent)
remove_agent_files() {
  if [ -f "$AGENT_PLIST" ]; then
    run rm -f "$AGENT_PLIST"
    say "Removed the launcher-update guard of an older version (the launchd job $AGENT_LABEL): nothing of SWTOR on Mac runs while it is closed any more"
  fi
  if [ -d "$AGENT_DIR" ]; then run rm -rf "$AGENT_DIR"; fi
}

# Whether something in Broadsword's Wine/bin changed in the last $SETTLE seconds: a launcher
# update may still be writing (rehook then leaves it alone; the app doesn't wait for it).
recently_changed() {
  local newest
  newest=$(find "$BS_WINE/bin" -maxdepth 1 -exec stat -f %m {} + 2>/dev/null | sort -n | tail -1)
  [ $(( $(date +%s) - ${newest:-0} )) -lt "$SETTLE" ]
}

on_rehook_exit() {
  local st=$?
  trap '' TERM INT HUP
  finish_hook
  if [ $st -ne 0 ] && [ -z "$DRY$HOOK_COMMITTED" ]; then
    log "rehook failed (status $st)" || true
    echo "@error SWTOR's launcher updated its Wine and SWTOR on Mac could not hook itself back in. Click Repair the Launcher Hook."
  fi
  if [ -n "${REHOOK_LOCKED:-}" ]; then rmdir "$SOM/.lock" 2>/dev/null || true; fi
}

# The app's check when it opens, and before Play SWTOR (no launchd job: nothing runs while the
# app is closed). Idempotent: if the wrapper is still in place it only makes sure the helpers
# are; if a launcher update replaced the preloaders, it hooks the wrapper back in (as Install
# does) and says so. Leaves everything alone while an install, uninstall or settings change
# runs, if another wrapper is there, or if the launcher is changing its Wine right now (a
# preloader missing, or Wine/bin changed in the last $SETTLE seconds): the window then shows
# the hook as removed and offers Repair. One "@done" or "@notice" line for the app.
# rehook_inspect: the hook as it is (read only): REDO (a preloader is Broadsword's again),
# ODD (a preloader missing, or wine64 not a program: a launcher update half way), OTHER (another
# tool's wrapper), NEED (missing helpers next to the real preloaders), STATES (for the log)
rehook_inspect() {
  local b st h
  REDO="" ODD="" OTHER="" NEED="" STATES=""
  for b in $PRELOADERS; do
    st=$(wrapper_state_of "$b")
    STATES="$STATES $b=$st"
    case "$st" in
      ours) ;;
      stock|replaced) REDO=1 ;;
      personal|foreign) OTHER=1 ;;
      missing) ODD=1 ;;
    esac
  done
  if [ -n "$REDO" ] && ! is_macho "$BS_WINE/bin/wine64"; then ODD=1; fi
  for h in $HELPERS; do [ -x "$BS_WINE/bin-real/$h" ] || NEED="$NEED $h"; done
}

# rehook_leave <when>: the answer if rehook must leave it alone ("@notice ..."), else nothing
rehook_leave() {
  if [ -n "$OTHER" ]; then log "state:$STATES ($1); another Wine wrapper is installed: not ours to change"; echo "@notice other"
  elif [ -n "$ODD" ] || recently_changed; then log "state:$STATES ($1); the launcher is changing its Wine; leaving it alone"; echo "@notice changing"
  fi
}

# --- The installed binaries against the app's
# An app rebuilt or restaged under the same version has other bytes behind the same version
# names, so only the content says whether the engine and the prefix have this app's binaries.

# same_version: the install is this version's, with its engine and settings sets (else it takes
# Update or Reinstall, which also writes env, the prefix and the wrapper for it)
same_version() { [ "$(json_get "$MANIFEST" version)" = "$VERSION" ] && engine_current && sets_installed; }

# differs <this app's file> <installed file>: a file this app doesn't have is no difference
differs() { [ -f "$1" ] && ! cmp -s "$1" "$2"; }

# binaries_stale: an installed binary isn't, byte for byte, the one Install would put there now
# (the Mac driver: the app's or the engine's own, by the settings; Mullion: only if installed)
binaries_stale() {
  local w="$ENG/lib/wine" want e f src
  differs "$RES/d9mt/d3d9.dll" "$SOM/$D3D9_REL" ||
    differs "$RES/d9mt/winemetal.dll" "$w/x86_64-windows/winemetal.dll" ||
    differs "$RES/d9mt/winemetal.so" "$w/x86_64-unix/winemetal.so" ||
    differs "$RES/wine/ntdll.so" "$w/x86_64-unix/ntdll.so" ||
    differs "$RES/wine/x86_64-windows/d3dx9_43.dll" "$w/x86_64-windows/d3dx9_43.dll" && return 0
  # (the rest follows the settings)
  [ -z "$SETTINGS_UNREAD" ] || return 1
  want=$(winemac_wanted)
  for e in $WINEMAC_FILES; do
    f=${e%%:*}
    if [ "$want" = on ]; then src="$RES/wine/${f#x86_64-unix/}"; else src="$w/$f.stock"; fi
    if differs "$src" "$w/$f"; then return 0; fi
  done
  [ -e "$w/dxgi/dxmt/.mullion" ] && [ "$(mullion_wanted)" = on ] && ! mullion_ready
}

on_refresh_exit() {
  local st=$?
  trap '' TERM INT HUP
  [ -n "$DRY" ] || restore_d9mt
  if [ -n "$MANIFEST_TMP" ]; then rm -f "$MANIFEST_TMP" || true; fi
  [ $st = 0 ] || log "refreshing the installed binaries failed (status $st)" || true
}

# refresh_binaries: this app's binaries into the engine and the prefix, as Install puts them
# there, with env and the manifest's record of them; what backup_d9mt keeps goes back if it
# fails. cmd_rehook runs it in a subshell (its own EXIT trap), with the lock held.
refresh_binaries() {
  D9MT_SAVED="" D3DX9_SAVED="" DXMT_SAVED=""
  trap on_refresh_exit EXIT
  trap 'exit 143' TERM INT HUP
  say "The installed binaries are not this app's build of $VERSION; putting this app's in place"
  backup_d9mt
  install_engine_parts
  install_d3d9
  try_mullion
  write_env
  if [ -z "$DRY" ]; then
    local w="$ENG/lib/wine"
    MANIFEST_TMP=$(mktemp "$SOM/.manifest.XXXXXX")
    cp "$MANIFEST" "$MANIFEST_TMP"
    plutil -replace d9mt -string "$D9MT_VERSION" "$MANIFEST_TMP"
    plutil -replace winemac_sha256 -string "$(sha256 "$w/x86_64-unix/winemac.so")" "$MANIFEST_TMP"
    plutil -replace ntdll_sha256 -string "$(sha256 "$w/x86_64-unix/ntdll.so")" "$MANIFEST_TMP"
    plutil -replace d3dx9_sha256 -string "$(sha256 "$w/x86_64-windows/d3dx9_43.dll")" "$MANIFEST_TMP"
    chmod 644 "$MANIFEST_TMP"
    mv -f "$MANIFEST_TMP" "$MANIFEST"
  fi
  D3DX9_SAVED="" DXMT_SAVED="" MANIFEST_TMP=""
}

# (cmd_rehook, once the hook is right: a refresh that failed is its answer)
refresh_checked() {
  [ "$refreshed" != failed ] ||
    die "The installed SWTOR on Mac is not this app's build of $VERSION and could not be updated (details in $LOGFILE). Click Reinstall."
}

cmd_rehook() {
  local pair h leave rc=0 stale="" refreshed=""
  SETTLE="${SWTOR_ON_MAC_SETTLE:-20}"
  if [ -z "$DRY" ]; then mkdir -p "$LOGS"; LOGFILE="$LOGS/rehook.log"; fi
  log "---- rehook $VERSION"
  [ -f "$MANIFEST" ] || { log "SWTOR on Mac is not installed; nothing to do"; echo "@done not installed"; return 0; }
  [ ! -d "$SOM/.lock" ] || { log "an install, uninstall or settings change is running; leaving it alone"; echo "@notice busy"; return 0; }
  # settings.conf of one set (an earlier version's, or a release build's rewrite): both sets, the
  # DirectX 12 one seeded from it. Only settings.conf: Update writes env, the prefix and the
  # wrapper for this version (an earlier version's install can't change DirectX 12's set before).
  # (A write that fails leaves the file as it was, and the next check tries again.)
  # (the lock released whatever fails; taken meanwhile by a change: busy, as above)
  # (read again with the lock, and written only from that read)
  if [ -z "$DRY" ] && [ -f "$SETTINGS" ] && ! has_two_sets; then
    # (SWTOR_ON_MAC_TEST_MIGRATE: in a sandbox, a test's command run right here, to stage a
    # change of the file or the lock since the read above)
    if [ -n "$ROOT" ] && [ -n "${SWTOR_ON_MAC_TEST_MIGRATE:-}" ]; then eval "$SWTOR_ON_MAC_TEST_MIGRATE"; fi
    mkdir "$SOM/.lock" 2>/dev/null || { log "a settings change just started; leaving it alone"; echo "@notice busy"; return 0; }
    # (a read that fails: the lock released, then the check stops there, the hook untouched)
    ( load_settings || exit 3
      if ! has_two_sets; then
        log "settings: a set for each renderer from now on (DirectX 12's from the settings there were)"
        write_settings || log "settings: could not write both sets now (the next check tries again)"
      fi ) >/dev/null 2>&1 || rc=$?
    rmdir "$SOM/.lock" 2>/dev/null || true
    [ "$rc" != 3 ] || die "$SETTINGS_ERROR"
  fi
  [ -n "$DRY" ] || refresh_gamemode
  rehook_inspect
  if same_version && binaries_stale; then
    if running_now; then log "the installed binaries are not this app's, but SWTOR is running; leaving them alone"
    else stale=1
    fi
  fi
  if [ -z "$REDO$NEED$OTHER$ODD$stale" ]; then log "state:$STATES; the wrapper is in place"; echo "@done in place"; return 0; fi
  leave=$(rehook_leave "before the lock")
  [ -z "$leave" ] || { echo "$leave"; return 0; }
  # Every change only with the lock held (an install, uninstall or settings change may have
  # started or even finished since the check above), and after looking again under it.
  # (SWTOR_ON_MAC_TEST_BETWEEN: in a sandbox, a test's command run right here, to stage that.)
  if [ -n "$ROOT" ] && [ -n "${SWTOR_ON_MAC_TEST_BETWEEN:-}" ]; then eval "$SWTOR_ON_MAC_TEST_BETWEEN"; fi
  mkdir "$SOM/.lock" 2>/dev/null || { log "an install or uninstall just started; leaving it alone"; echo "@notice busy"; return 0; }
  REHOOK_LOCKED=1 WRAPPER_STATE=replaced
  trap on_rehook_exit EXIT
  trap 'exit 143' TERM INT HUP
  if [ ! -f "$MANIFEST" ] || [ ! -f "$SOM/env" ] || [ ! -d "$ENG" ]; then
    log "SWTOR on Mac was uninstalled meanwhile; nothing to do"
    echo "@done not installed"
    return 0
  fi
  rehook_inspect
  log "state:$STATES (with the lock)"
  leave=$(rehook_leave "with the lock")
  [ -z "$leave" ] || { echo "$leave"; return 0; }
  # (settings.conf and the binaries read again with the lock)
  if [ -n "$stale" ] && load_settings && same_version && binaries_stale && ! running_now; then
    # (not in a condition: there set -e wouldn't stop it at a failed step)
    set +e
    ( set -e; refresh_binaries )
    if [ $? = 0 ]; then refreshed=yes; else refreshed=failed; fi
    set -e
  fi
  if [ -z "$REDO" ]; then
    # still hooked in; a launcher update may have removed the helpers next to the real preloaders
    if [ -n "$NEED" ]; then
      for h in $NEED; do HOOK_PATHS="$HOOK_PATHS bin-real/$h"; done
      begin_hook
      install_helpers "$NEED"
    fi
    log "the wrapper is in place"
    HOOK_COMMITTED=1
    refresh_checked
    if [ -n "$refreshed" ]; then echo "@done refreshed"; else echo "@done in place"; fi
    return 0
  fi
  install_wrapper
  if [ -z "$DRY" ]; then
    cp "$MANIFEST" "$MANIFEST_TMP"
    for pair in $ORIG_SHAS; do
      plutil -replace "original_preloaders_sha256.${pair%%=*}" -string "${pair#*=}" "$MANIFEST_TMP"
      hook_checkpoint manifest
    done
    plutil -replace rewrapped -string "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$MANIFEST_TMP"
    commit_manifest
  fi
  log "the wrapper is back in place"
  refresh_checked
  echo "@done rehooked"
}

# The app's "End Leftover Wine Processes": ends them if that is all that runs
cmd_end_leftovers() {
  local l b
  if [ -z "$DRY" ]; then mkdir -p "$LOGS"; LOGFILE="$LOGS/install.log"; fi
  log "---- end-leftovers"
  l=$(proc_list)
  b=$(busy_of "$l")
  case "$b" in
    none) echo "@done No leftover Wine processes are running." ;;
    leftovers)
      end_leftovers
      echo "@done Ended the leftover Wine processes ($(proc_names "$l" engine bswine))." ;;
    *) die "$(busy_message "$b" "$l")" ;;
  esac
}

# --- macOS's Background Task Management (BTM; System Settings > Login Items > App Background
# Activity). When the launcher quits ~30 s after Play while it is
# not allowed in the background, loginwindow ends what it left running: Broadsword's mac_wine
# and SWTOR on Mac's Wine session with it, so the game hangs without a window. loginwindow says
# so in macOS's unified log, a line like
#   2026-10-25 18:04:57.723 I  loginwindow[458:4a665] [com.apple.launchservices:quitsupport]
#   applicationDeath: app=0x0-0x11b11b "Star Wars - The Old Republic Launcher" was foreground,
#   and still had subordinate processes, and is not allowed by BTM so terminating its subordinates.
# btm-check [window]: the times of those ends in the last <window> (24h by default; the app when
# it opens), one line per launcher run (its app=… id), oldest first. Only the line of the end
# itself counts, not loginwindow's "scheduling its subordinates' termination" a second before
# (which may not end in one): a dismissed time stays that event's. Exit 0: found, 1: none, 2:
# the log could not be read, also when the query ran out of time. Needs no root: 1h takes about
# a second, 24h a few. The query gets SWTOR_ON_MAC_BTM_TIMEOUT s (default 60) and is ended after
# that (btm_stop), and so it is when this script ends early (TERM, INT, HUP): nothing of it
# outlives this script, short of a KILL to the script itself (Collect Logs ends the process
# group).
# SWTOR_ON_MAC_BTM_LOG=<file> reads that file instead (a test's fixture, compact style); in a
# sandbox nothing else is read (not even a test's bin/log: that is Collect Logs' GPU query's).
BTM_LINE='not allowed by BTM so terminating its subordinates'
# Ends btm-check's query, if it runs: TERM, KILL after a second if it is still there, then waits
# for it. On the time limit and on the way out (also when this script is ended itself).
btm_stop() {
  local i=0
  [ -n "${BTM_QPID:-}" ] || return 0
  kill "$BTM_QPID" 2>/dev/null || true
  while kill -0 "$BTM_QPID" 2>/dev/null && [ "$i" -lt 5 ]; do sleep 0.2; i=$((i + 1)); done
  kill -KILL "$BTM_QPID" 2>/dev/null || true
  wait "$BTM_QPID" 2>/dev/null || true
  BTM_QPID=""
}
BTM_PREDICATE="process == \"loginwindow\" AND eventMessage CONTAINS \"$BTM_LINE\" AND eventMessage CONTAINS \"Old Republic Launcher\""
cmd_btm_check() {
  local window=${1:-24h} limit=${SWTOR_ON_MAC_BTM_TIMEOUT:-60} st=0 t0=$SECONDS
  case "$window" in [1-9]*[smhd]) ;; *) echo "@error btm-check: the window is a number and s, m, h or d (24h)"; exit 2 ;; esac
  case "${window%?}" in *[!0-9]*) echo "@error btm-check: the window is a number and s, m, h or d (24h)"; exit 2 ;; esac
  case "$limit" in ''|*[!0-9]*) limit=60 ;; esac
  if [ -z "${SWTOR_ON_MAC_BTM_LOG:-}" ] && [ -n "$ROOT" ]; then
    echo "@error btm-check: macOS's log is not read in a sandbox (SWTOR_ON_MAC_BTM_LOG)"; exit 2
  fi
  # the query, a child of this script ($! is the query itself), ended with it in any case
  BTM_OUT=$(mktemp "${TMPDIR:-/tmp}/som-btm.XXXXXX") BTM_QPID=""
  trap 'btm_stop; rm -f "$BTM_OUT"' EXIT
  trap 'exit 2' TERM INT HUP
  if [ -n "${SWTOR_ON_MAC_BTM_LOG:-}" ]; then
    cat "$SWTOR_ON_MAC_BTM_LOG" </dev/null >"$BTM_OUT" 2>/dev/null &
  else
    # (/usr/bin/log, never zsh's log builtin)
    /usr/bin/log show --last "$window" --style compact --info --predicate "$BTM_PREDICATE" </dev/null >"$BTM_OUT" 2>/dev/null &
  fi
  BTM_QPID=$!
  while kill -0 "$BTM_QPID" 2>/dev/null; do
    if [ $((SECONDS - t0)) -ge "$limit" ]; then
      btm_stop
      echo "@error btm-check: the log query ran out of time ($limit s)"; exit 2
    fi
    sleep 0.2
  done
  wait "$BTM_QPID" || st=$?
  BTM_QPID=""
  [ "$st" = 0 ] || { echo "@error btm-check: the log could not be read (status $st)"; exit 2; }
  # (the same test again, loginwindow by the process column: a fixture holds other lines too;
  # without an app=… id, one per minute)
  LC_ALL=C awk -v line="$BTM_LINE" '
    /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] / && $4 ~ /^loginwindow\[/ && index($0, line) && /Old Republic Launcher/ {
      id = match($0, / app=[^ ]+/) ? substr($0, RSTART + 1, RLENGTH - 1) : $1 " " substr($2, 1, 5)
      if (!(id in t)) order[++n] = id
      t[id] = $1 " " substr($2, 1, 8)
    }
    END { for (i = 1; i <= n; i++) print t[order[i]]; exit !n }' "$BTM_OUT" || exit 1
}

# --- Upgrade from SWTOR on Mac 0.0.x (its engine: Sikarugir's CrossOver 24.0.7, with its
# libraries in $SOM/frameworks). An install over it puts this version's engine in place and
# updates the existing prefix for it (wineboot -u; the game settings, key bindings, the d9mt
# files and the Wine options in it stay), then rebuilds the Game Mode bundle, env and wrapper as
# every install does. What it replaces waits in $SOM/upgrade-backup until the install has gone
# through, and goes back if it fails: 0.0.x's engine (moved), its env, dxvk.conf, settings.conf,
# dev-defaults, Game Mode bundle and manifest (copies: what it says, settings_sets among it,
# stays what is installed), and the prefix as it was, an APFS clone (no extra disk space)
# made only while the prefix is small: it holds Wine's own files, the game settings and d9mt's
# folder, not the game, which lives in Broadsword's folder (else the prefix stays as it is; 0.0.x
# can take a prefix back from Wine 11, tested). After success the old engine and its libraries
# go.
UPGRADE_PREFIX_MAX_KB=1048576
UPGRADE_FILES="env dxvk.conf settings.conf dev-defaults gamemode install-manifest.json"
begin_upgrade() {
  local kb f
  UPGRADE=""
  [ -f "$MANIFEST" ] && [ -d "$ENG" ] && ! engine_current || return 0
  UPGRADE=1
  if [ "$(cat "$ENG/.som-source" 2>/dev/null)" = "$OLD_ENGINE_SHA256" ]; then OLD_LABEL="CrossOver 24.0.7"; else OLD_LABEL="an engine of another version"; fi
  say "Upgrading SWTOR on Mac $(json_get "$MANIFEST" version) ($OLD_LABEL) to $VERSION: the new Wine engine is $ENGINE_TITLE ($ENGINE_NAME); the prefix is updated for it"
  run rm -rf "$SOM/upgrade-backup"
  run mkdir -p "$SOM/upgrade-backup"
  for f in $UPGRADE_FILES; do
    if [ -e "$SOM/$f" ]; then run cp -c -R -P -p "$SOM/$f" "$SOM/upgrade-backup/$f"; fi
  done
  if [ -d "$SOM/prefix" ]; then
    kb=$(du -sk "$SOM/prefix" 2>/dev/null | cut -f1)
    if [ "${kb:-0}" -gt 0 ] && [ "$kb" -le "$UPGRADE_PREFIX_MAX_KB" ]; then
      say "Keeping the prefix as it is ($((kb / 1024)) MB, an APFS clone) until the upgrade has gone through"
      run cp -c -R -P -p "$SOM/prefix" "$SOM/upgrade-backup/prefix"
    else
      say "The prefix is large ($((${kb:-0} / 1024)) MB): no copy of it is kept"
    fi
  fi
}

# d9mt's three files work only as a set: the bridge in the engine and d3d9.dll in the prefix share
# structs (d9mt 6f577b3 made WMTSamplerInfo 40 bytes). An install copies the bridge before Wine
# sets up the prefix and d3d9.dll after it, so the ones it found wait in $SOM/d9mt-backup and go
# back if the install fails or is cancelled before d3d9.dll is in place (on_install_exit); after
# that the three are this version's and stay. A first install has none; over another engine
# rollback_upgrade brings the old engine back first, with the same bridge. The engine's
# d3dx9_43.dll (install_d3dx9), its DXGI trees (dxgi/dxmt with Mullion and .mullion, dxgi/gptk,
# and any external/gptk-import) and env wait there too, until the install has finished
# (D3DX9_SAVED, DXMT_SAVED): a failed or cancelled same-engine reinstall leaves the drivers and
# env it found, never a mix or a dangling library path.
D3D9_REL=prefix/drive_c/windows/system32/d3d9.dll
D9MT_FILES="engine/lib/wine/x86_64-unix/winemetal.so engine/lib/wine/x86_64-windows/winemetal.dll $D3D9_REL"
D3DX9_FILE=engine/lib/wine/x86_64-windows/d3dx9_43.dll
DXGI_BACKUP_DIRS="engine/lib/wine/dxgi/dxmt engine/lib/wine/dxgi/gptk engine/lib/external/gptk-import"
backup_d9mt() {
  local f d b="$SOM/d9mt-backup"
  run rm -rf "$b"
  for f in $D9MT_FILES $D3DX9_FILE; do
    [ -f "$SOM/$f" ] || continue
    run mkdir -p "$b/${f%/*}"
    run cp -c -p "$SOM/$f" "$b/$f"
  done
  for d in $DXGI_BACKUP_DIRS; do
    [ -d "$SOM/$d" ] || continue
    run mkdir -p "$b/${d%/*}"
    run cp -c -R -P -p "$SOM/$d" "$b/$d"
  done
  if [ -f "$SOM/$MULLION_CORE_REL" ]; then
    run mkdir -p "$b/${MULLION_CORE_REL%/*}"
    run cp -c -p "$SOM/$MULLION_CORE_REL" "$b/$MULLION_CORE_REL"
  fi
  if [ -f "$SOM/env" ]; then
    run mkdir -p "$b"
    run cp -c -p "$SOM/env" "$b/env"
  fi
  D9MT_SAVED=1 D3DX9_SAVED=1 DXMT_SAVED=1
}

# restore_d9mt: the backup goes back if this run finished it (else it only goes): d9mt's files
# while D9MT_SAVED, d3dx9_43.dll while D3DX9_SAVED, and the DXGI trees (dxmt, gptk, gptk-import),
# Mullion's system32/d3d12core.dll and env while DXMT_SAVED. It never stops the shell: it runs in
# on_install_exit, before the lock is released.
restore_d9mt() {
  local b="$SOM/d9mt-backup" f d
  for f in $D9MT_FILES $D3DX9_FILE; do
    if [ "$f" = "$D3DX9_FILE" ]; then [ -n "${D3DX9_SAVED:-}" ] || continue; else [ -n "${D9MT_SAVED:-}" ] || continue; fi
    [ -f "$b/$f" ] && [ -d "$SOM/${f%/*}" ] || continue
    if mv -f "$b/$f" "$SOM/$f"; then log "rolled back $f" || true; else log "could not roll back $f" || true; fi
  done
  if [ -n "${DXMT_SAVED:-}" ]; then
    for d in $DXGI_BACKUP_DIRS; do
      [ -d "$b/$d" ] && [ -d "$SOM/${d%/*}" ] || continue
      rm -rf "$SOM/$d.failed" || true
      if [ -e "$SOM/$d" ]; then
        if mv "$SOM/$d" "$SOM/$d.failed" && mv "$b/$d" "$SOM/$d"; then
          rm -rf "$SOM/$d.failed" || true
          log "rolled back $d" || true
        else
          if [ ! -e "$SOM/$d" ] && [ -d "$SOM/$d.failed" ]; then
            mv "$SOM/$d.failed" "$SOM/$d" || true
          fi
          log "could not roll back $d" || true
        fi
      elif mv "$b/$d" "$SOM/$d"; then
        log "rolled back $d" || true
      else
        log "could not roll back $d" || true
      fi
    done
    if [ -f "$b/$MULLION_CORE_REL" ] && [ -d "$SOM/${MULLION_CORE_REL%/*}" ]; then
      if mv -f "$b/$MULLION_CORE_REL" "$SOM/$MULLION_CORE_REL"; then log "rolled back $MULLION_CORE_REL" || true; else log "could not roll back $MULLION_CORE_REL" || true; fi
    elif [ -e "$SOM/$MULLION_CORE_REL" ]; then
      if rm -f "$SOM/$MULLION_CORE_REL"; then log "removed $MULLION_CORE_REL (rollback)" || true; else log "could not remove $MULLION_CORE_REL (rollback)" || true; fi
    fi
    if [ -f "$b/env" ]; then
      if mv -f "$b/env" "$SOM/env"; then log "rolled back env" || true; else log "could not roll back env" || true; fi
    fi
  fi
  rm -rf "$b" || true
}

# The upgrade went through: the old engine, its libraries and the copies go
finish_upgrade() {
  if [ -d "$SOM/upgrade-backup" ]; then
    run rm -rf "$SOM/upgrade-backup"
    [ -z "${UPGRADE:-}" ] || say "Removed the previous Wine engine (${OLD_LABEL:-CrossOver 24.0.7})"
  fi
  if [ -d "$SOM/frameworks" ]; then run rm -rf "$SOM/frameworks"; say "Removed the previous engine's libraries"; fi
}

# The upgrade failed: 0.0.x's install as it was (the new engine has gone already, CREATED)
rollback_upgrade() {
  local b="$SOM/upgrade-backup" f
  # (failed before the old engine moved: nothing of the install was changed yet)
  [ -d "$b/engine" ] || { rm -rf "$b"; return 0; }
  rm -rf "$SOM/engine" && mv "$b/engine" "$SOM/engine" && log "rolled back the engine"
  if [ -d "$b/prefix" ]; then rm -rf "$SOM/prefix" && mv "$b/prefix" "$SOM/prefix" && log "rolled back the prefix"; fi
  for f in $UPGRADE_FILES; do
    rm -rf "${SOM:?}/$f"
    if [ -e "$b/$f" ]; then mv "$b/$f" "$SOM/$f" && log "rolled back $f"; fi
  done
  rm -rf "$b"
}

on_install_exit() {
  local st=$?
  trap '' TERM INT HUP   # a second Cancel doesn't cut the rollback short
  log_unexpected install "$st"
  finish_hook
  if [ $st -ne 0 ] && [ -z "$DRY$HOOK_COMMITTED" ]; then
    if [ -n "${FETCH_PID:-}" ]; then kill "$FETCH_PID" 2>/dev/null || true; fi
    stop_wine >/dev/null 2>&1 || true
    # all or nothing: what this run created goes again (a previous install stays)
    local c
    [ -n "${FIRST_INSTALL:-}" ] && CREATED="engine prefix gamemode dxvk.conf env settings.conf dev-defaults"
    for c in $CREATED; do
      if [ -e "$SOM/$c" ]; then rm -rf "${SOM:?}/$c"; log "removed $c (install failed)"; fi
    done
    [ -z "${UPGRADE:-}" ] || rollback_upgrade
    restore_d9mt
    rm -rf "$ENG.new" "$SOM/prefix.new" "$SOM/gamemode/.new.$$" 2>/dev/null || true
    log "install failed (status $st)"
  fi
  rmdir "$SOM/.lock" 2>/dev/null || true
}

lock() {
  [ -n "$DRY" ] && return
  mkdir -p "$SOM" "$LOGS"
  mkdir "$SOM/.lock" 2>/dev/null || die "Another SWTOR on Mac install or uninstall is running."
}

# A release's install over a development build's: what only development builds read goes,
# once the install has gone through (d9mt-ab.sh's switches, which a release's env never reads,
# and the caches of its cold= runs). Development builds keep both.
remove_dev_leftovers() {
  [ "$CHANNEL" = release ] || return 0
  if [ -e "$SOM/d9mt-ab.env" ]; then
    run rm -f "$SOM/d9mt-ab.env"
    say "Removed a development build's d9mt A/B switches (d9mt-ab.env)"
  fi
  if [ -e "$CACHE/d9mt-ab" ]; then
    run rm -rf "$CACHE/d9mt-ab"
    say "Removed a development build's d9mt test caches ($CACHE/d9mt-ab)"
  fi
}

# som.sh fetch-engine: download and verify the Wine engine into the cache, where an install
# takes it from (tests; also to fetch it ahead). In a sandbox SWTOR_ON_MAC_ENGINE_URL and
# SWTOR_ON_MAC_ENGINE_API_URL may name another server for the same file (scripts/
# test-sandbox.sh's download tests).
cmd_fetch_engine() {
  local url="$ENGINE_URL" api="$ENGINE_API_URL"
  if [ -n "$ROOT" ]; then url="${SWTOR_ON_MAC_ENGINE_URL:-$ENGINE_URL}"; api="${SWTOR_ON_MAC_ENGINE_API_URL:-$ENGINE_API_URL}"; fi
  if [ -z "$DRY" ]; then mkdir -p "$LOGS"; LOGFILE="$LOGS/install.log"; fi
  watch_errors
  trap 'log_unexpected fetch-engine "$?"; [ -z "${FETCH_PID:-}" ] || kill "$FETCH_PID" 2>/dev/null || true' EXIT
  log "---- fetch-engine $url"
  fetch "$url" "$ENGINE_SHA256" "$ENGINE_SIZE" "Wine engine" "$api"
  echo "@done $FETCHED"
}

# DirectX 12's Mullion (bundled in Resources/mullion) as the settings want it. Without Mullion in
# place the game starts as swtor.exe (write_env), so a failed install or check is a warning, not
# a failed install.
try_mullion() {
  local w
  w=$(mullion_wanted)
  if ! ( install_mullion "$w" ) | awk '{ sub(/^@error /, "@warn "); print; fflush() }'; then
    [ "$w" != on ] || warn "$MULLION_TITLE is not installed, so DirectX 12 starts the game as swtor.exe (DirectX 9). Reinstall to try again."
  fi
}

cmd_install() {
  CREATED="" NEW_PREFIX="" WRAPPER_STATE="" FIRST_INSTALL="" SETTINGS_USER="" UPGRADE="" D9MT_SAVED="" D3DX9_SAVED="" DXMT_SAVED=""
  [ -f "$MANIFEST" ] || FIRST_INSTALL=1
  if [ -z "$DRY" ]; then mkdir -p "$LOGS"; LOGFILE="$LOGS/install.log"; fi
  watch_errors
  trap 'log_unexpected install "$?"' EXIT
  log "---- install $VERSION (d9mt $D9MT_VERSION, engine $ENGINE_ID $ENGINE_NAME) root=${ROOT:-/} dry=${DRY:-0} force=${FORCE:-0}"
  phase 1
  step "Checking your Mac"
  preflight
  check_wrapper install
  local avail
  avail=$(df -k "$H" | awk 'NR == 2 { print $4 }')
  [ "${avail:-0}" -gt 2000000 ] || die "Not enough free disk space (SWTOR on Mac needs about 2 GB)."
  lock
  # (read again with the lock, before the exit trap that removes what a first install made)
  load_settings || { [ -n "$DRY" ] || rmdir "$SOM/.lock" 2>/dev/null || true; die "$SETTINGS_ERROR"; }
  trap on_install_exit EXIT
  trap 'exit 143' TERM INT HUP   # Cancel in the app: roll back through the EXIT trap
  # an older version's launchd job: stopped before anything changes (dies if it can't be)
  unload_agent
  [ -n "$DRY" ] || mkdir -p "$SOM"
  step "Wine engine"
  backup_d9mt
  begin_upgrade
  install_engine
  phase 2
  step "Wine prefix and d9mt"
  install_prefix
  # (after install_prefix, so prefix/drive_c/windows/system32 exists on a fresh install too:
  # d3d12core.dll goes there because Wine's compatdb dxgi=dxmt tree does not route it)
  try_mullion
  step "Settings"
  dev_defaults
  write_env
  write_dxvk_conf
  phase 4
  step "Game Mode"
  install_gamemode
  step "Hooking into the official launcher"
  install_wrapper
  write_manifest
  retire_old_gamemode
  finish_upgrade
  # an older version's launcher-update guard (a launchd job, unloaded at the start): nothing of
  # SWTOR on Mac runs while the app is closed any more (the app checks the hook when it opens)
  remove_agent_files
  [ -n "$DRY" ] || rm -rf "$CACHE/downloads"
  remove_dev_leftovers
  D3DX9_SAVED="" DXMT_SAVED=""   # (done: a later exit rolls back nothing of these)
  if [ -d "$SOM/d9mt-backup" ]; then run rm -rf "$SOM/d9mt-backup" || true; fi
  log "install complete"
  echo "@done SWTOR on Mac $VERSION is installed. Press Play SWTOR, or start SWTOR from the official app as usual."
}

cmd_uninstall() {
  WRAPPER_STATE=""
  if [ -z "$DRY" ]; then mkdir -p "$LOGS"; LOGFILE="$LOGS/install.log"; fi
  log "---- uninstall $VERSION root=${ROOT:-/} dry=${DRY:-0} force=${FORCE:-0}"
  phase 1
  step "Checking your Mac"
  local bin="$BS_WINE/bin" real="$BS_WINE/bin-real" b h want got left c
  check_not_running
  WRAPPER_STATE=$(wrapper_state)
  case "$WRAPPER_STATE" in
    personal|foreign)
      [ -n "$FORCE" ] || die "Broadsword's Wine folder has a Wine wrapper that is not SWTOR on Mac's ($WRAPPER_STATE). SWTOR on Mac leaves it alone unless you confirm."
      backup_foreign uninstall ;;
    replaced)
      # (our own wrapper not filled in for this install, see wrapper_state_of: ours to repair)
      [ -f "$MANIFEST" ] || [ -n "$FORCE" ] || grep -q SWTOR_ON_MAC_WRAPPER "$BS_WINE/bin/wine64-preloader" 2>/dev/null ||
        die "Broadsword's Wine folder has leftovers of a Wine wrapper that is not SWTOR on Mac's ($BS_WINE/bin-real). SWTOR on Mac leaves them alone unless you confirm." ;;
  esac
  lock
  # (the folder itself goes too once empty; a backup of another wrapper stays in it)
  trap 'rmdir "$SOM/.lock" "$SOM" 2>/dev/null || true' EXIT

  # an older version's launchd job: stopped before anything changes (dies if it can't be)
  unload_agent
  step "Restoring the official launcher's Wine"
  remove_agent_files
  if [ -d "$real" ]; then
    for b in $PRELOADERS; do
      [ -e "$real/$b" ] || continue
      if is_macho "$bin/$b"; then
        # a launcher update already put a (newer) real preloader back; the old copy goes
        run rm -f "$real/$b"
      else
        is_macho "$real/$b" || die "bin-real/$b is not a Wine preloader; leaving everything as it is."
        run mv -f "$real/$b" "$bin/$b"
      fi
    done
    for h in $HELPERS; do
      if [ -e "$real/$h" ]; then run rm -f "$real/$h"; fi
    done
    if [ -z "$DRY" ]; then
      left=$(ls -A "$real" 2>/dev/null || true)
      if [ -z "$left" ]; then rmdir "$real"; log "+ rmdir $real"
      else warn "Left alone in $real (not SWTOR on Mac's): $(echo "$left" | tr '\n' ' ')"; fi
    else
      echo "[dry-run] rmdir $real (if empty)"
    fi
  else
    say "Nothing to restore in Broadsword's Wine folder"
  fi

  phase 2
  step "Game settings"
  [ -n "$DRY" ] || stop_wine
  restore_game_settings

  phase 3
  step "Removing SWTOR on Mac's files"
  remove_gamemode_link
  for c in $APP_FILES engine.new frameworks.new prefix.new agent.new; do
    if [ -e "$SOM/$c" ]; then run rm -rf "${SOM:?}/$c"; fi
  done
  if [ -d "$CACHE" ]; then run rm -rf "$CACHE"; fi

  step "Checking"
  if [ -z "$DRY" ]; then
    for b in $PRELOADERS; do
      is_macho "$bin/$b" || die "$bin/$b is not Broadsword's preloader after uninstall."
      want=$([ -f "$MANIFEST" ] && json_get "$MANIFEST" "original_preloaders_sha256.$b" || true)
      got=$(sha256 "$bin/$b")
      if [ -n "$want" ] && [ "$want" != "$got" ]; then
        warn "$b differs from the one recorded at install (the official launcher may have updated it since)"
      else
        log "$b ok ($got)"
      fi
    done
    [ ! -d "$real" ] || warn "$real is still there (see above)"
  fi
  if [ -f "$MANIFEST" ]; then run rm -f "$MANIFEST"; fi
  log "uninstall complete"
  echo "@done SWTOR on Mac is removed. The official SWTOR app runs as it came from Broadsword. Logs stay in $LOGS."
}

# som.sh fit-window <screen>...: Play SWTOR, right before it opens the launcher (release and
# development builds). Each <screen> is 8 (legacy) or 10 numbers in Wine's points (main screen
# first): x,y,w,h,fx,fy,fw,fh[,safeTop,visTop]. DirectX 12 (dx12 on and dx12fit on): fits
# client_settings_DX12.ini WindowX/Y/Width/Height (and DX12_RenderWidth/Height when present and
# not lowered by the player) to the target screen's visible client area. DirectX 9 (dx12 off):
# syncs client_settings.ini Fullscreen (Windowed) (FullScreen=true and D3DFullScreen=false)
# Width/Height/WindowX/WindowY to the target screen's effective fullscreen rect (trimmed below
# the notch when nativefs=on, matching winemac-native-fullscreen.patch), but only a size that is
# a full-screen one of an attached screen (Retina on or off, with or without the notch, SWTOR's
# 16:10 snap there), the last one fitted ($SOM/fit-<kind>: "<width> <lowest height> <highest
# height>"), or larger than the screen; a smaller one of the player's own stays. One-time backup
# in backup/<ini>, atomic put, one numbers-only line in rehook.log, always status 0.
cmd_fit_window() {
  local rc=0
  if [ -z "$DRY" ]; then mkdir -p "$LOGS"; LOGFILE="$LOGS/rehook.log"; fi
  [ -f "$MANIFEST" ] || { echo "@done not installed"; return 0; }
  # (under the lock, as a settings change: one fit at a time, none while an install, uninstall
  # or settings change runs; the settings read again with it)
  if [ -z "$DRY" ]; then
    # (the lock this run takes is released once, by the EXIT trap, however the run ends; while it
    # takes it, a signal is held until the run knows whether the lock is its own, then ends it.
    # mkdir and rmdir themselves ignore the signals, a whole process group's included: a mkdir
    # that made the lock always says so, and the release always happens)
    FIT_LOCKED="" FIT_SIG=""
    trap 'trap "" TERM INT HUP; [ -z "$FIT_LOCKED" ] || rmdir "$SOM/.lock" 2>/dev/null || true' EXIT
    trap 'FIT_SIG=1' TERM INT HUP
    ( trap '' TERM INT HUP; exec mkdir "$SOM/.lock" ) 2>/dev/null && FIT_LOCKED=1
    # (SWTOR_ON_MAC_TEST_FIT: in a sandbox, a test's command run right here, the lock just taken)
    if [ -n "$ROOT" ] && [ -n "${SWTOR_ON_MAC_TEST_FIT:-}" ]; then eval "$SWTOR_ON_MAC_TEST_FIT"; fi
    trap 'exit 2' TERM INT HUP
    [ -z "$FIT_SIG" ] || exit 2
    [ -n "$FIT_LOCKED" ] || { log "fit-window: an install, uninstall or settings change is running; left alone"; echo "@notice busy"; return 0; }
  fi
  ( load_settings || exit 3; fit_window "$@" ) || rc=$?
  if [ "$rc" = 3 ]; then log "fit-window: settings.conf can't be read; left alone"; echo "@done not read"; fi
  return 0
}
# fit_window <screen>...: cmd_fit_window's work, with the lock held. The helpers' own log lines
# (paths, which hold the user's name) go nowhere; the one line it logs has numbers only.
fit_window() {
  local kind ini_name ini bak s=1 nfs=0 nonl="" tmp note rc=0 mode cached="" state last="" fit sysreg="$SOM/prefix/system.reg"
  if dx12_on; then
    if [ "$(setting dx12fit)" != on ]; then echo "@done off"; return 0; fi
    kind=dx12
    ini_name=client_settings_DX12.ini
  else
    kind=dx9
    ini_name=client_settings.ini
    [ "$(setting nativefs)" != on ] || nfs=1
  fi
  ini="$SOM/prefix/drive_c/users/crossover/$GAME_SETTINGS_REL/$ini_name"
  bak="$SOM/backup/$ini_name"
  if [ ! -f "$ini" ]; then log "fit-window: no $ini_name yet"; echo "@done no file"; return 0; fi
  state="$SOM/fit-$kind"
  if [ -f "$state" ]; then last=$(head -n 1 "$state" 2>/dev/null) || last=""; fi
  [ "$(setting retina)" != on ] || s=2
  [ -z "$(tail -c 1 "$ini" 2>/dev/null)" ] || nonl=1
  if [ "$nfs" = 1 ] && [ -f "$sysreg" ]; then
    cached=$(LC_ALL=C awk '
      function hex(h,    i, d, n) {
        h = tolower(h); n = 0
        for (i = 1; i <= length(h); i++) {
          d = index("0123456789abcdef", substr(h, i, 1))
          if (!d) return -1
          n = n * 16 + (d - 1)
        }
        return length(h) ? n : -1
      }
      { sub(/\r$/, "") }
      /^\[/ {
        l = tolower($0)
        inkey = (l == "[software\\\\wine\\\\mac driver\\\\nativefullscreennotchinsets]" ||
                 index(l, "[software\\\\wine\\\\mac driver\\\\nativefullscreennotchinsets] ") == 1)
        next
      }
      inkey {
        l = tolower($0)
        if (l ~ /^"[^"]+"=dword:[0-9a-f]+$/) {
          k = substr(l, 2, index(l, "\"=") - 2)
          v = hex(substr(l, index(l, "=dword:") + 7))
          if (v < 0) next
          if (k == "insetcount") count = v
          else if (k ~ /^insetw[0-9]+$/) w[substr(k, 7) + 0] = v
          else if (k ~ /^inseth[0-9]+$/) h[substr(k, 7) + 0] = v
          else if (k ~ /^insettophalf[0-9]+$/) th[substr(k, 13) + 0] = v
        }
      }
      END {
        if (count > 16) count = 16
        for (i = 0; i < count; i++)
          if ((i in w) && (i in h) && (i in th) && w[i] > 0 && h[i] > 0 && th[i] > 0)
            out = out (out ? " " : "") w[i] "," h[i] "," th[i]
        print out
      }' "$sysreg" 2>/dev/null) || cached=""
  fi
  tmp=$(mktemp "${TMPDIR:-/tmp}/som-fit.XXXXXX") || { echo "@done not written"; return 0; }
  note=$(LC_ALL=C awk -v kind="$kind" -v s="$s" -v nfs="$nfs" -v cached="$cached" -v nonl="$nonl" -v lastfit="$last" -v out="$tmp" -v screens="$*" '
    function num(v) { return v ~ /^-?[0-9]+(\.[0-9]+)?$/ }
    function pxs(v, sc) { v *= sc; return v < 0 ? -int(-v + 0.5) : int(v + 0.5) }
    function px(v) { return pxs(v, s) }
    function match_rect(x, y, w, h, sc) {
      return old["WindowX"] == pxs(x, sc) && old["WindowY"] == pxs(y, sc) &&
             old["Width"] == pxs(w, sc) && old["Height"] == pxs(h, sc)
    }
    function in_size(w, h, fw, lo, hi) { return w == fw && h >= lo && h <= hi }
    function is_full(w, h, sc,    i) {
      for (i = 1; i <= n; i++)
        if (in_size(w, h, pxs(scr[i, 3], sc), pxs(low[i], sc), pxs(scr[i, 4], sc))) return 1
      return 0
    }
    function is_area(w, h,    i) {
      for (i = 1; i <= n; i++) if (w == px(scr[i, 7]) && h == px(scr[i, 8])) return 1
      return 0
    }
    function was_fitted(w, h,    f) {
      return split(lastfit, f, " ") == 3 && num(f[1]) && num(f[2]) && num(f[3]) &&
             in_size(w, h, f[1] + 0, f[2] + 0, f[3] + 0)
    }
    function body(l) { sub(/\r$/, "", l); return l }
    function key(l) { l = body(l); sub(/^[ \t]+/, "", l); sub(/[ \t]*=.*/, "", l); return l }
    function val(l) { l = body(l); sub(/^[^=]*=[ \t]*/, "", l); sub(/[ \t]+$/, "", l); return l }
    function notch_inset(safe_top, vis_top, w, h,    k, c, top) {
      if (!nfs || safe_top <= 0) return 0
      k = int(w + 0.5) "," int(h + 0.5)
      if (k in cinset) {
        c = cinset[k]
        if (c >= safe_top - 0.5 && c <= safe_top + 8)
          return (c > 0 && c < h) ? c : 0
      }
      top = (vis_top >= safe_top && vis_top <= safe_top + 8) ? vis_top : safe_top
      return (top > 0 && top < h) ? top : 0
    }
    { line[++nl] = $0 }
    END {
      nc = split(cached, carg, " ")
      for (i = 1; i <= nc; i++) {
        if (split(carg[i], cf, ",") == 3 && num(cf[1]) && num(cf[2]) && num(cf[3]))
          cinset[cf[1] "," cf[2]] = (cf[3] + 0) / 2
      }
      ns = split(screens, arg, " ")
      for (i = 1; i <= ns; i++) {
        nf = split(arg[i], f, ",")
        if (nf != 8 && nf != 10) continue
        ok = 1; for (j = 1; j <= nf; j++) if (!num(f[j])) ok = 0
        if (!ok || f[3] + 0 <= 0 || f[4] + 0 <= 0) continue
        n++
        for (j = 1; j <= 8; j++) scr[n, j] = f[j] + 0
        scr[n, 9] = (nf == 10) ? f[9] + 0 : 0
        scr[n, 10] = (nf == 10) ? f[10] + 0 : 0
      }
      for (i = 1; i <= nl; i++) {
        b = body(line[i])
        if (b ~ /^[ \t]*\[/) { in_r = (tolower(b) ~ /^[ \t]*\[renderer\][ \t]*$/); if (in_r) { found = 1; hdr = i } }
        if (in_r) last = i
        if (in_r && index(b, "=")) {
          k = key(line[i]); kl = tolower(k); v = val(line[i])
          if (kl == "fullscreen") fs_val = tolower(v)
          else if (kl == "d3dfullscreen") d3dfs_val = tolower(v)
          canon = ""
          if (kl == "windowx") canon = "WindowX"
          else if (kl == "windowy") canon = "WindowY"
          else if (kl == "width") canon = "Width"
          else if (kl == "height") canon = "Height"
          else if (kind == "dx12" && kl == "dx12_renderwidth") canon = "DX12_RenderWidth"
          else if (kind == "dx12" && kl == "dx12_renderheight") canon = "DX12_RenderHeight"
          if (canon != "") {
            at[i] = canon; seen[canon] = 1
            if (num(v)) old[canon] = v + 0
            else delete old[canon]
          }
        }
      }
      if (!found) exit 4
      if (kind == "dx9" && (fs_val != "true" || d3dfs_val != "false")) exit 6
      if (!n) exit 5
      for (i = 1; i <= n; i++) notch[i] = notch_inset(scr[i, 9], scr[i, 10], scr[i, 3], scr[i, 4])
      for (i = 1; i <= n; i++) {
        ex[i] = scr[i, 1]
        ey[i] = scr[i, 2] - notch[1] + notch[i]
        ew[i] = scr[i, 3]
        eh[i] = scr[i, 4] - notch[i]
        low[i] = scr[i, 4]
        if (scr[i, 9] > 0) {
          low[i] -= scr[i, 9] + 8
          if (scr[i, 3] * 0.625 < low[i]) low[i] = scr[i, 3] * 0.625
        }
      }
      os = (s == 2) ? 1 : 2
      pick = 1; matched = 0
      if (("WindowX" in old) && ("WindowY" in old) && ("Width" in old) && ("Height" in old)) {
        for (i = n; i >= 1; i--) {
          if (kind == "dx12") {
            if (match_rect(scr[i, 5], scr[i, 6], scr[i, 7], scr[i, 8], s)) { pick = i; matched = 1 }
          } else {
            if (match_rect(ex[i], ey[i], ew[i], eh[i], s)) { pick = i; matched = 1 }
          }
        }
        if (!matched) {
          for (i = n; i >= 1; i--) {
            if (kind == "dx12") {
              if (match_rect(scr[i, 5], scr[i, 6], scr[i, 7], scr[i, 8], os)) { pick = i; matched = 1 }
            } else if (match_rect(ex[i], ey[i], ew[i], eh[i], os) ||
                       match_rect(scr[i, 1], scr[i, 2], scr[i, 3], scr[i, 4], os)) {
              pick = i; matched = 1
            }
          }
        }
        if (!matched) {
          cx = old["WindowX"] + old["Width"] / 2; cy = old["WindowY"] + old["Height"] / 2
          for (i = n; i >= 1; i--)
            if (cx >= px(ex[i]) && cx < px(ex[i]) + px(ew[i]) && cy >= px(ey[i]) && cy < px(ey[i]) + px(eh[i])) pick = i
        }
      }
      if (kind == "dx12") {
        new["WindowX"] = px(scr[pick, 5]); new["WindowY"] = px(scr[pick, 6])
        new["Width"] = px(scr[pick, 7]); new["Height"] = px(scr[pick, 8])
        fitted = new["Width"] " " new["Height"] " " new["Height"]
        if (("DX12_RenderWidth" in old) && ("DX12_RenderHeight" in old)) {
          rw = old["DX12_RenderWidth"]; rh = old["DX12_RenderHeight"]
          own = !(("Width" in old) && ("Height" in old) && rw == old["Width"] && rh == old["Height"]) &&
                rw > 0 && rh > 0 && rw <= new["Width"] && rh <= new["Height"] &&
                !is_full(rw, rh, s) && !is_area(rw, rh) && !was_fitted(rw, rh)
        }
        if (own) kept = ", kept custom render " rw "x" rh
        else {
          if ("DX12_RenderWidth" in seen) new["DX12_RenderWidth"] = new["Width"]
          if ("DX12_RenderHeight" in seen) new["DX12_RenderHeight"] = new["Height"]
        }
      } else {
        new["WindowX"] = px(ex[pick]); new["WindowY"] = px(ey[pick])
        new["Width"] = px(ew[pick]); new["Height"] = px(eh[pick])
        fitted = new["Width"] " " px(low[pick]) " " px(scr[pick, 4])
        if (("Width" in old) && ("Height" in old)) {
          w = old["Width"]; h = old["Height"]
          if (w > 0 && h > 0 && w <= new["Width"] && h <= new["Height"] &&
              !is_full(w, h, s) && !is_full(w, h, os) && !was_fitted(w, h)) {
            print "dx9 kept custom size " w "x" h " on screen " pick " of " n; exit 7
          }
        }
      }
      same = 1
      for (k in new) if (!(k in seen) || !(k in old) || old[k] != new[k]) same = 0
      for (i in at) if ((at[i] in new) && val(line[i]) != new[at[i]] "") same = 0
      was = sprintf("%s,%s %sx%s", ("WindowX" in old) ? old["WindowX"] : "?", ("WindowY" in old) ? old["WindowY"] : "?",
        ("Width" in old) ? old["Width"] : "?", ("Height" in old) ? old["Height"] : "?")
      now = sprintf("screen %d of %d: %d,%d %dx%d", pick, n, new["WindowX"], new["WindowY"], new["Width"], new["Height"])
      tag = (kind == "dx9") ? "dx9 " : ""
      if (same) { print tag "fitted already (" now ")" kept; print fitted; exit 3 }
      eol = (line[hdr] ~ /\r$/) ? "\r" : ""
      for (i = 1; i <= nl; i++) {
        l = line[i]
        if ((i in at) && (at[i] in new)) { p = body(l); sub(/=.*/, "=", p); l = p " " new[at[i]] ((l ~ /\r$/) ? "\r" : "") }
        add = ""
        if (i == last)
          for (j = 1; j <= 4; j++) {
            k = (j == 1 ? "WindowX" : j == 2 ? "WindowY" : j == 3 ? "Width" : "Height")
            if (!(k in seen)) add = add k " = " new[k] eol "\n"
          }
        # (the missing keys after the last line of the section; when that line ends the file
        # without a line end, before it, which keeps it, or after it if it is the header, the
        # last key then without a line end)
        if (i == nl && nonl) {
          if (i == hdr && add != "") { sub(/\n$/, "", add); printf "%s\n%s", l, add > out }
          else printf "%s%s", add, l > out
          continue
        }
        printf "%s\n%s", l, add > out
      }
      print tag "fitted to " now " (was " was ")" kept; print fitted
    }' "$ini" 2>/dev/null) || rc=$?
  fit=${note##*$'\n'} note=${note%%$'\n'*}
  case $rc in
    0)
      mode=$(stat -c %a "$ini" 2>/dev/null || stat -f %Lp "$ini" 2>/dev/null)
      # (a copy of the game's own file first, once, in the app's folder, with its mode; then the
      # new file in its place in one step, with the mode it had; put's per-attempt file beside it
      # removed if that failed)
      if [ -n "$mode" ] && [ -s "$tmp" ] &&
         ( LOGFILE=/dev/null; [ -e "$bak" ] || { run mkdir -p "$SOM/backup" && copy_atomic "$ini" "$bak" "$mode"; } ) &&
         ( LOGFILE=/dev/null; put "$ini" "$mode" <"$tmp" ); then
        log "fit-window: $note"; echo "@done fitted"
      else
        rm -f "$ini.new.$$" "$bak.new.$$"; fit=""
        log "fit-window: $ini_name could not be written"; echo "@done not written"
      fi ;;
    3) log "fit-window: $note"; echo "@done fitted already" ;;
    4) log "fit-window: no [Renderer] section in $ini_name"; echo "@done no section" ;;
    7) log "fit-window: $note"; echo "@done kept custom size" ;;
    5) log "fit-window: no screen given"; echo "@done no screen" ;;
    6) log "fit-window: $ini_name not in Fullscreen (Windowed) mode; left alone"; echo "@done not fullscreen" ;;
    *) log "fit-window: $ini_name could not be read"; echo "@done not read" ;;
  esac
  case $rc in
    0|3)
      if [ -n "$fit" ] && [ "$fit" != "$last" ]; then
        ( LOGFILE=/dev/null; printf '%s\n' "$fit" | put "$state" 600 ) || rm -f "$state.new.$$"
      fi ;;
  esac
  rm -f "$tmp"
  return 0
}

# A settings.conf that is there but can't be read: every command refuses before it changes or
# guesses anything from it, so nothing writes defaults over it. Status says so first (its other
# lines don't read settings.conf), and the window shows it in place of Play.
SETTINGS_UNREAD=""
if ! load_settings; then
  SETTINGS_UNREAD=1
  if [ "${1:-}" = status ]; then echo "settings_error=$SETTINGS_ERROR"; else echo "@error $SETTINGS_ERROR"; exit 1; fi
fi

case "${1:-}" in
  status) status ;;
  install) cmd_install ;;
  uninstall) cmd_uninstall ;;
  settings) settings ;;
  set) shift; cmd_set "$@" ;;
  rehook) cmd_rehook ;;
  end-leftovers) cmd_end_leftovers ;;
  fetch-engine) cmd_fetch_engine ;;
  btm-check) cmd_btm_check "${2:-}" ;;
  dx12-gptk) cmd_dx12_gptk "${2:-}" ;;
  fit-window) shift; cmd_fit_window "$@" ;;
  *) sed -n '2,/^# Environment/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 2 ;;
esac
