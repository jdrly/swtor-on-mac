# shellcheck shell=bash
# The checks' helpers, shared by scripts/test-sandbox.sh and scripts/test-fixtures.sh (sourced;
# the fixture groups in this folder use them). The caller sets the counters, pass=0 fail=0.

ok() { echo "  ok   $*"; pass=$((pass + 1)); }
bad() { echo "  FAIL $*"; fail=$((fail + 1)); }
check() {
  local what=$1; shift
  if "$@"; then ok "$what"; else bad "$what"; fi
}
# piped <grep options and patterns>: grep -q for a pipe's end. It reads all of its input: grep -q
# would stop at the first match, and the writer then dies of SIGPIPE, which under pipefail fails
# the pipe (a check that should pass fails at random) or, after a !, passes it (one that should
# fail passes)
piped() { grep "$@" >/dev/null; }
# under_job_runner: a job runner runs this, and owns the run's outputs (it sets JOB_ID and JOB_ROOT)
under_job_runner() { [ -n "${JOB_ID:-}" ] && [ -n "${JOB_ROOT:-}" ]; }
# owned_path <variable> <its value>: under a job runner, the run's output folder must be named (no
# default) and lie in an existing folder outside the temporary ones (/tmp, /var/folders, $TMPDIR),
# which no job owns and which nothing keeps; else a message and false
owned_path() {
  local name=$1 p=$2 d real t
  [ -n "$p" ] || { echo "$name: under a job runner, name a folder in the job's run directory (no default)" >&2; return 1; }
  case $(basename "$p") in .|..|/) echo "$name=$p: name a folder of its own" >&2; return 1 ;; esac
  d=$(dirname "$p")
  [ -d "$d" ] || { echo "$name=$p: $d does not exist" >&2; return 1; }
  real="$(cd "$d" && pwd -P)/$(basename "$p")"
  [ ! -d "$p" ] || real=$(cd "$p" && pwd -P)
  for t in /tmp /private/tmp /private/var/folders "$(cd "${TMPDIR:-/tmp}" 2>/dev/null && pwd -P)"; do
    case $t in ''|/) continue ;; esac
    case "$real/" in "$t"/*)
      echo "$name=$p is in a temporary folder ($t): under a job runner, name a folder in the job's run directory" >&2
      return 1 ;;
    esac
  done
}
fx_manifest() {
  local file hash
  for file in "$@"; do
    hash=$(som_sha256_file "$file") || return 1
    printf '%s  %s\n' "$hash" "$file"
  done
}

# macho_same <a> <b>: the same Mach-O code: equal once their code signatures and the space
# codesign reserves for one (__LINKEDIT's vmsize) are left out
macho_same() {
  local t r=0
  t=$(mktemp -d) || return 1
  cp "$1" "$t/a" && cp "$2" "$t/b" || { rm -rf "$t"; return 1; }
  codesign --remove-signature "$t/a" 2>/dev/null || true
  codesign --remove-signature "$t/b" 2>/dev/null || true
  python3 -I -c '
import struct, sys
def norm(p):
    b = bytearray(open(p, "rb").read())
    if len(b) < 32 or struct.unpack_from("<I", b, 0)[0] != 0xfeedfacf:
        sys.exit(1)
    off = 32
    for _ in range(struct.unpack_from("<I", b, 16)[0]):
        if off + 8 > len(b):
            sys.exit(1)
        cmd, size = struct.unpack_from("<II", b, off)
        if size < 8 or off + size > len(b) or (cmd == 0x19 and size < 72):
            sys.exit(1)
        if cmd == 0x19 and bytes(b[off + 8:off + 24]).rstrip(b"\0") == b"__LINKEDIT":
            struct.pack_into("<Q", b, off + 32, 0)
        off += size
    return bytes(b)
sys.exit(0 if norm(sys.argv[1]) == norm(sys.argv[2]) else 1)' "$t/a" "$t/b" || r=$?
  rm -rf "$t"
  return $r
}

# fk_st <t> <fps> [<ms avg/p99/max> <slow33> <slow50>]: a STATS line; fk_vis <from> <to> [at]: a
# visibility change; fk_hitch <ms>: a HITCH line
fk_st() {
  printf 'warn:  STATS t=%s fps=%s ms=%s slow33=%s slow50=%s | rp=1.0 skip=0.0 cb=1.0 draws=1500 | ld=0.0 clr=0.0 ldDc=0.0 st=0.0 stDc=0.0 rsv=0.0 restore=0.0 savedMiB=0.0 attMs=0.1 clrFold=0.0 clrPass=0.0 | sh=0 pso=0 wait=0/0.0ms | allocMiB=100 att=on\n' \
    "$1" "$2" "${3:-16.7/17.0/17.5}" "${4:-0}" "${5:-0}"
}
fk_vis() { printf 'warn:  MtlPresenter: %s visibility 0x%s -> 0x%s (visible=0 activeSpace=0 miniaturized=0)%s\n' "${3:-20:00:00.000}" "$1" "$2" "${4:-}"; }
fk_hitch() { printf 'warn:  HITCH frame=1 dtMs=%s inD9mtMs=1.0 (1%%) texMiB created=0.0 uploaded=0.0 csBehind=0 | texCreate=1/1.0ms/0.0MiB | cs: renderWait=0/0.0ms shaders=0/0.0ms psos=0/0.0ms\n' "$1"; }
# fk_in <file> <regex>: a line of the report matches (grep -E)
fk_in() { grep -qE -- "$2" "$1"; }
