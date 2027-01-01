# shellcheck shell=bash
# Fixture group stage (scripts/test-fixtures.sh only): build.sh --stage-only makes the tree that the
# portable groups test on Linux. Here it is made again and held against the built app: every staged
# file is the app's byte for byte (the .so files but for their signatures, VERSIONS but for the SDK
# and the source tree), and the app has nothing more than what is compiled or signed. The control:
# one changed byte, a missing and an extra file are each named. Sourced; check, macho_same and the
# counters come from lib.sh.

# fx_stage_diff <staged> <app>: a line for each file that isn't as it should be
fx_stage_diff() {
  local f
  ( cd "$1" && find . ! -type d ) | while IFS= read -r f; do
    case $f in
      *.so) cmp -s "$1/$f" "$2/$f" || macho_same "$1/$f" "$2/$f" ;;
      ./Contents/Resources/components-arm64/MANIFEST)
        cmp -s <(sed -E 's/^[0-9a-f]{64}(  .*\.so)$/signed\1/' "$1/$f") \
               <(sed -E 's/^[0-9a-f]{64}(  .*\.so)$/signed\1/' "$2/$f") ;;
      ./Contents/Resources/VERSIONS) [ "$(grep -v '^sdk \|^source ' "$1/$f")" = "$(grep -v '^sdk \|^source ' "$2/$f")" ] ;;
      *) cmp -s "$1/$f" "$2/$f" ;;
    esac && [ "$([ -x "$1/$f" ] && echo x)" = "$([ -x "$2/$f" ] && echo x)" ] || echo "differs: $f"
  done
  ( cd "$2" && find . ! -type d ) | while IFS= read -r f; do
    case $f in
      ./Contents/MacOS/SWTORonMac|./Contents/Frameworks/Sparkle.framework/*|./Contents/_CodeSignature/*|\
      ./Contents/Resources/helpers/hold-launcher|\
      ./Contents/Resources/Assets.car|./Contents/Resources/AppIcon.icns|\
      ./Contents/Resources/Art/dock-republic.icns|./Contents/Resources/Art/dock-revan.icns|\
      ./Contents/Resources/Art/dock-malgus.icns|./Contents/Resources/Art/dock-jadus.icns|\
      ./Contents/Resources/Art/dock-nihilus.icns|./Contents/Resources/Art/dock-lana.icns|\
      ./Contents/Resources/Art/dock-theron.icns|./Contents/Resources/Art/dock-rikan.icns|\
      ./Contents/Resources/Art/dock-sahar.icns|./Contents/Resources/Art/dock-nul.icns) ;;
      *) [ -e "$1/$f" ] || echo "not staged: $f" ;;
    esac
  done
}

# fx_stage <build.sh> <app> <folder>
fx_stage() {
  local buildsh=$1 app=$2 d=$3 t="$3/Test.app" version out
  mkdir -p "$d"
  version=$(sed -n 's/^version=//p' "$app/Contents/Resources/app.properties")
  FX_RC=0
  SWTOR_ON_MAC_VERSION="$version" "$buildsh" --stage-only "$t" >"$d/out.txt" 2>&1 || FX_RC=$?
  check "stage: build.sh --stage-only makes a tree ($FX_RC)" eval '[ "$FX_RC" = 0 ] && [ -f "$t/Contents/Resources/som.sh" ]'
  [ "$FX_RC" = 0 ] || { tail "$d/out.txt"; return; }
  local file
  for file in Art/swtor-background.jpg Art/wallpaper-{nihilus,jadus,lana,theron,rikan,sahar,nul}.jpg \
              Art/wallpaper-{revan,nihilus,jadus,lana,theron,rikan,sahar,nul}.mp4 \
              Art/swtor-logo.png Fonts/BarlowCondensed-Bold.ttf Licenses/LICENSE-onmac-kit.txt \
              Licenses/BarlowCondensed-OFL.txt Licenses/sparkle/LICENSE Licenses/SWTOR-on-Mac-LICENSE.txt; do
    check "stage: $file" test -s "$t/Contents/Resources/$file"
  done
  check "stage: the Old Republic tile uses the app icon" cmp -s "$app/Contents/Resources/AppIcon.icns" \
    "$app/Contents/Resources/Art/dock-republic.icns"
  for file in Art/dock-{revan,malgus,jadus,nihilus,lana,theron,rikan,sahar,nul}.icns; do
    check "stage: $file" test -s "$app/Contents/Resources/$file"
  done
  check "stage: launcher version" test "$("$app/Contents/MacOS/SWTORonMac" --version)" = "$version"
  out=$(fx_stage_diff "$t" "$app")
  check "stage: its files are the built app's, all but the compiled ones (${out:-no difference})" test -z "$out"
  echo >>"$t/Contents/Resources/som.sh"
  rm "$t/Contents/Resources/backend/wrapper-arm64.sh"
  echo >"$t/Contents/Resources/extra"
  out=$(fx_stage_diff "$t" "$app" | LC_ALL=C sort)
  check "stage: control: a changed, an extra and a missing file are named" test "$out" = "differs: ./Contents/Resources/extra
differs: ./Contents/Resources/som.sh
not staged: ./Contents/Resources/backend/wrapper-arm64.sh"
  FX_RC=0
  mkdir -p "$d/built.app/Contents/Resources" "$d/built.app/Contents/MacOS"
  echo keep >"$d/built.app/Contents/Resources/som.sh"
  "$buildsh" --stage-only "$d/built.app" >"$d/out.txt" 2>&1 || FX_RC=$?
  check "stage: never over a built app ($FX_RC)" eval '[ "$FX_RC" = 2 ] && [ "$(cat "$d/built.app/Contents/Resources/som.sh")" = keep ]'
}
