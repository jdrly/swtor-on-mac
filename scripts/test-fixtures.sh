#!/bin/bash
# Fixture checks without the official SWTOR app or Wine: the app's packaged scripts on planted
# inputs, in a root of their own with an empty home and an empty sandbox (SWTOR_ON_MAC_ROOT), no
# official app and no engine. The groups are in scripts/fixtures/<group>.sh; scripts/test-sandbox.sh
# runs the same groups in its sections, with no copy of their checks.
#
#   scripts/test-fixtures.sh [--jobs N] [--portable|--macos] [path/to/SWTOR on Mac.app] [group...]
#
# --portable: the groups that give the same results on Linux (FX_GROUPS_PORTABLE); there the app may
# be build.sh's --stage-only tree, and scripts/shims stands in for macOS's plutil, stat -f and cp -c.
# --macos: the rest. A group has to be in one of the lists, or nothing runs. Not on macOS, the
# groups of the other list are left out of any run and named: NOT RUN (macOS only).
# --jobs N (default 1: one after another in this shell) runs up to N groups at a time, each in a
# shell, a folder, an empty home and an empty sandbox of its own; their output comes in the order
# of the groups, and a group that stops before its end is a FAIL.
#
# Groups (default: all): session-report (the suite's section 6f: the packaged session-report.sh on
# a sample log); session-report-dx12 (session-report.sh on a DirectX 12 session: a copy of my
# Mullion fork's sample log, its present thread's lines, D3DMetal, d9mt's GPU lines, different
# renderers side by side; only here); field-kit (what a before/after field test reads: session-report.sh's
# measurement, interval, missing percentiles and A/B/A, the wrapper's lines at a game start,
# Collect Logs' comparison of the kept starts and the game's graphics settings, the display limit
# and memory (stand-ins, and this Mac's sysctl); only here); job-sandbox (the suite's end under a job runner, on planted sandboxes, with copies
# that fail; only here, so the suite's counts stay); orphan-as (the suite's orphan_as: argv[0]
# rewritten, and never on the rewriting shell's command line; only here, too); is-launcher (the
# suite's section 2b call by executable isn't the running launcher to a process scan); eval-exit
# (no check's eval string calls exit outside a subshell, the suite's section 14a; and its "app
# files gone" checks on a planted file count a FAIL and go on); bridge (the suite's section 14d:
# sections 15 and 16 accept a changed d9mt bridge only with the pin, as this app's);
# system-reports (Collect Logs' extracts of macOS's own reports, issue #90, on planted made-up
# ones; only here: the real /Library/Logs/DiagnosticReports is never read); d9mt-pin
# (scripts/check-d9mt-pin.sh on planted trees with a stand-in gh: a pin passes only on d9mt's
# main with a green Checks run, and no answer from GitHub is "no verdict", never a pass or a
# fail; only here); mullion-pin (scripts/check-mullion-pin.sh the same way: the Mullion pin
# passes only on the fork's swtor-on-mac with its pinned asset and a green push run of its SWTOR
# workflow; only here); air-codegen (scripts/air-codegen-guard.sh on planted air-codegen-id.txt
# files, and through scripts/build-d9mt.sh --check-air-codegen with the id that script records:
# the d9mt build passes only on the recorded AIR codegen id or a lineage of this release; only
# here); d9mt-ab (development builds' scripts/d9mt-ab.sh on a planted install: the
# air-legacy switch gives the game D9MT_AIR_LEGACY=1 with a shader cache and pipeline archives of
# its own, kept from start to start, and Mullion's switches their variables; only here,
# the suite's section 4d checks the other switches); dx12 (DirectX 12, development builds: what som.sh writes into env and the prefix's
# user.reg as a development and as a release build, and the wrapper's swtor_RC2.exe start on a
# planted install with a stand-in engine; also the suite's section 17); dx12-app (what the compiled
# app's Play does with a development build's DirectX 12 install before Update, and Play.swift's
# windowFit (needs swiftc); also the suite's section 17); dx12-mullion
# (development builds' Mullion for DirectX 12, som.sh set on a planted
# install with the engine's real dxmt tree, downloaded once into .cache, and stand-ins of my
# fork's archives: installed, named in env from its VERSION, the engine's files kept and put
# back, d9mt's bridge untouched, v0.5-alpha.3's tree switched to the fork's build, a wrong
# download, a VERSION of another commit or another engine's tree refused, env without
# DirectX 12 while Mullion isn't in place, swtor_RC2.exe's NativeFullscreen following
# Native fullscreen, with a control that fails; also the suite's section 17b); dx12-gptk
# (development builds' som.sh dx12-gptk: D3DMetal from made-up Game Porting Toolkit images into a planted engine, the wrong ones
# refused, and gptk_restore; also the suite's section 17c); nativefs (Native fullscreen: som.sh set nativefs as a dry run on a planted install,
# the app's Mac driver even with the other driver settings off, with a control that fails; the
# wrapper's nativefs channel and lines; the session report's block on made-up logs; the Mac
# driver's decision with scripts/test-nativefs-decide.sh and the ntdll and mouse patches' waits with
# scripts/test-wine-waits.sh (both need clang); Settings' Game pane shows
# the toggle in every build, a source check with a control; only here, the suite's
# sections 4b and 6b check the real install and wrapper); flushcap (Settings' Fewer GPU Batches is
# gone: on a planted install whose settings.conf has flushcap=on, som.sh settings doesn't list it,
# set flushcap is refused, another setting's change drops it from settings.conf and the env, and
# the wrapper sets no D9MT_FLUSH_CAP; only here); release-receipt (scripts/release-receipt.sh
# on a planted git repository and planted release files: one changed input at a time, another tree,
# a changed working tree, the version, the channel, the notes, the feed, one byte of the DMG, makes
# verify fail before a stand-in gh's upload; a squash merge's equal tree and a notes-only commit
# pass; the downloaded assets are compared; the app's VERSIONS names its source tree; only here);
# app-icon (the Game Mode bundle's icon and name, the hook check's repair of a bundle without them,
# SWTOR_APP_ICON and SWTOR_APP_NAME at a game start only, the Mac driver's part with scripts/test-app-icon.sh;
# only here); version-table (the release and development versions in order through build.sh's bundle_version,
# the packaged wrapper's update check and the app's Installer.isNewer (needs swiftc), with a wrong
# mapping that must fail; only here); exception-ports (the packaged hold-launcher starts its
# programs without the exception ports it inherited, so Rosetta can't forward a hardware exception
# to a dead one; an x86_64 probe faults behind a dead port, with a control that fails; needs clang,
# lipo and Rosetta, skipped without them; only here); pe-arch (scripts/check-pe-arch.sh on the
# packaged app's Windows binaries, and on made-up PE files of the wrong architecture, which must
# fail; only here); content-sync (som.sh install on a planted Wine folder, then installed binaries
# with other bytes under the same version: status says update_needed=yes, rehook and Reinstall put
# the app's back, with a version-only control that misses it; only here); stage (build.sh
# --stage-only gives the built app's files, so the Linux runs test what ships; only here); self (this
# script's own promises, each on a run of its own: a wrong session report fails the checks, also
# with --jobs, where a group that stops early fails the run too, a check that starts Wine or the
# app fails the run, a group in no list or in two stops it, the cleanup removes the root and nothing
# beside it).
# Env: FIXTURE_ROOT (default: a new folder in $TMPDIR; it must not exist yet; under a job runner
#      it must be named, outside the temporary folders), KEEP=1 (leave the root for a look; it
#      also stays when a check failed)
# wine, wine64, wineserver, wineboot, open and osascript on the PATH are stand-ins: a check that
# starts one fails the run, which names the command. A program started by its full path isn't
# caught that way; in the empty root there is no engine and no official app to start.
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="$PWD"
# ok, bad, check, piped and the job runner's rules (owned_path)
# shellcheck source=scripts/fixtures/lib.sh
. scripts/fixtures/lib.sh
# Resolve the shared host cache before HOME is redirected to the empty fixture home below.
# shellcheck source=scripts/cache-env.sh
. scripts/cache-env.sh
pass=0 fail=0
# shellcheck source=scripts/fixtures/session-report.sh
. scripts/fixtures/session-report.sh
# shellcheck source=scripts/fixtures/session-report-dx12.sh
. scripts/fixtures/session-report-dx12.sh
# shellcheck source=scripts/fixtures/job-sandbox.sh
. scripts/fixtures/job-sandbox.sh
# shellcheck source=scripts/fixtures/orphan.sh
. scripts/fixtures/orphan.sh
# shellcheck source=scripts/fixtures/launcher.sh
. scripts/fixtures/launcher.sh
# shellcheck source=scripts/fixtures/eval-exit.sh
. scripts/fixtures/eval-exit.sh
# shellcheck source=scripts/fixtures/bridge.sh
. scripts/fixtures/bridge.sh
. scripts/fixtures/fetch-errors.sh
# shellcheck source=scripts/fixtures/system-reports.sh
. scripts/fixtures/system-reports.sh
# shellcheck source=scripts/fixtures/self.sh
. scripts/fixtures/self.sh
# shellcheck source=scripts/fixtures/field-kit.sh
. scripts/fixtures/field-kit.sh
# shellcheck source=scripts/fixtures/d9mt-pin.sh
. scripts/fixtures/d9mt-pin.sh
# shellcheck source=scripts/fixtures/mullion-pin.sh
. scripts/fixtures/mullion-pin.sh
# shellcheck source=scripts/fixtures/kit-lock.sh
. scripts/fixtures/kit-lock.sh
# shellcheck source=scripts/fixtures/air-codegen.sh
. scripts/fixtures/air-codegen.sh
# shellcheck source=scripts/fixtures/d9mt-ab.sh
. scripts/fixtures/d9mt-ab.sh
# shellcheck source=scripts/fixtures/dx12.sh
. scripts/fixtures/dx12.sh
# shellcheck source=scripts/fixtures/dx12-mullion.sh
. scripts/fixtures/dx12-mullion.sh
# shellcheck source=scripts/fixtures/dx12-gptk.sh
. scripts/fixtures/dx12-gptk.sh
# shellcheck source=scripts/fixtures/nativefs.sh
. scripts/fixtures/nativefs.sh
# shellcheck source=scripts/fixtures/settings-sets.sh
. scripts/fixtures/settings-sets.sh
# shellcheck source=scripts/fixtures/flushcap.sh
. scripts/fixtures/flushcap.sh
# shellcheck source=scripts/fixtures/release-receipt.sh
. scripts/fixtures/release-receipt.sh
# shellcheck source=scripts/fixtures/version-table.sh
. scripts/fixtures/version-table.sh
# shellcheck source=scripts/fixtures/app-icon.sh
. scripts/fixtures/app-icon.sh
# shellcheck source=scripts/fixtures/exception-ports.sh
. scripts/fixtures/exception-ports.sh
# shellcheck source=scripts/fixtures/pe-arch.sh
. scripts/fixtures/pe-arch.sh
# shellcheck source=scripts/fixtures/content-sync.sh
. scripts/fixtures/content-sync.sh
# shellcheck source=scripts/fixtures/stage.sh
. scripts/fixtures/stage.sh
# shellcheck source=scripts/fixtures/backend-030.sh
. scripts/fixtures/backend-030.sh
JOBS=1 ONLY=""
while :; do
  case "${1:-}" in
    --jobs)
      JOBS=${2:-}
      case $JOBS in ''|0*|*[!0-9]*) echo "--jobs needs a number from 1, not \"$JOBS\"" >&2; exit 2 ;; esac
      shift 2 ;;
    --portable|--macos) ONLY=${1#--}; shift ;;
    *) break ;;
  esac
done
APP="dist/SWTOR on Mac.app"
if [ $# -gt 0 ] && [ -d "$1" ]; then APP=$1; shift; fi
APP="$(cd "$APP" 2>/dev/null && pwd)" || { echo "no app at $APP; run ./build.sh" >&2; exit 1; }
[ -x "$APP/Contents/Resources/session-report.sh" ] || { echo "no session-report.sh in $APP" >&2; exit 1; }
FX_ALL="backend-030 session-report session-report-dx12 field-kit job-sandbox orphan-as is-launcher eval-exit bridge fetch-errors system-reports d9mt-pin mullion-pin kit-lock air-codegen d9mt-ab nativefs app-icon flushcap release-receipt version-table exception-ports dx12 dx12-app dx12-mullion dx12-gptk settings-sets pe-arch content-sync stage self"
# Where each of them runs in Checks: its fixtures-linux job, or its macOS build job. What reads macOS
# itself (hdiutil, swiftc, Rosetta, sysctl, its plutil on its reports, its ps) or the compiled app is
# macOS only; self runs in both.
FX_GROUPS_PORTABLE="backend-030 session-report session-report-dx12 job-sandbox is-launcher eval-exit bridge fetch-errors d9mt-pin mullion-pin kit-lock air-codegen d9mt-ab nativefs app-icon flushcap release-receipt dx12 dx12-mullion settings-sets pe-arch content-sync"
FX_GROUPS_MACOS="field-kit orphan-as system-reports version-table exception-ports dx12-app dx12-gptk stage"
FX_GROUPS_BOTH="self"
split="$(printf '%s\n' $FX_GROUPS_PORTABLE $FX_GROUPS_MACOS $FX_GROUPS_BOTH | sort)"
if [ "$split" != "$(printf '%s\n' $FX_ALL | sort -u)" ]; then
  echo "each group must be in exactly one of FX_GROUPS_PORTABLE, FX_GROUPS_MACOS and FX_GROUPS_BOTH; not so:" \
    "$(printf '%s\n' "$split" $FX_ALL | sort | uniq -c | awk '$1 != 2 { printf "%s ", $2 }')" >&2
  exit 2
fi
case $ONLY in
  portable) FX_GROUPS="$FX_GROUPS_PORTABLE $FX_GROUPS_BOTH" ;;
  macos) FX_GROUPS="$FX_GROUPS_MACOS $FX_GROUPS_BOTH" ;;
  *) FX_GROUPS="${*:-$FX_ALL}" ;;
esac
[ -z "$ONLY" ] || [ $# = 0 ] || { echo "--$ONLY names the groups; leave out: $*" >&2; exit 2; }
for g in $FX_GROUPS; do
  case " $FX_ALL " in *" $g "*) ;; *) echo "unknown group $g (groups: $FX_ALL)" >&2; exit 2 ;; esac
done
NOT_RUN=""
if [ "$(uname -s)" != Darwin ]; then
  here=""
  for g in $FX_GROUPS; do
    case " $FX_GROUPS_MACOS " in *" $g "*) NOT_RUN="$NOT_RUN $g" ;; *) here="$here $g" ;; esac
  done
  FX_GROUPS=${here# }
  PATH="$REPO/scripts/shims:$PATH"
  # (the C tests take clang by default)
  [ -n "${CC:-}" ] || command -v clang >/dev/null 2>&1 || export CC=gcc
fi

if under_job_runner; then owned_path FIXTURE_ROOT "${FIXTURE_ROOT:-}" || exit 64; fi
if [ -n "${FIXTURE_ROOT:-}" ]; then
  # a folder of its own: the cleanup removes it, so never one that is already there
  [ ! -e "$FIXTURE_ROOT" ] && [ ! -L "$FIXTURE_ROOT" ] || { echo "FIXTURE_ROOT=$FIXTURE_ROOT exists: name a new folder" >&2; exit 2; }
  mkdir "$FIXTURE_ROOT"
  ROOT="$(cd "$FIXTURE_ROOT" && pwd -P)"
else
  ROOT="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/som-fixtures.XXXXXX")" && pwd -P)"
fi
echo "== fixtures in $ROOT ($APP)"
# the empty world: a home, a sandbox root, nothing installed, and the stand-ins first on the PATH
mkdir -p "$ROOT/home" "$ROOT/root" "$ROOT/stand-ins"
for p in wine wine64 wineserver wineboot open osascript; do
  printf '#!/bin/bash\necho "%s $*" >>%q\necho "test-fixtures: a check started %s (a stand-in, nothing ran): $*" >&2\nexit 127\n' \
    "$p" "$ROOT/started.txt" "$p" >"$ROOT/stand-ins/$p"
  chmod 755 "$ROOT/stand-ins/$p"
done
export HOME="$ROOT/home" SWTOR_ON_MAC_ROOT="$ROOT/root" PATH="$ROOT/stand-ins:$PATH"
# On Linux (no sw_vers), default the sandbox macOS version to 26.4 so DirectX 12 fixtures run;
# on macOS, sw_vers is used directly. The floor checks override SWTOR_ON_MAC_MACOS_VERSION explicitly.
if ! command -v sw_vers >/dev/null 2>&1; then
  export SWTOR_ON_MAC_MACOS_VERSION="${SWTOR_ON_MAC_MACOS_VERSION:-26.4}"
fi
unset SWTOR_ON_MAC_DRY_RUN SWTOR_ON_MAC_FORCE

# run_group <group>: its checks, in $ROOT/<group>
run_group() {
  echo "== $1"
  case $1 in
    backend-030) fx_backend_030 "$APP/Contents/Resources" "$ROOT/backend-030" ;;
    session-report) fx_session_report "$APP/Contents/Resources/session-report.sh" "$ROOT/session-report" ;;
    session-report-dx12) fx_session_report_dx12 "$APP/Contents/Resources/session-report.sh" "$REPO/scripts/fixtures/mullion-session.log" "$ROOT/session-report-dx12" ;;
    field-kit) fx_field_kit "$APP" "$APP/Contents/Resources/wine-wrapper.sh" "$ROOT/field-kit" ;;
    job-sandbox) fx_job_sandbox "$ROOT/job-sandbox" ;;
    orphan-as) fx_orphan_as "$ROOT/orphan-as" ;;
    is-launcher) fx_is_launcher ;;
    eval-exit) fx_eval_exit "$REPO/scripts/test-sandbox.sh" "$ROOT/eval-exit" ;;
    bridge) fx_bridge "$APP" "$ROOT/bridge" ;;
    fetch-errors) fx_fetch_errors "$APP/Contents/Resources/som.sh" "$ROOT/fetch-errors" ;;
    system-reports) fx_system_reports "$APP/Contents/Resources/collect-logs.sh" "$ROOT/system-reports" ;;
    d9mt-pin) fx_d9mt_pin "$REPO/scripts/check-d9mt-pin.sh" "$REPO" "$ROOT/d9mt-pin" ;;
    mullion-pin) fx_mullion_pin "$REPO/scripts/check-mullion-pin.sh" "$REPO" "$ROOT/mullion-pin" ;;
    kit-lock) fx_kit_lock "$ROOT/kit-lock" ;;
    air-codegen) fx_air_codegen "$REPO/scripts/air-codegen-guard.sh" "$REPO/scripts/build-d9mt.sh" "$ROOT/air-codegen" ;;
    d9mt-ab) fx_d9mt_ab "$REPO/scripts/d9mt-ab.sh" "$ROOT/d9mt-ab" ;;
    dx12) fx_dx12 "$APP" "$ROOT/dx12" ;;
    dx12-app) fx_dx12_app "$APP" "$ROOT/dx12-app" ;;
    dx12-mullion) fx_dx12_mullion "$APP" "$ROOT/dx12-mullion" ;;
    dx12-gptk) fx_dx12_gptk "$APP" "$ROOT/dx12-gptk" ;;
    settings-sets) FX_SS_REPO=$REPO fx_settings_sets "$APP" "$ROOT/settings-sets" ;;
    nativefs)
      check "MetalFX host and DX9 wrapper" "$REPO/scripts/test-metalfx-host.sh" "$APP/Contents/Resources/wine-wrapper.sh"
      check "msync wakes and raw mouse-look waits" "$REPO/scripts/test-wine-waits.sh"
      fx_nativefs "$APP" "$APP/Contents/Resources/wine-wrapper.sh" "$ROOT/nativefs" "$REPO/scripts/test-nativefs-decide.sh" "$REPO/src/native/Settings.swift" ;;
    app-icon) fx_app_icon "$APP" "$ROOT/app-icon" "$REPO/scripts/test-app-icon.sh" ;;
    flushcap) fx_flushcap "$APP" "$APP/Contents/Resources/wine-wrapper.sh" "$ROOT/flushcap" ;;
    release-receipt) fx_release_receipt "$REPO/scripts/release-receipt.sh" "$REPO/build.sh" "$APP" "$ROOT/release-receipt" ;;
    version-table) fx_version_table "$REPO/build.sh" "$APP/Contents/Resources/wine-wrapper.sh" "$REPO/src/native/App.swift" "$ROOT/version-table" ;;
    exception-ports) fx_exception_ports "$APP" "$ROOT/exception-ports" ;;
    pe-arch) fx_pe_arch "$REPO/scripts/check-pe-arch.sh" "$APP" "$ROOT/pe-arch" ;;
    content-sync) fx_content_sync "$APP" "$ROOT/content-sync" ;;
    stage) fx_stage "$REPO/build.sh" "$APP" "$ROOT/stage" ;;
    self) fx_self "$REPO/scripts/test-fixtures.sh" "$APP" "$ROOT/self" ;;
    *) bad "$1: run_group doesn't know it" ;;
  esac
}
# run_job <number> <group>: run_group with a root of its own, $ROOT/jobs/<number>; its counts go
# to $ROOT/jobs/<number>.counts, which only a group that reached its end writes
run_job() {
  local counts="$ROOT/jobs/$1.counts"
  ROOT="$ROOT/jobs/$1" pass=0 fail=0
  mkdir -p "$ROOT/home" "$ROOT/root"
  export HOME="$ROOT/home" SWTOR_ON_MAC_ROOT="$ROOT/root"
  run_group "$2"
  echo "$pass $fail" >"$counts"
}

if [ "$JOBS" = 1 ]; then
  for g in $FX_GROUPS; do run_group "$g"; done
else
  mkdir "$ROOT/jobs"
  trap 'kill $(jobs -p) 2>/dev/null; exit 143' INT TERM HUP
  pids=() n=0
  for g in $FX_GROUPS; do
    # (bash 3.2 has no wait -n)
    while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do sleep 0.1; done
    run_job "$n" "$g" >"$ROOT/jobs/$n.log" 2>&1 &
    pids[n]=$! n=$((n + 1))
  done
  n=0
  for g in $FX_GROUPS; do
    rc=0; wait "${pids[n]}" || rc=$?
    cat "$ROOT/jobs/$n.log"
    if [ "$rc" = 0 ] && read -r p f <"$ROOT/jobs/$n.counts"; then
      pass=$((pass + p)) fail=$((fail + f))
    else
      # (without its counts: the checks it did get to, as its log has them)
      pass=$((pass + $(grep -c '^  ok   ' "$ROOT/jobs/$n.log" || true)))
      fail=$((fail + $(grep -c '^  FAIL ' "$ROOT/jobs/$n.log" || true)))
      bad "$g: stopped before its end (exit status $rc)"
    fi
    n=$((n + 1))
  done
  trap - INT TERM HUP
fi

echo "== the end"
[ ! -s "$ROOT/started.txt" ] || sed 's/^/  started: /' "$ROOT/started.txt"
check "end: no check started Wine or the app" test ! -s "$ROOT/started.txt"
echo "== $pass passed, $fail failed"
[ -z "$NOT_RUN" ] || echo "== NOT RUN (macOS only):$NOT_RUN"
if [ -z "${KEEP:-}" ] && [ "$fail" = 0 ]; then chmod -R u+w "$ROOT"; rm -rf "$ROOT"; else echo "(the root stays: $ROOT)"; fi
[ "$fail" = 0 ]
