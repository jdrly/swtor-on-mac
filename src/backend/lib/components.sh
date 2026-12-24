# shellcheck shell=bash
if [ "$(uname -s)" = Darwin ]; then SHA=(shasum -a 256); else SHA=(sha256sum); fi

# Compare the entire sorted inventory, including extra and missing files. Never
# give a checksum program paths read from a writable manifest.
inventory() (
  cd "$1" || exit 1
  local unsafe
  unsafe=$(find . ! -type d ! -type f -print) || exit 1
  [ -z "$unsafe" ] || exit 1
  local exclude=""
  if [ "${2:-}" = migrate ]; then exclude=ContextError.ini; fi
  find . -type f ! -name "$exclude" -exec "${SHA[@]}" {} + | sort
)

components_match() {
  local tree=$1 manifest=$2 file
  [ -d "$tree" ] && [ ! -L "$tree" ] && [ -f "$manifest" ] && [ ! -L "$manifest" ] || return 1
  for file in bin/wine bin/wineserver fex/libFEXCore.dylib d9mt/d3d9.dll mullion/d3d12core.dll; do
    [ -s "$tree/$file" ] || return 1
  done
  [ -x "$tree/bin/wine" ] && [ -x "$tree/bin/wineserver" ] &&
    inventory "$tree" >"$WORK/hashes" && cmp -s "$WORK/hashes" "$manifest"
}

stage_components() {
  proto_step engine active "Checking components"
  if ! components_match "$ENGINE" "$MANIFEST"; then
    [ -d "$SOURCE/engine-arm64" ] && [ ! -L "$SOURCE/engine-arm64" ] || die "Missing component payload"
    cp -RP "$SOURCE/engine-arm64" "$WORK/engine"
    components_match "$WORK/engine" "$SOURCE/manifest-arm64.sha256" || die "Invalid component payload"
    replace "$ENGINE" "$WORK/engine"
    replace "$MANIFEST" "$WORK/hashes"
  fi
  proto_step engine "done" "Components verified"
}
