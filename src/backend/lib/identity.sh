# shellcheck shell=bash
BUNDLE_ID=cz.jandrly.swtoronmac.swtor
build_identity() {
  local contents=$WORK/identity/Contents icon=$APP/Contents/Resources/app.icns icon_key=""
  mkdir -p "$contents/Resources"
  if [ -f "$icon" ]; then
    cp "$icon" "$contents/Resources/app.icns"
    icon_key="<key>CFBundleIconFile</key><string>app.icns</string>"
  fi
  cat >"$contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundleDisplayName</key><string>$NAME</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSApplicationCategoryType</key><string>public.app-category.games</string>
<key>LSEnvironment</key><dict/>
<key>LSSupportsGameMode</key><true/>
<key>GCSupportsGameMode</key><true/>
$icon_key
</dict></plist>
EOF
}

stage_identity() {
  build_identity
  ensure_dir "$SOM/gamemode"
  replace "$IDENTITY" "$WORK/identity"
}

register_identity() {
  if [ -z "$ROOT" ] && [ -d "$IDENTITY" ] && [ "$(uname -s)" = Darwin ]; then
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$IDENTITY" >/dev/null || true
  fi
}

verify_identity() {
  safe_path "$IDENTITY"
  build_identity
  inventory "$IDENTITY" >"$WORK/installed" && inventory "$WORK/identity" >"$WORK/expected" &&
    cmp -s "$WORK/installed" "$WORK/expected" || die "Repair the Game Mode bundle"
}
