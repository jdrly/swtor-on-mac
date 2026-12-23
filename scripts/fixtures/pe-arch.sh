# shellcheck shell=bash
# The architecture guard of the bundled Windows binaries (scripts/check-pe-arch.sh, which
# build.sh, verify.sh, build-d9mt.sh and restage-mac.sh run): the packaged app's own pass, and a
# made-up PE of the other architecture in one place fails. Fixture group pe-arch
# (scripts/test-fixtures.sh). Sourced; check and its counters come from lib.sh.

# fx_pe <file> <the Machine field's two bytes, as printf escapes>: a PE header and nothing else
fx_pe() { { printf 'MZ'; head -c 58 /dev/zero; printf '\200\000\000\000'; head -c 64 /dev/zero; printf 'PE\000\000'; printf "$2"; } >"$1"; }

# fx_pe_arch <check-pe-arch.sh> <app> <folder>
fx_pe_arch() {
  local guard=$1 d=$3 r="$3/Test.app/Contents/Resources" f
  # shellcheck disable=SC2034 # (used in check's eval strings)
  local x64='\144\206' x86='\114\001'
  mkdir -p "$r"
  for f in d9mt wine mullion; do cp -R "$2/Contents/Resources/$f" "$r/"; done
  check "pe-arch: the packaged app's binaries pass" "$guard" --app "$2"
  fx_pe "$r/d9mt/d3d9.dll" "$x64"
  check "pe-arch: a made-up x86_64 d9mt/d3d9.dll passes" "$guard" --app "$d/Test.app"
  fx_pe "$r/d9mt/d3d9.dll" "$x86"
  check "pe-arch: the same file as i386 fails, named with both architectures" \
    eval '! "$guard" --app "$d/Test.app" 2>"$d/err" && grep -qF "/d9mt/d3d9.dll is i386 (0x014c), must be x86_64 (0x8664)" "$d/err" && [ "$(wc -l <"$d/err")" -eq 1 ]'
  fx_pe "$r/d9mt/d3d9.dll" "$x64"; fx_pe "$r/wine/i386-windows/winemac.drv" "$x64"
  check "pe-arch: an x86_64 file in wine/i386-windows fails" \
    eval '! "$guard" --app "$d/Test.app" 2>"$d/err" && grep -qF "/wine/i386-windows/winemac.drv is x86_64 (0x8664), must be i386 (0x014c)" "$d/err"'
  fx_pe "$r/wine/i386-windows/winemac.drv" "$x86"; fx_pe "$r/mullion/x86_64-windows/d3d12.dll" "$x86"
  check "pe-arch: an i386 Mullion DLL fails" \
    eval '! "$guard" --app "$d/Test.app" 2>"$d/err" && grep -qF "/mullion/x86_64-windows/d3d12.dll is i386" "$d/err"'
  echo "not a PE" >"$d/text.dll"
  check "pe-arch: a file that isn't a PE and a missing one fail" \
    eval '! "$guard" x86_64 "$d/text.dll" 2>/dev/null && ! "$guard" x86_64 "$d/none.dll" 2>/dev/null'
}
