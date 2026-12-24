# shellcheck shell=bash
# An exit inside a fixture check would end the suite without recording a failure.
eval_exits() {
  awk '!/^[ \t]*#/ && (i = index($0, "eval \047")) {
    s = substr($0, i + 6); t = ""; d = 0
    for (k = 1; k <= length(s); k++) {
      c = substr(s, k, 1)
      if (c == "(") d++; else if (c == ")") d--; else if (d == 0) t = t c
    }
    if (t ~ /(^|[;&|{!]|do|then|else)[ \t]*exit([^A-Za-z0-9_]|$)/) print FILENAME ":" FNR ": " $0
  }' "$@"
}

fx_eval_exit() {
  local suite=$1 d=$2 x=exit
  mkdir -p "$d/som" "$d/home"
  # (the planted lines are built here, so this file holds no such eval string itself)
  printf "check \"bare\" eval 'for c in a b; do [ ! -e \"\$c\" ] || %s 1; done'\n" "$x" >"$d/bare.sh"
  printf "check \"in a subshell\" eval '( for c in a b; do [ ! -e \"\$c\" ] || %s 1; done ) && true'\n" "$x" >"$d/subshell.sh"
  check "eval-exit: a bare exit in an eval string is found" eval '[ "$(eval_exits "$d/bare.sh")" = "$d/bare.sh:1: $(cat "$d/bare.sh")" ]'
  check "eval-exit: an exit in a subshell is not" test -z "$(eval_exits "$d/subshell.sh")"
  eval_exits "$suite" "$(dirname "$suite")"/fixtures/*.sh | sed 's/^/  exit in eval: /'
  check "eval-exit: no check of the suite or the fixture groups has one" test -z "$(eval_exits "$suite" "$(dirname "$suite")"/fixtures/*.sh)"
}
