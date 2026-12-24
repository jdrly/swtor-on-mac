#!/bin/bash
# Fixture checks without the official SWTOR app or Wine: the app's packaged scripts on planted
# inputs, in a root of their own with an empty home and an empty sandbox (SWTOR_ON_MAC_ROOT), no
# official app and no engine.
#
#   scripts/test-fixtures.sh [--jobs N] [--portable|--macos] [path/to/SWTOR on Mac.app] [group...]
#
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
. scripts/fixtures/backend-030.sh
. scripts/fixtures/session-report.sh
. scripts/fixtures/session-report-dx12.sh
. scripts/fixtures/job-sandbox.sh
. scripts/fixtures/launcher.sh
. scripts/fixtures/eval-exit.sh
. scripts/fixtures/kit-lock.sh
. scripts/fixtures/release-receipt.sh
. scripts/fixtures/version-table.sh
. scripts/fixtures/arm64.sh
. scripts/fixtures/field-kit.sh
. scripts/fixtures/orphan.sh
. scripts/fixtures/system-reports.sh
. scripts/fixtures/exception-ports.sh
. scripts/fixtures/stage.sh
. scripts/fixtures/self.sh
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
FX_ALL="backend-030 session-report session-report-dx12 job-sandbox is-launcher eval-exit kit-lock release-receipt version-table prebuilt-lock wrapper-arm64 collect-logs-030 som-shim field-kit orphan-as system-reports exception-ports stage self appcast-030"
FX_GROUPS_PORTABLE="backend-030 session-report session-report-dx12 job-sandbox is-launcher eval-exit kit-lock release-receipt version-table prebuilt-lock wrapper-arm64 collect-logs-030 som-shim"
FX_GROUPS_MACOS="field-kit orphan-as system-reports exception-ports stage"
FX_GROUPS_BOTH="self appcast-030"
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
unset SWTOR_ON_MAC_DRY_RUN SWTOR_ON_MAC_FORCE

# run_group <group>: its checks, in $ROOT/<group>
run_group() {
  echo "== $1"
  case $1 in
    backend-030) fx_backend_030 "$APP/Contents/Resources" "$ROOT/backend-030" ;;
    session-report) fx_session_report "$APP/Contents/Resources/session-report.sh" "$ROOT/session-report" ;;
    session-report-dx12) fx_session_report_dx12 "$APP/Contents/Resources/session-report.sh" "$REPO/scripts/fixtures/mullion-session.log" "$ROOT/session-report-dx12" ;;
    field-kit) fx_field_kit "$APP" "$ROOT/field-kit" ;;
    job-sandbox) fx_job_sandbox "$ROOT/job-sandbox" ;;
    orphan-as) fx_orphan_as "$ROOT/orphan-as" ;;
    is-launcher) fx_is_launcher ;;
    eval-exit) fx_eval_exit "$REPO/scripts/test-sandbox.sh" "$ROOT/eval-exit" ;;
    system-reports) fx_system_reports "$APP/Contents/Resources/collect-logs.sh" "$ROOT/system-reports" ;;
    kit-lock) fx_kit_lock "$ROOT/kit-lock" ;;
    release-receipt) fx_release_receipt "$REPO/scripts/release-receipt.sh" "$REPO/build.sh" "$APP" "$ROOT/release-receipt" ;;
    version-table) fx_version_table "$REPO/build.sh" "$ROOT/version-table" ;;
    exception-ports) fx_exception_ports "$APP" "$ROOT/exception-ports" ;;
    stage) fx_stage "$REPO/build.sh" "$APP" "$ROOT/stage" ;;
    self) fx_self "$REPO/scripts/test-fixtures.sh" "$APP" "$ROOT/self" ;;
    prebuilt-lock) fx_prebuilt_lock "$ROOT/$1" ;;
    wrapper-arm64) fx_wrapper_arm64 "$APP/Contents/Resources" "$ROOT/$1" ;;
    collect-logs-030) fx_collect_logs_030 "$APP/Contents/Resources" "$ROOT/$1" ;;
    som-shim) fx_som_shim "$APP/Contents/Resources/som.sh" "$ROOT/$1" ;;
    appcast-030) fx_appcast_030 "$ROOT/$1" ;;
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
