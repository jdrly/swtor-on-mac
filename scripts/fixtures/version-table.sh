# shellcheck shell=bash
# oldest first; each sorts above the one before it
VT_ORDER="0.0.5 0.0.6-dev.1 0.0.6-dev.2 0.0.6 0.1.0-dev.1 0.1.0 0.1.1-dev.1 0.1.1 0.1.5 0.1.5.1
0.1.6-dev.1 0.1.6 0.1.7 0.1.7.1 0.1.8 0.1.9-dev.1 0.1.9-dev.908 0.1.9-dev.9080 0.1.9-rc.1 0.1.9
0.1.10-dev.3 0.1.10-dev.909 0.1.10 0.1.18.1 0.2.0-dev.1 0.2.0 0.3.0-dev.1 0.3.0
1.0.0-dev.1 1.0.0-dev.98999 1.0.0-rc.1 1.0.0-rc.2 1.0.0"
# version and CFBundleVersion (build.sh's comment)
VT_MAP="0.0.6-dev.1 0.0.5.1001
0.1.0-dev.2 0.0.9999.1002
0.1.1-dev.1 0.1.0.1001
0.1.6-dev.1 0.1.5.1001
0.1.10-dev.3 0.1.9.1003
0.1.10-dev.909 0.1.9.1909
0.1.9-dev.9080 0.1.8.10080
0.1.9-rc.1 0.1.8.100001
1.0.0-dev.1 0.9999.9999.1001
1.0.0-dev.98999 0.9999.9999.99999
1.0.0-rc.1 0.9999.9999.100001
1.0.0-rc.2 0.9999.9999.100002
0.1.8 0.1.8
0.1.7.1 0.1.7.1"
VT_REFUSED="0.0.0-dev.1 0.1.5.2-dev.1 0.1.8-dev. 0.1.8-dev.0 0.1-dev.1 0.1 0.1.010-dev.1
1.0.0-dev.99000 0.1.8-rc. 0.1.8-rc.0 0.1.8-rc.01 0.0.0-rc.1 0.1.8.1-rc.1 0.1.8-beta.1"

# vt_older <a> <b>: dotted numbers, a before b
vt_older() {
  awk -v a="$1" -v b="$2" 'BEGIN { n = split(a, x, "."); m = split(b, y, "."); if (m > n) n = m
    for (i = 1; i <= n; i++) { if (x[i] + 0 < y[i] + 0) exit 0; if (x[i] + 0 > y[i] + 0) exit 1 }
    exit 1 }'
}

# vt_bundle_table <file with bundle_version()>: the mapping, the refusals and the order through
# that function; prints a line per wrong answer
vt_bundle_table() {
  ( set +e
    eval "$(sed -n '/^bundle_version() {$/,/^}$/p' "$1")"
    command -v bundle_version >/dev/null || { echo "no bundle_version() in $1"; exit; }
    printf '%s\n' "$VT_MAP" | while read -r v want; do
      got=$(bundle_version "$v" 2>/dev/null)
      [ "$got" = "$want" ] || echo "bundle_version $v: $got, not $want"
    done
    for v in $VT_REFUSED; do
      if got=$(bundle_version "$v" 2>/dev/null); then echo "bundle_version $v: $got, not refused"; fi
    done
    prev="" pb=""
    for v in $VT_ORDER; do
      b=$(bundle_version "$v" 2>/dev/null) || { echo "bundle_version refuses $v"; continue; }
      if [ -n "$prev" ] && ! vt_older "$pb" "$b"; then echo "bundle_version: $prev ($pb) doesn't sort before $v ($b)"; fi
      prev=$v pb=$b
    done )
}

fx_version_table() {
  local buildsh=$1 dir=$2 out
  mkdir -p "$dir"
  out=$(vt_bundle_table "$buildsh")
  if [ -z "$out" ]; then ok "version-table: bundle_version maps, refuses and orders the table ($(echo $VT_ORDER | wc -w | tr -d ' ') versions)"
  else bad "version-table: bundle_version: $(printf '%s\n' "$out" | head -3 | tr '\n' ';')"; fi
  # the control: dev.N as .N instead of .(1000 + N)
  sed 's/\$((1000 + n))/$n/g' "$buildsh" >"$dir/build-wrong.sh"
  out=$(vt_bundle_table "$dir/build-wrong.sh")
  if grep -q '\$((1000 + n))' "$dir/build-wrong.sh" || [ -z "$out" ]; then
    bad "version-table: a bundle_version without 1000 + N passes the table"
  else
    ok "version-table: a bundle_version without 1000 + N fails it (${out%%
*})"
  fi
}
