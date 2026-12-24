# shellcheck shell=bash
frame() {
  local line="$*"
  line=${line//$'\342\200\250'/}
  line=${line//$'\342\200\251'/}
  line=${line//$'\302\205'/}
  printf '%s\n' "${line//[[:cntrl:]]/}"
}

proto_kv()       { frame @kv "$1" "$2"; }
proto_step()     { frame @step "$1" "$2" "$3"; }
proto_progress() { frame @progress "$1" "$2"; }
proto_notice()   { frame @notice "$1"; }
proto_ready()    { frame @ready "$1" "$2"; }
proto_error()    { frame @error "$1"; }
proto_done()     { frame @done ${1:+"$1"}; }

# shellcheck disable=SC2034 # Read by the EXIT trap.
die() { proto_error "$1"; reported=1; exit 1; }
