# shellcheck shell=bash
check_release_notes_file() {
  local notes=$1 ver=$2 summary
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
