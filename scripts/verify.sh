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

seeds=$(git ls-files -- ':(icase)*.d9mtstate' ':(icase)*dx12*seed*.bin*' ':(glob,icase)**/pso*.manifest')
if [ -n "$seeds" ]; then
  echo "I found a pipeline seed in Git. Remove it from the index before pushing." >&2
  exit 1
fi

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
  local spec=$1 tok
  local -a tokens
  if [[ $spec = *$'\n'* ]]; then echo "Invalid multiline verification scope" >&2; exit 2; fi
  IFS=', ' read -r -a tokens <<<"$spec"
  [ "${#tokens[@]}" -gt 0 ] || return 0
  for tok in "${tokens[@]}"; do
    [ -n "$tok" ] || continue
    case "$tok" in
      auto|full|docs|ci|scripts|native|drivers) SCOPE_TOKENS+=("$tok") ;;
      *) echo "Unknown verification scope: $tok" >&2; exit 2 ;;
    esac
  done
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
    .github/*|.depot/workflows/*.yml)
      AREA_CI=1 ;;
    src/native/*|src/Info.plist|src/AppIcon.icon/*|src/assets/launcher/*|src/helpers/*|src/entitlements/*)
      AREA_NATIVE=1
      NEED_FULL_BUILD=1
      add_fixture_group version-table
      case "$f" in
        src/helpers/*) add_fixture_group exception-ports; NEED_BTM=1 ;;
      esac ;;
    src/collect-logs.sh)
      AREA_SCRIPTS=1; NEED_BTM=1; NEED_FAST_BUILD=1; add_fixture_group system-reports; add_fixture_group field-kit; add_fixture_group collect-logs-030 ;;
    scripts/session-report.sh|scripts/fixtures/session-report*|scripts/fixtures/mullion-session.log)
      AREA_SCRIPTS=1; NEED_FAST_BUILD=1; add_fixture_group session-report; add_fixture_group session-report-dx12; add_fixture_group field-kit ;;
    scripts/eval-built-app.sh)
      AREA_SCRIPTS=1; NEED_FAST_BUILD=1; add_fixture_group prebuilt-lock ;;
    release-notes/*.xml|scripts/release*|scripts/check-appcast.swift|scripts/insert-legacy-item.awk)
      AREA_SCRIPTS=1; NEED_FAST_BUILD=1; add_fixture_group release-receipt; add_fixture_group appcast-030; add_fixture_group prebuilt-lock ;;
    src/backend/sanitize-recipes.py)
      AREA_SCRIPTS=1; NEED_FAST_BUILD=1; add_fixture_group collect-logs-030 ;;
    src/backend/*)
      AREA_SCRIPTS=1; NEED_FAST_BUILD=1; add_fixture_group backend-030; add_fixture_group wrapper-arm64 ;;
    scripts/test-btm.sh|src/som-shim.sh)
      AREA_SCRIPTS=1; NEED_BTM=1; NEED_FAST_BUILD=1; add_fixture_group som-shim ;;
    scripts/*|src/*.sh|build.sh|*.lock)
      AREA_SCRIPTS=1; NEED_FAST_BUILD=1; FIXTURE_ALL=1 ;;
    *)
      # Safe fallback: any unrecognized file triggers full verification.
      WANT_FULL=1 ;;
  esac
}

explicit_docs=$AREA_DOCS
explicit_scripts=$AREA_SCRIPTS
explicit_native=$AREA_NATIVE
if [ "$WANT_AUTO" = 1 ]; then
  collect_changed_files
  if (( !WANT_FULL && !AREA_DOCS && !AREA_CI && !AREA_SCRIPTS && !AREA_NATIVE && !AREA_DRIVERS && !${#CHANGED_FILES[@]} )); then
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
  if [ "$explicit_scripts" = 1 ]; then
    NEED_FAST_BUILD=1
    FIXTURE_ALL=1
  fi
  if [ "$explicit_native" = 1 ]; then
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

. scripts/release-notes.sh

run_docs_checks() {
  local notes version
  if [ "$explicit_docs" = 1 ] || [ "$WANT_FULL" = 1 ]; then TOUCHED_NOTES=(release-notes/*.md); fi
  if [ "${#TOUCHED_NOTES[@]}" -gt 0 ]; then
    for notes in "${TOUCHED_NOTES[@]}"; do
      [ -f "$notes" ] && [ "$notes" != release-notes/README.md ] || continue
      version=$(basename "$notes" .md)
      case "$version" in
        *-dev.*) version="$version (development build)" ;;
        *-rc.*) version="$version (release candidate)" ;;
      esac
      if [ "$DRY_RUN" = 1 ]; then
        echo "[dry-run] release-notes format check: $notes"
      else
        echo "[verify] release-notes format check: $notes"
        check_release_notes_file "$notes" "$version"
      fi
    done
  fi
}

run_ci_checks() {
  if [ "$DRY_RUN" = 1 ]; then
    echo "[dry-run] actionlint: actionlint -color .depot/workflows/*.yml .github/workflows/*.yml"
    return 0
  fi
  if command -v actionlint >/dev/null 2>&1 && actionlint -version >/dev/null 2>&1; then
    echo "[verify] actionlint"
    actionlint -color .depot/workflows/*.yml .github/workflows/*.yml
  elif command -v mise >/dev/null 2>&1 && mise x actionlint@1.7.12 shellcheck@0.11.0 -- actionlint -version >/dev/null 2>&1; then
    echo "[verify] actionlint (via mise)"
    mise x actionlint@1.7.12 shellcheck@0.11.0 -- actionlint -color .depot/workflows/*.yml .github/workflows/*.yml
  else
    echo "actionlint is not installed" >&2
    return 1
  fi
}

run_shell_lint() {
  if [ "$DRY_RUN" = 1 ]; then
    echo "[dry-run] shellcheck: git ls-files -z --cached --others --exclude-standard '*.sh' scripts/shims/stat | xargs -0 shellcheck -x -S warning"
    echo "[dry-run] bash -n: git ls-files -z --cached --others --exclude-standard '*.sh' | xargs -0 -n 1 /bin/bash -n"
    return 0
  fi
  echo "[verify] shellcheck -x -S warning"
  if command -v shellcheck >/dev/null 2>&1 && shellcheck --version >/dev/null 2>&1; then
    git ls-files -z --cached --others --exclude-standard '*.sh' scripts/shims/stat | xargs -0 shellcheck -x -S warning
  elif command -v mise >/dev/null 2>&1; then
    git ls-files -z --cached --others --exclude-standard '*.sh' scripts/shims/stat | xargs -0 mise x shellcheck@0.11.0 -- shellcheck -x -S warning
  else
    echo "shellcheck is not installed" >&2
    return 1
  fi
  echo "[verify] bash -n"
  git ls-files -z --cached --others --exclude-standard '*.sh' | xargs -0 -n 1 /bin/bash -n
}

run_launcher_static_checks() {
  if [ "$DRY_RUN" = 1 ]; then
    echo "[dry-run] launcher static lint (G2 .terminateLater ban + G3 SwiftUI motion/focus/design-system)"
    return 0
  fi
  echo "[verify] launcher static lint"
  python3 -I - src/native/launcher <<'PY'
import pathlib, re, sys

root = pathlib.Path(sys.argv[1])
files = sorted(root.glob("*.swift"))
if not files:
    sys.exit(f"No Swift files found under {root}")

def strip_comments(src: str) -> str:
    out = []
    i = 0
    n = len(src)
    while i < n:
        ch = src[i]
        nxt = src[i + 1] if i + 1 < n else ""
        if ch == '"' and src[i:i + 3] == '"""':
            out.append('"""')
            i += 3
            while i < n:
                if src[i] == "\\" and i + 1 < n:
                    out.append(src[i:i + 2])
                    i += 2
                elif src[i:i + 3] == '"""':
                    out.append('"""')
                    i += 3
                    break
                else:
                    out.append(src[i])
                    i += 1
        elif ch == '"':
            out.append('"')
            i += 1
            while i < n:
                if src[i] == "\\" and i + 1 < n:
                    out.append(src[i:i + 2])
                    i += 2
                elif src[i] == '"':
                    out.append('"')
                    i += 1
                    break
                else:
                    out.append(src[i])
                    i += 1
        elif ch == "/" and nxt == "/":
            i += 2
            while i < n and src[i] != "\n":
                out.append(" ")
                i += 1
        elif ch == "/" and nxt == "*":
            depth = 1
            out.append("  ")
            i += 2
            while i < n and depth > 0:
                if src[i] == "/" and i + 1 < n and src[i + 1] == "*":
                    depth += 1
                    out.append("  ")
                    i += 2
                elif src[i] == "*" and i + 1 < n and src[i + 1] == "/":
                    depth -= 1
                    out.append("  ")
                    i += 2
                else:
                    out.append("\n" if src[i] == "\n" else " ")
                    i += 1
        else:
            out.append(ch)
            i += 1
    return "".join(out)

def line_of(text: str, pos: int) -> int:
    return text.count("\n", 0, pos) + 1

def balanced(text: str, start: int, open_ch: str, close_ch: str):
    if start >= len(text) or text[start] != open_ch:
        return None
    depth = 0
    i = start
    n = len(text)
    while i < n:
        ch = text[i]
        if ch == '"':
            if text[i:i + 3] == '"""':
                i += 3
                while i < n:
                    if text[i] == "\\" and i + 1 < n:
                        i += 2
                    elif text[i:i + 3] == '"""':
                        i += 3
                        break
                    else:
                        i += 1
                continue
            i += 1
            while i < n:
                if text[i] == "\\" and i + 1 < n:
                    i += 2
                elif text[i] == '"':
                    i += 1
                    break
                else:
                    i += 1
            continue
        if ch == open_ch:
            depth += 1
        elif ch == close_ch:
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return None

def skip_ws(text: str, i: int) -> int:
    n = len(text)
    while i < n and text[i].isspace():
        i += 1
    return i

errors = []
found_inter = False
no_tx_nil_files = {"SWTORScrollIndicator.swift", "SWTORDrawer.swift", "SWTORWindow.swift"}

for path in files:
    name = path.name
    code = strip_comments(path.read_text(encoding="utf-8"))

    for m in re.finditer(r"\.\s*terminateLater\b", code):
        errors.append(f"{path}:{line_of(code, m.start())}: forbidden .terminateLater")

    if name in no_tx_nil_files:
        for m in re.finditer(r"\.\s*transaction\b", code):
            i = skip_ws(code, m.end())
            if i < len(code) and code[i] == "(":
                end_paren = balanced(code, i, "(", ")")
                if end_paren is None:
                    continue
                i = skip_ws(code, end_paren)
            if i < len(code) and code[i] == "{":
                end_brace = balanced(code, i, "{", "}")
                if end_brace is not None and re.search(r"\banimation\s*=\s*nil\b", code[i:end_brace]):
                    errors.append(f"{path}:{line_of(code, m.start())}: forbidden .transaction setting animation = nil")

    for m in re.finditer(r"(?<![\w.])Link\s*\(", code):
        end_paren = balanced(code, m.end() - 1, "(", ")")
        if end_paren is None:
            continue
        i = skip_ws(code, end_paren)
        if i < len(code) and code[i] == "{":
            end_brace = balanced(code, i, "{", "}")
            if end_brace is None:
                continue
            i = end_brace
        while True:
            i = skip_ws(code, i)
            if i >= len(code) or code[i] != ".":
                break
            mod = re.match(r"\.\s*([A-Za-z_]\w*)", code[i:])
            if not mod:
                break
            mod_name = mod.group(1)
            j = skip_ws(code, i + mod.end())
            if mod_name == "buttonStyle" and j < len(code) and code[j] == "(":
                errors.append(f"{path}:{line_of(code, i)}: forbidden Link styled with .buttonStyle")
                break
            if j < len(code) and code[j] == "(":
                end_arg = balanced(code, j, "(", ")")
                if end_arg is None:
                    break
                j = skip_ws(code, end_arg)
            if j < len(code) and code[j] == "{":
                end_cl = balanced(code, j, "{", "}")
                if end_cl is None:
                    break
                j = end_cl
            i = j

    for m in re.finditer(r"\.\s*shadow\s*\(", code):
        end_paren = balanced(code, m.end() - 1, "(", ")")
        if end_paren is None:
            continue
        args = code[m.end():end_paren - 1]
        rm = re.search(r"\bradius\s*:\s*([0-9]+(?:\.[0-9]+)?)", args)
        if rm and float(rm.group(1)) >= 30.0:
            errors.append(f"{path}:{line_of(code, m.start())}: .shadow radius {rm.group(1)} >= 30 (halve CSS blur)")

    for m in re.finditer(r"\bfunc\s+inter\s*\(", code):
        found_inter = True
        brace = code.find("{", m.end())
        end_brace = balanced(code, brace, "{", "}") if brace != -1 else None
        body = code[brace:end_brace] if end_brace is not None else ""
        if not re.search(r"0x6f70737a", body, re.IGNORECASE):
            errors.append(f"{path}:{line_of(code, m.start())}: Font.inter missing CoreText opsz (0x6f70737a)")

    if name == "SWTORDrawer.swift":
        for m in re.finditer(r"\bmountedTabs\b", code):
            errors.append(f"{path}:{line_of(code, m.start())}: forbidden mountedTabs lazy tab swap")
        for m in re.finditer(r"\bfunc\s+slider\s*\(", code):
            brace = code.find("{", m.end())
            end_brace = balanced(code, brace, "{", "}") if brace != -1 else None
            if end_brace is not None and re.search(r"\bColor\s*\.\s*clear\b", code[brace:end_brace]):
                errors.append(f"{path}:{line_of(code, m.start())}: forbidden Color.clear swap in SWTORDrawer.slider")

    if name == "SWTORSettings.swift":
        for m in re.finditer(r"\bUserDefaults\s*\.\s*standard\b", code):
            errors.append(f"{path}:{line_of(code, m.start())}: forbidden direct UserDefaults.standard in SWTORSettings.swift")

if not found_inter:
    errors.append(f"{root}: missing Font.inter definition")

if errors:
    for err in errors:
        print(f"launcher-lint: {err}", file=sys.stderr)
    sys.exit(1)
print(f"ok launcher static lint ({len(files)} files)")
PY
}

run_icon_checks() {
  if [ "$DRY_RUN" = 1 ]; then
    echo "[dry-run] icon pipeline & lightness gate (G7: src/**/AppIcon.icon/icon.json)"
    return 0
  fi
  echo "[verify] icon pipeline and lightness gate"
  python3 -I - src <<'PY'
import colorsys, json, pathlib, re, sys

root = pathlib.Path(sys.argv[1])
icons = sorted(root.rglob("AppIcon.icon/icon.json"))
if not icons:
    sys.exit(f"No AppIcon.icon/icon.json files found under {root}")

def parse_rgb(stop: str):
    m = re.match(r"^(srgb|extended-srgb|display-p3):([0-9.]+),([0-9.]+),([0-9.]+)(?:,[0-9.]+)?$", stop.strip())
    if m:
        try:
            rgb = tuple(float(v) for v in m.groups()[1:])
        except ValueError:
            return None
        if m.group(1) != "extended-srgb" and not all(0.0 <= v <= 1.0 for v in rgb):
            return None
        return rgb
    m = re.match(r"^#([0-9a-fA-F]{6})(?:[0-9a-fA-F]{2})?$", stop.strip())
    if m:
        hx = m.group(1)
        return tuple(int(hx[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
    return None

errors = []
for path in icons:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        errors.append(f"{path}: invalid JSON ({exc})")
        continue
    if data.get("specular") is not True:
        errors.append(f"{path}: top-level specular must be true")
    groups = data.get("groups")
    if not isinstance(groups, list) or not groups:
        errors.append(f"{path}: missing non-empty groups list")
    else:
        for idx, group in enumerate(groups):
            if not isinstance(group, dict):
                errors.append(f"{path}: groups[{idx}] must be an object")
                continue
            if group.get("specular") is True:
                errors.append(f"{path}: groups[{idx}] must not set specular: true")
            translucency = group.get("translucency")
            if isinstance(translucency, dict) and translucency.get("enabled") is True:
                errors.append(f"{path}: groups[{idx}] must not set translucency.enabled: true")
    fill = data.get("fill")
    stops = fill.get("linear-gradient") if isinstance(fill, dict) else None
    if not isinstance(stops, list) or not stops:
        errors.append(f"{path}: missing fill.linear-gradient stops")
        continue
    for idx, stop in enumerate(stops):
        if not isinstance(stop, str):
            errors.append(f"{path}: fill.linear-gradient[{idx}] must be a color string")
            continue
        rgb = parse_rgb(stop)
        if rgb is None:
            errors.append(f"{path}: unrecognized fill.linear-gradient[{idx}] color '{stop}'")
            continue
        lightness = colorsys.rgb_to_hls(*rgb)[1] * 100.0
        if lightness < 14.0:
            errors.append(f"{path}: fill.linear-gradient[{idx}] HSL lightness {lightness:.2f}% < 14.0%")

if errors:
    for err in errors:
        print(f"icon-gate: {err}", file=sys.stderr)
    sys.exit(1)
print(f"ok icon pipeline and lightness gate ({len(icons)} icons)")
PY
}

run_linux_swift_sil() {
  local swiftc_bin=${SWTOR_ON_MAC_LINUX_SWIFTC:-$HOME/.cache/gw2-on-mac/swift-toolchain/bin/swiftc}
  local sdk_dir=${SWTOR_ON_MAC_MACOS_SDK:-$HOME/.cache/macos-sdk-26.1/unpack/MacOSX26.1.sdk}
  local res_dir=${SWTOR_ON_MAC_SWIFT_RES:-$HOME/.cache/onmac-swift-tc/res}
  local mod_cache=${SWTOR_ON_MAC_SWIFT_MODULE_CACHE:-$HOME/.cache/onmac-swift-tc/6}
  local tc_root clang_res="" macos_min sparkle_ver sparkle_sha sparkle_url sparkle kit list file
  local -a swift_flags
  tc_root=$(dirname "$(dirname "$swiftc_bin")")
  if [ -d "$tc_root/lib/clang" ]; then
    clang_res=$(find "$tc_root/lib/clang" -mindepth 1 -maxdepth 1 -type d | LC_ALL=C sort | tail -n 1)
  fi
  if [ ! -x "$swiftc_bin" ] || [ ! -d "$sdk_dir" ] || [ ! -d "$res_dir" ] ||
     [ ! -f "$res_dir/shims/module.modulemap" ] || [ -z "$clang_res" ] || [ ! -d "$clang_res" ]; then
    echo "[verify] SKIP linux Swift 6 SIL (macOS SDK or Swift toolchain not installed)"
    return 0
  fi
  macos_min=$(sed -n 's/^MACOS_MIN=//p' build.sh | head -n 1)
  macos_min=${macos_min:-26.0}
  if [ "$DRY_RUN" = 1 ]; then
    echo "[dry-run] linux Swift 6 SIL (release + SWTOR_MODEL_TESTS): $swiftc_bin -target arm64-apple-macos$macos_min -O -emit-sil -whole-module-optimization -strict-concurrency=complete -swift-version 6 -warnings-as-errors"
    return 0
  fi
  sparkle_ver=$(sed -n 's/^SPARKLE_VERSION=//p' build.sh | head -n 1)
  sparkle_sha=$(sed -n 's/^SPARKLE_SHA256=//p' build.sh | head -n 1)
  sparkle_url="https://github.com/sparkle-project/Sparkle/releases/download/$sparkle_ver/Sparkle-$sparkle_ver.tar.xz"
  sparkle=$(
    # shellcheck source=scripts/cache-env.sh
    . scripts/cache-env.sh
    som_begin_staging
    som_ensure_sparkle "$sparkle_ver" "$sparkle_url" "$sparkle_sha"
  )
  kit=$(
    # shellcheck source=scripts/cache-env.sh
    . scripts/cache-env.sh
    som_begin_staging
    som_ensure_kit
  )
  mkdir -p "$mod_cache"
  swift_flags=(
    -parse-as-library
    -sdk "$sdk_dir"
    -target "arm64-apple-macos$macos_min"
    -resource-dir "$res_dir"
    -module-cache-path "$mod_cache"
    -Xcc -resource-dir -Xcc "$clang_res"
    -Xcc "-fmodule-map-file=$res_dir/shims/module.modulemap"
    -O -emit-sil -whole-module-optimization
    -strict-concurrency=complete -swift-version 6 -warnings-as-errors
    -F "$sparkle"
  )
  for list in standalone-base-sources.list launcher-sources.list; do
    while IFS= read -r file || [ -n "$file" ]; do
      swift_flags+=("$kit/Sources/$file")
    done <"$kit/$list"
  done
  echo "[verify] linux Swift 6 SIL (release)"
  "$swiftc_bin" "${swift_flags[@]}" -o /dev/null src/native/launcher/*.swift
  echo "[verify] linux Swift 6 SIL (SWTOR_MODEL_TESTS)"
  "$swiftc_bin" "${swift_flags[@]}" -D SWTOR_MODEL_TESTS -o /dev/null \
    src/native/launcher/*.swift src/native/tests/SWTORModelTests.swift
  echo "ok linux Swift 6 SIL (release + SWTOR_MODEL_TESTS)"
}

if [ "$AREA_DOCS" = 1 ]; then
  run_docs_checks
fi

if [ "$AREA_CI" = 1 ]; then
  run_ci_checks
fi

if [ "$AREA_SCRIPTS" = 1 ]; then
  run_shell_lint
fi

if [ "$AREA_NATIVE" = 1 ] || [ "$AREA_CI" = 1 ] || [ "$AREA_SCRIPTS" = 1 ]; then
  run_launcher_static_checks
  run_icon_checks
fi

export SWTOR_ON_MAC_STANDIN=1 SWTOR_ON_MAC_VERSION=0.3.0-dev.1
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
    if [ "$AREA_NATIVE" = 1 ]; then
      run_linux_swift_sil
      not_run "./build.sh --test-model"
      not_run "scripts/render-launcher-kit.sh"
    fi
    [ "$NEED_BTM" = 0 ] || not_run "scripts/test-btm.sh"
  else
    if [ "$NEED_FULL_BUILD" = 1 ]; then
      run_cmd "full build" ./build.sh
    elif [ "$NEED_FAST_BUILD" = 1 ]; then
      run_cmd "fast restage build" ./build.sh --fast
    fi

    if [ "$FIXTURE_ALL" = 1 ]; then
      run_cmd "all fixture groups" scripts/test-fixtures.sh "dist/SWTOR on Mac.app"
    elif [ "${#FIXTURE_GROUPS[@]}" -gt 0 ]; then
      run_cmd "scoped fixtures (${FIXTURE_GROUPS[*]})" scripts/test-fixtures.sh "dist/SWTOR on Mac.app" "${FIXTURE_GROUPS[@]}"
    fi

    if [ "$AREA_NATIVE" = 1 ]; then
      run_cmd "launcher model" ./build.sh --test-model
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
