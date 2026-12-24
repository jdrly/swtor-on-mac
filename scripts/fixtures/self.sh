# shellcheck shell=bash
# Fixture group self: what scripts/test-fixtures.sh promises, each on a run of its own in this
# group's folder, with stand-in apps whose session-report.sh wraps the real one:
# - a wrong session report fails the checks (one line off: the prewarm's "built 37");
# - with --jobs, the same failure in a parallel group fails the run, and so does a group that stops
#   before its end (wrapper-arm64 on an app without a wrapper); the output keeps the groups' order and
#   the total is every group's checks;
# - a check that starts Wine or the app fails the run and names the command, even when the
#   command's failure is ignored (the stand-ins run nothing; the paths don't exist either);
# - a group that is in neither the portable nor the macOS list, or in both, stops the run before any
#   check;
# - the cleanup removes the run's root and nothing beside it, and an existing folder is refused;
# - under a job runner a temporary or missing root is refused, and so is the sandbox of
#   scripts/test-sandbox.sh (on a stand-in app and a home without the official install: a run
#   that wasn't refused would stop at "official SWTOR install not found", before it makes
#   anything). Sourced; check and its counters come from lib.sh.
#
#   fx_self <test-fixtures.sh> <app> <folder>
fx_self() {
  local tf=$1 real=$2/Contents/Resources/session-report.sh d=$3 suite a sent refused=/tmp/som-refused.$$
  suite="$(dirname "$1")/test-sandbox.sh"
  mkdir -p "$d"
  for a in wrong starts suite; do mkdir -p "$d/$a.app/Contents/Resources"; done
  printf '#!/bin/bash\n%q "$@" | sed "s/built 37, failed 1/built 36, failed 1/"\n' "$real" >"$d/wrong.app/Contents/Resources/session-report.sh"
  printf '#!/bin/bash\nwine --version >/dev/null 2>&1 || true\nopen /nonexistent/fixture-check.app 2>/dev/null || true\nexec %q "$@"\n' \
    "$real" >"$d/starts.app/Contents/Resources/session-report.sh"
  printf '#!/bin/sh\nexit 99\n' >"$d/suite.app/Contents/Resources/som.sh"
  chmod 755 "$d"/*.app/Contents/Resources/*.sh

  FX_RC=0; KEEP='' FIXTURE_ROOT="$d/wrong" "$tf" "$d/wrong.app" session-report >"$d/wrong.txt" 2>&1 || FX_RC=$?
  check "self: a wrong session report fails its check ($FX_RC)" eval '[ "$FX_RC" = 1 ] && grep -qx "  FAIL report: prewarm" "$d/wrong.txt" && [ "$(grep -c "^  FAIL" "$d/wrong.txt")" = 1 ]'
  FX_RC=0; KEEP='' FIXTURE_ROOT="$d/jobs" "$tf" --jobs 3 "$d/wrong.app" session-report wrapper-arm64 is-launcher >"$d/jobs.txt" 2>&1 || FX_RC=$?
  check "self: --jobs: a failed check and a group that stops early fail the run, both named ($FX_RC)" \
    eval '[ "$FX_RC" = 1 ] && grep -qx "  FAIL report: prewarm" "$d/jobs.txt" && grep -q "^  FAIL wrapper-arm64: stopped before its end (exit status [1-9][0-9]*)$" "$d/jobs.txt" && [ "$(grep -c "^  FAIL" "$d/jobs.txt")" = 2 ]'
  check "self: --jobs: the groups in order, every check in the total" \
    eval '[ "$(grep "^== [a-z]" "$d/jobs.txt" | sed 1d | tr "\n" " ")" = "== session-report == wrapper-arm64 == is-launcher == the end " ] && grep -qx "== $(grep -c "^  ok " "$d/jobs.txt") passed, 2 failed" "$d/jobs.txt" && [ "$(sed -n "/^== session-report/,/^== wrapper-arm64/p" "$d/jobs.txt" | grep "^  ")" = "$(sed -n "/^== session-report/,/^== the end/p" "$d/wrong.txt" | grep "^  ")" ]'
  FX_RC=0; KEEP='' FIXTURE_ROOT="$d/starts" "$tf" "$d/starts.app" session-report >"$d/starts.txt" 2>&1 || FX_RC=$?
  check "self: Wine or the app started by a check fails the run, named ($FX_RC)" \
    eval '[ "$FX_RC" = 1 ] && grep -qx "  FAIL end: no check started Wine or the app" "$d/starts.txt" && grep -qx "  started: wine --version" "$d/starts.txt" && grep -qx "  started: open /nonexistent/fixture-check.app" "$d/starts.txt" && [ "$(grep -c "^  FAIL" "$d/starts.txt")" = 1 ]'

  mkdir -p "$d/tree/scripts"
  ln -s "$(dirname "$tf")/fixtures" "$(dirname "$tf")/cache-env.sh" "$d/tree/scripts/"
  sed 's/^FX_ALL="/&unlisted /' "$tf" >"$d/tree/scripts/none.sh"
  sed 's/^FX_GROUPS_MACOS="/&backend-030 /' "$tf" >"$d/tree/scripts/two.sh"
  chmod 755 "$d/tree/scripts/none.sh" "$d/tree/scripts/two.sh"
  FX_RC=0; "$d/tree/scripts/none.sh" "$2" session-report >"$d/none.txt" 2>&1 || FX_RC=$?
  check "self: a group in no list stops the run, named ($FX_RC)" eval '[ "$FX_RC" = 2 ] && grep -q "not so: unlisted $" "$d/none.txt" && ! grep -q "^  ok " "$d/none.txt"'
  FX_RC=0; "$d/tree/scripts/two.sh" "$2" session-report >"$d/two.txt" 2>&1 || FX_RC=$?
  check "self: a group in two lists stops the run, named ($FX_RC)" eval '[ "$FX_RC" = 2 ] && grep -q "not so: backend-030 $" "$d/two.txt" && ! grep -q "^  ok " "$d/two.txt"'

  echo sentinel >"$d/sentinel"; touch -t 202001010000 "$d/sentinel"
  # shellcheck disable=SC2034 # (used in check's eval strings)
  sent="sentinel $(stat -f %m "$d/sentinel")"
  mkdir -p "$d/there"; echo keep >"$d/there/file"
  FX_RC=0; KEEP='' FIXTURE_ROOT="$d/clean" "$tf" "$2" session-report >"$d/clean.txt" 2>&1 || FX_RC=$?
  check "self: a passing run removes its root, the file beside it untouched ($FX_RC)" \
    eval '[ "$FX_RC" = 0 ] && [ ! -e "$d/clean" ] && [ "$(cat "$d/sentinel") $(stat -f %m "$d/sentinel")" = "$sent" ]'
  FX_RC=0; KEEP='' FIXTURE_ROOT="$d/there" "$tf" "$2" session-report >"$d/there.txt" 2>&1 || FX_RC=$?
  check "self: an existing root is refused and left as it was ($FX_RC)" eval '[ "$FX_RC" = 2 ] && [ "$(ls "$d/there")" = file ] && [ "$(cat "$d/there/file")" = keep ]'

  FX_RC=0; KEEP='' JOB_ID=00000001 JOB_ROOT="$d/queue" FIXTURE_ROOT="$refused" "$tf" "$2" session-report >"$d/job-tmp.txt" 2>&1 || FX_RC=$?
  check "self: under a job runner a root in /tmp is refused ($FX_RC)" eval '[ "$FX_RC" = 64 ] && [ ! -e "$refused" ] && grep -q "is in a temporary folder" "$d/job-tmp.txt"'
  FX_RC=0; ( unset FIXTURE_ROOT KEEP; JOB_ID=00000001 JOB_ROOT="$d/queue" "$tf" "$2" session-report ) >"$d/job-none.txt" 2>&1 || FX_RC=$?
  check "self: under a job runner a root must be named ($FX_RC)" eval '[ "$FX_RC" = 64 ] && grep -q "FIXTURE_ROOT: under a job runner, name a folder" "$d/job-none.txt"'
  # (a root of its own outside the temporary folders: only when this run's root is one)
  if owned_path FIXTURE_ROOT "$d/owned" 2>/dev/null; then
    FX_RC=0; KEEP='' JOB_ID=00000001 JOB_ROOT="$d/queue" FIXTURE_ROOT="$d/owned" "$tf" "$2" session-report >"$d/job-owned.txt" 2>&1 || FX_RC=$?
    check "self: under a job runner a root of its own passes ($FX_RC)" eval '[ "$FX_RC" = 0 ] && [ ! -e "$d/owned" ]'
  else
    echo "  (skipped: under a job runner a root of its own passes; this run's root is in a temporary folder)"
  fi

  mkdir -p "$d/nohome"
  FX_RC=0; HOME="$d/nohome" JOB_ID=00000001 JOB_ROOT="$d/queue" SANDBOX=$refused "$suite" "$d/suite.app" >"$d/suite-tmp.txt" 2>&1 || FX_RC=$?
  check "self: under a job runner the suite refuses a sandbox in /tmp ($FX_RC)" eval '[ "$FX_RC" = 64 ] && [ ! -e $refused ] && grep -q "SANDBOX=$refused is in a temporary folder" "$d/suite-tmp.txt"'
  FX_RC=0; ( unset SANDBOX; HOME="$d/nohome" JOB_ID=00000001 JOB_ROOT="$d/queue" "$suite" "$d/suite.app" ) >"$d/suite-none.txt" 2>&1 || FX_RC=$?
  check "self: under a job runner the suite refuses its default sandbox ($FX_RC)" eval '[ "$FX_RC" = 64 ] && grep -q "SANDBOX: under a job runner, name a folder" "$d/suite-none.txt"'
}
