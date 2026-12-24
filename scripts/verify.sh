#!/bin/bash
# Diff-scoped local verification runner for SWTOR on Mac.
# Classifies changed files relative to --base (default: origin/0.3) plus working-tree changes
# into only the gates those files can affect, with safe fallback to full checks on core/unknown
# changes. Strictly macOS /bin/bash 3.2 compatible.
# On Linux it stages the app without Xcode (build.sh --stage-only) and runs the portable fixture
# groups on it; what needs macOS is named, NOT RUN (macOS only).
#
#   scripts/verify.sh [--scope auto|<area>...|full] [--base <ref>] [--dry-run]
#
# Areas: auto, full, docs, ci, scripts, native, drivers (comma- or space-separated).
set -euo pipefail
cd "$(dirname "$0")/.."

BASE="origin/0.3"
DRY_RUN=0
SCOPE_TOKENS=()

usage() {
  cat <<'EOF'
usage: scripts/verify.sh [--scope auto|<area>...|full] [--base <ref>] [--dry-run]
  --scope <spec>   auto (default), full, or comma/space-separated areas:
                   docs, ci, scripts, native, drivers
  --base <ref>     Git ref to diff against in auto mode (default: origin/0.3)
  --dry-run        Print classified areas and commands without running them
  -h, --help       Show this help
EOF
}

add_scope_spec() {
  local spec=$1 old_ifs=$IFS tok
  IFS=', '
  for tok in $spec; do
    [ -n "$tok" ] || continue
    case "$tok" in
      auto|full|docs|ci|scripts|native|drivers) SCOPE_TOKENS+=("$tok") ;;
      *) IFS=$old_ifs; echo "Unknown verification scope: $tok" >&2; exit 2 ;;
    esac
  done
  IFS=$old_ifs
}

while [ $# -gt 0 ]; do
  case "$1" in
    --scope)
      [ $# -ge 2 ] || { echo "--scope requires an argument" >&2; exit 2; }
      shift
      add_scope_spec "$1"
      shift
      while [ $# -gt 0 ]; do
        case "$1" in
          -*) break ;;
          *) add_scope_spec "$1"; shift ;;
        esac
      done ;;
    --scope=*)
      add_scope_spec "${1#--scope=}"
      shift ;;
    --base)
      [ $# -ge 2 ] || { echo "--base requires a git ref" >&2; exit 2; }
      BASE=$2
      shift 2 ;;
    --base=*)
      BASE="${1#--base=}"
      shift ;;
    --dry-run)
      DRY_RUN=1
      shift ;;
    -h|--help)
      usage
      exit 0 ;;
    -*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2 ;;
    *)
      add_scope_spec "$1"
      shift ;;
  esac
done

if [ "${#SCOPE_TOKENS[@]}" -eq 0 ]; then
  SCOPE_TOKENS=(auto)
fi

WANT_AUTO=0
WANT_FULL=0
AREA_DOCS=0
AREA_CI=0
AREA_SCRIPTS=0
AREA_NATIVE=0
AREA_DRIVERS=0

for tok in "${SCOPE_TOKENS[@]}"; do
  case "$tok" in
    auto) WANT_AUTO=1 ;;
    full) WANT_FULL=1 ;;
    docs) AREA_DOCS=1 ;;
    ci) AREA_CI=1 ;;
    scripts) AREA_SCRIPTS=1 ;;
    native) AREA_NATIVE=1 ;;
    drivers) AREA_DRIVERS=1 ;;
  esac
done

FIXTURE_ALL=0
FIXTURE_GROUPS=()
TOUCHED_NOTES=()
NEED_FULL_BUILD=0
NEED_FAST_BUILD=0
NEED_BTM=0
CHANGED_FILES=()

add_fixture_group() {
  local g=$1 existing
  for existing in ${FIXTURE_GROUPS[@]+"${FIXTURE_GROUPS[@]}"}; do
    [ "$existing" = "$g" ] && return 0
  done
  FIXTURE_GROUPS+=("$g")
}

collect_changed_files() {
  local raw f have_base=0
  if git rev-parse -q --verify "$BASE^{commit}" >/dev/null 2>&1; then
    have_base=1
  else
    echo "Note: base ref '$BASE' not found; falling back to full scope" >&2
    WANT_FULL=1
  fi
  raw=$({
    if [ "$have_base" = 1 ]; then
      git diff --name-only "$BASE...HEAD" 2>/dev/null || true
    fi
    git diff --cached --name-only 2>/dev/null || true
    git diff --name-only 2>/dev/null || true
    git ls-files --others --exclude-standard 2>/dev/null || true
  } | LC_ALL=C sort -u)
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    CHANGED_FILES+=("$f")
  done <<<"$raw"
}

classify_file() {
  local f=$1
  case "$f" in
    release-notes/README.md)
      AREA_DOCS=1 ;;
    release-notes/*.md)
      AREA_DOCS=1
      TOUCHED_NOTES+=("$f") ;;
    *.md|docs/*|LICENSE*|COPYING*|.gitignore)
      AREA_DOCS=1 ;;
    .github/*)
      AREA_CI=1 ;;
    src/native/*|src/Info.plist|src/AppIcon.icon/*|src/assets/launcher/*|src/helpers/*|src/entitlements/*)
      AREA_NATIVE=1
      NEED_FULL_BUILD=1
      add_fixture_group version-table
      case "$f" in
        src/helpers/*) add_fixture_group exception-ports; NEED_BTM=1 ;;
      esac ;;
    src/collect-logs.sh)
      AREA_SCRIPTS=1; NEED_FAST_BUILD=1; add_fixture_group system-reports; add_fixture_group field-kit; add_fixture_group collect-logs-030 ;;
    scripts/session-report.sh|scripts/fixtures/session-report*|scripts/fixtures/mullion-session.log)
      AREA_SCRIPTS=1; NEED_FAST_BUILD=1; add_fixture_group session-report; add_fixture_group session-report-dx12; add_fixture_group field-kit ;;
    release-notes/*.xml|scripts/release*|scripts/check-appcast.swift|scripts/insert-legacy-item.awk)
      AREA_SCRIPTS=1; NEED_FAST_BUILD=1; add_fixture_group release-receipt; add_fixture_group appcast-030; add_fixture_group prebuilt-lock ;;
    src/backend/*)
      AREA_SCRIPTS=1; NEED_FAST_BUILD=1; add_fixture_group backend-030; add_fixture_group wrapper-arm64 ;;
    scripts/*|src/*.sh|build.sh|*.lock)
      AREA_SCRIPTS=1; NEED_FAST_BUILD=1; FIXTURE_ALL=1 ;;
    *)
      # Safe fallback: any unrecognized file triggers full verification.
      WANT_FULL=1 ;;
  esac
}

if [ "$WANT_AUTO" = 1 ]; then
  collect_changed_files
  if [ "$WANT_FULL" = 0 ] && [ "${#CHANGED_FILES[@]}" -eq 0 ]; then
    echo "[verify] no changed files relative to $BASE; nothing to run"
    exit 0
  fi
  for f in ${CHANGED_FILES[@]+"${CHANGED_FILES[@]}"}; do
    classify_file "$f"
  done
fi

# Apply defaults for explicit (non-auto) area selections.
if [ "$WANT_FULL" = 1 ]; then
  AREA_DOCS=1
  AREA_CI=1
  AREA_SCRIPTS=1
  AREA_NATIVE=1
  AREA_DRIVERS=1
  NEED_FULL_BUILD=1
  FIXTURE_ALL=1
  NEED_BTM=1
else
  if [ "$WANT_AUTO" = 0 ]; then
    if [ "$AREA_SCRIPTS" = 1 ]; then
      NEED_FAST_BUILD=1
      FIXTURE_ALL=1
    fi
    if [ "$AREA_NATIVE" = 1 ]; then
      NEED_FULL_BUILD=1
      add_fixture_group version-table
    fi
    if [ "$AREA_DRIVERS" = 1 ]; then
      NEED_FAST_BUILD=1
      for g in prebuilt-lock wrapper-arm64 backend-030; do
        add_fixture_group "$g"
      done
    fi
  fi
fi

IS_DARWIN=0
[ "$(uname -s)" = Darwin ] && IS_DARWIN=1

active_areas=()
[ "$AREA_DOCS" = 1 ] && active_areas+=(docs)
[ "$AREA_CI" = 1 ] && active_areas+=(ci)
[ "$AREA_SCRIPTS" = 1 ] && active_areas+=(scripts)
[ "$AREA_NATIVE" = 1 ] && active_areas+=(native)
[ "$AREA_DRIVERS" = 1 ] && active_areas+=(drivers)

echo "[verify] areas: ${active_areas[*]:-none} (os=$(uname -s), dry_run=$DRY_RUN)"
if [ "$WANT_AUTO" = 1 ] && [ "${#CHANGED_FILES[@]}" -gt 0 ]; then
  echo "[verify] changed files (${#CHANGED_FILES[@]}): ${CHANGED_FILES[*]}"
fi

run_cmd() {
  local label=$1
  shift
  if [ "$DRY_RUN" = 1 ]; then
    echo "[dry-run] $label: $*"
    return 0
  fi
  echo "[verify] $label"
  "$@"
}

check_release_notes_file() {
  local notes=$1 ver summary
  ver=$(basename "$notes" .md)
  [ "$(head -n 1 "$notes")" = "## SWTOR on Mac $ver" ] || {
    echo "$notes must start with: ## SWTOR on Mac $ver" >&2
    return 1
  }
  summary="$(awk 'NR > 1 && NF { print; exit }' "$notes")"
  case "$summary" in
    ''|'#'*|'- '*|'* '*)
      echo "$notes needs a one-sentence summary right after the title" >&2
      return 1 ;;
  esac
  grep -q 'discord.gg/AnV3fZWz2b' "$notes" || {
    echo "$notes needs the Discord invite in Support" >&2
    return 1
  }
}

run_docs_checks() {
  local notes
  if [ "${#TOUCHED_NOTES[@]}" -gt 0 ]; then
    for notes in "${TOUCHED_NOTES[@]}"; do
      [ -f "$notes" ] || continue
      if [ "$DRY_RUN" = 1 ]; then
        echo "[dry-run] release-notes format check: $notes"
      else
        echo "[verify] release-notes format check: $notes"
        check_release_notes_file "$notes"
      fi
    done
  else
    echo "[verify] docs-only: no release-notes/*.md touched; skipping build and fixtures"
  fi
}

run_ci_checks() {
  if [ "$DRY_RUN" = 1 ]; then
    echo "[dry-run] actionlint: actionlint -color"
    return 0
  fi
  if command -v actionlint >/dev/null 2>&1 && actionlint -version >/dev/null 2>&1; then
    echo "[verify] actionlint"
    actionlint -color
  elif command -v mise >/dev/null 2>&1 && mise x actionlint@1.7.12 shellcheck@0.11.0 -- actionlint -version >/dev/null 2>&1; then
    echo "[verify] actionlint (via mise)"
    mise x actionlint@1.7.12 shellcheck@0.11.0 -- actionlint -color
  else
    echo "[verify] note: actionlint not installed; checking workflow YAML syntax"
    python3 -c '
import glob, sys
try:
    import yaml
except ImportError:
    print("PyYAML not installed; skipping YAML parse check", file=sys.stderr)
    sys.exit(0)
for p in sorted(glob.glob(".github/workflows/*.yml")):
    with open(p, "r", encoding="utf-8") as fh:
        yaml.safe_load(fh)
'
  fi
}

run_shell_lint() {
  if [ "$DRY_RUN" = 1 ]; then
    echo "[dry-run] shellcheck: git ls-files -z --cached --others --exclude-standard '*.sh' scripts/shims/cp scripts/shims/stat | xargs -0 shellcheck -x -S warning"
    echo "[dry-run] bash -n: git ls-files -z --cached --others --exclude-standard '*.sh' | xargs -0 -n 1 /bin/bash -n"
    return 0
  fi
  echo "[verify] shellcheck -x -S warning"
  if command -v shellcheck >/dev/null 2>&1 && shellcheck --version >/dev/null 2>&1; then
    git ls-files -z --cached --others --exclude-standard '*.sh' scripts/shims/cp scripts/shims/stat | xargs -0 shellcheck -x -S warning
  elif command -v mise >/dev/null 2>&1; then
    git ls-files -z --cached --others --exclude-standard '*.sh' scripts/shims/cp scripts/shims/stat | xargs -0 mise x shellcheck@0.11.0 -- shellcheck -x -S warning
  else
    echo "shellcheck is not installed" >&2
    return 1
  fi
  echo "[verify] bash -n"
  git ls-files -z --cached --others --exclude-standard '*.sh' | xargs -0 -n 1 /bin/bash -n
}

# 1. Docs checks
if [ "$AREA_DOCS" = 1 ]; then
  run_docs_checks
fi

# 2. CI checks
if [ "$AREA_CI" = 1 ]; then
  run_ci_checks
fi

# 3. Shell lint & syntax
if [ "$AREA_SCRIPTS" = 1 ]; then
  run_shell_lint
fi

export SWTOR_ON_MAC_STANDIN=1 SWTOR_ON_MAC_VERSION=0.3.0-dev.1
# 5. Build, dev compile check, fixtures, previews, btm
NOT_RUN=0
not_run() { NOT_RUN=1; echo "[verify] NOT RUN (macOS only): $1"; }

# the staged app and the portable groups on it; test-fixtures.sh names the groups that need macOS.
# (Its root isn't in a temporary folder: there group self can't check a job runner's own root.)
run_linux_fixtures() {
  local app=".cache/stage/SWTOR on Mac.app"
  run_cmd "staged app, nothing compiled" ./build.sh --stage-only "$app"
  run_cmd "portable fixture groups${*:+ of: $*}" env FIXTURE_ROOT="$PWD/.cache/fixtures.$$" \
    scripts/test-fixtures.sh --jobs 4 "$app" "$@"
}

if [ "$NEED_FULL_BUILD" = 1 ] || [ "$NEED_FAST_BUILD" = 1 ] || [ "$FIXTURE_ALL" = 1 ] || [ "${#FIXTURE_GROUPS[@]}" -gt 0 ] || [ "$AREA_NATIVE" = 1 ] || [ "$NEED_BTM" = 1 ]; then
  if [ "$IS_DARWIN" = 0 ]; then
    if [ "$FIXTURE_ALL" = 1 ]; then
      run_linux_fixtures
    elif [ "${#FIXTURE_GROUPS[@]}" -gt 0 ]; then
      run_linux_fixtures "${FIXTURE_GROUPS[@]}"
    fi
    [ "$NEED_FULL_BUILD$NEED_FAST_BUILD" = 00 ] || not_run "./build.sh"
    [ "$AREA_NATIVE$WANT_FULL" = 00 ] || not_run "dev compile check"
    [ "$AREA_NATIVE" = 0 ] || not_run "scripts/render-launcher-kit.sh"
    [ "$NEED_BTM" = 0 ] || not_run "scripts/test-btm.sh"
  else
    if [ "$NEED_FULL_BUILD" = 1 ]; then
      run_cmd "full build" ./build.sh
    elif [ "$NEED_FAST_BUILD" = 1 ]; then
      run_cmd "fast restage build" ./build.sh --fast
    fi

    if [ "$AREA_NATIVE" = 1 ] || [ "$WANT_FULL" = 1 ]; then
      if [ "$DRY_RUN" = 1 ]; then
        echo "[dry-run] dev compile check: SWTOR_ON_MAC_COMPILE_ONLY=1 SWTOR_ON_MAC_VERSION=0.3.0-dev.1 ./build.sh"
      else
        echo "[verify] dev compile check"
        SWTOR_ON_MAC_COMPILE_ONLY=1 SWTOR_ON_MAC_VERSION=0.3.0-dev.1 ./build.sh
      fi
    fi

    if [ "$FIXTURE_ALL" = 1 ]; then
      run_cmd "all fixture groups" scripts/test-fixtures.sh "dist/SWTOR on Mac.app"
    elif [ "${#FIXTURE_GROUPS[@]}" -gt 0 ]; then
      run_cmd "scoped fixtures (${FIXTURE_GROUPS[*]})" scripts/test-fixtures.sh "dist/SWTOR on Mac.app" "${FIXTURE_GROUPS[@]}"
    fi

    if [ "$AREA_NATIVE" = 1 ]; then
      run_cmd "launcher model" "dist/SWTOR on Mac.app/Contents/MacOS/SWTORonMac" --test-model
      run_cmd "launcher previews" scripts/render-launcher-kit.sh
    fi

    if [ "$NEED_BTM" = 1 ]; then
      run_cmd "btm tests" scripts/test-btm.sh "dist/SWTOR on Mac.app"
    fi
  fi
fi

if [ "$NOT_RUN" = 1 ]; then
  echo "[verify] ok, for what runs on $(uname -s): see NOT RUN above"
else
  echo "[verify] ok"
fi
