# PURE Blood v2 comparison build

**I use the real 0.3 installation when I open this app normally on macOS.** Settings, Play, installation, repair and maintenance can change the same files as the main app. I quit the other launcher first. Removing the comparison app leaves those changes in place.

I use `--preview` for isolated UI comparisons. That mode simulates operations and keeps icon choices in memory. Rendering, Linux launches and the model demo also stay isolated.

## My local Mac build

I start at the repository root on Apple Silicon with macOS 27, Xcode 27 selected, GitHub CLI and a Developer ID Application certificate with its private key. With multiple certificates I set `SWTOR_ON_MAC_SIGN_IDENTITY` to the exact identity first. I quit any running Blood preview. I run this block in Bash or zsh.

I use the standard signed build in `dist` to stage the matching backend, signed helpers, components and licenses. I copy only the resources I need. The preview has its own executable, bundle ID and Dock icon. This block only replaces `/Applications/SWTOR Blood Preview.app` and leaves the previous preview in the printed directory.

```sh
(
  set -eu
  unset SWTOR_ON_MAC_STANDIN SWTOR_ON_MAC_ADHOC SWTOR_ON_MAC_ROOT SWTOR_ON_MAC_DRY_RUN
  identity="${SWTOR_ON_MAC_SIGN_IDENTITY:-}"
  if [ -z "$identity" ]; then
    identity=$(security find-identity -v -p codesigning | awk -F'"' '/"Developer ID Application: / {print $2}')
  fi
  case "$identity" in "Developer ID Application: "*) ;; *) exit 1 ;; esac
  export SWTOR_ON_MAC_SIGN_IDENTITY="$identity" SWTOR_ON_MAC_VERSION=0.3.0-dev.3
  ./build.sh --sign
  cd blood-launcher
  tools="$HOME/.cache/blood/mac-0.0.25"
  mkdir -p "$tools"
  (
    cd "$tools"
    archive=blood-0.0.25-macos-arm64.tar.gz
    gh release download v0.0.25 -R anomalyco/blood -p "$archive" --skip-existing
    echo "d480f13c805a11a829297fd5dcc9cb0cef71fbcbbacae87725dd3edaabdbe566  $archive" | shasum -a 256 -c -
    tar xzf "$archive"
  )
  export PATH="$tools:$PATH" BLOOD_JOBS=4
  blood --version
  blood pkg fetch
  blood check
  blood lint
  blood test
  out=$(mktemp -d "$HOME/Library/Caches/swtor-preview.XXXXXXXX")
  app="$out/SWTOR Blood Preview.app"
  exe="$app/Contents/MacOS/SWTORBlood"
  res="$app/Contents/Resources"
  icons="$out/AppIcon.iconset"
  mkdir -p "$app/Contents/MacOS" "$res" "$icons"
  blood build --dev -o "$out/SWTORBlood"
  "$out/SWTORBlood" --make-icons "$out/icons"
  install -m 755 "$out/SWTORBlood" "$exe"
  source_dir="../dist/SWTOR on Mac.app/Contents/Resources"
  for item in backend components-arm64 helpers scripts Licenses prebuilt.lock som.sh collect-logs.sh session-report.sh app.properties VERSIONS; do
    ditto "$source_dir/$item" "$res/$item"
  done
  test ! -e "$res/components-arm64/STANDIN"
  test -x "$res/backend/main.sh"
  test -x "$res/collect-logs.sh"
  test -x "$res/helpers/hold-launcher"
  cp "$out"/icons/icon-*.png "$res/"
  cp Info.plist "$app/Contents/"
  cp assets/*.png assets/*.ttf assets/*.txt assets/background.jpg "$res/"
  cp "$tools/THIRD-PARTY-NOTICES.md" "$tools/UNICODE-LICENSE.txt" "$res/"
  cp ../src/assets/launcher/Art/swtor-logo.png ../LICENSE ../release-notes/0.1.18.1.md "$res/"
  for n in 16 32 128 256 512; do
    sips -z "$n" "$n" "$res/icon-republic.png" --out "$icons/icon_${n}x${n}.png" >/dev/null
    sips -z "$((n*2))" "$((n*2))" "$res/icon-republic.png" --out "$icons/icon_${n}x${n}@2x.png" >/dev/null
  done
  iconutil -c icns -o "$res/AppIcon.icns" "$icons"
  codesign --force --options runtime --timestamp --sign "$identity" "$app"
  codesign --verify --deep --strict --verbose=2 "$app"
  "$exe" --test-model
  target="/Applications/SWTOR Blood Preview.app"
  printf 'Build and backup directory: %s\n' "$out"
  if [ -e "$target" ]; then mv "$target" "$out/previous.app"; fi
  ditto "$app" "$target"
  codesign --verify --deep --strict --verbose=2 "$target"
)
```

I use this local build for comparison only. To start in **simulation**, I run the following command.

```sh
open -n "/Applications/SWTOR Blood Preview.app" --args --preview launcher
```

I can replace `launcher` with `shaders` or any name from `src/pages.blood`. I test keyboard navigation with Command-comma, arrow keys and Escape. I switch DX12 back to DX9, check VSync and MetalFX, choose 60 FPS and click Play twice. I check the elapsed time under Graphics. Command-E simulates exit. Command-Page Down and Command-Page Up cycle fixtures. I use Ctrl on Linux.

To render without launching a session I use the following commands.

```sh
exe="/Applications/SWTOR Blood Preview.app/Contents/MacOS/SWTORBlood"
out=$(mktemp -d)
"$exe" --render "$out"
"$exe" --render "$out" launcher
"$exe" --render "$out" shaders
```

## What I check on the Mac

* I open the bundle normally for live mode. I switch among the four full-size picker tiles under Settings > Launcher and relaunch. I expect the saved `LauncherDockIcon` choice to return. My icon generator fits the artwork to 824 × 824 inside a 1024 × 1024 canvas with a soft shadow. I use the same Republic output for the ICNS and the default runtime icon.
* I check the drawer, tabs, switches, status, progress and confirmations on a ProMotion display. I use the Blood UI host's display link with an 8 ms active poll and a distant-future wait at rest. The host puts an NSVisualEffectView behind the window. I expose it through the drawer region. I check the opaque fallback with Reduce Transparency, and compare Launcher Animations off with macOS Reduce Motion. I verify frame pacing and idle CPU in Instruments.
* I compare status, Retina Cursor Size and DX9 Performance Overlay with 0.3. I spawn the bundled `backend/main.sh` directly from Blood with a pipe for protocol 1. In this branch `som.sh` is the background-item diagnostic shim. I open the official app through NSWorkspace only after the backend authorizes its exact path, finishes and exits successfully. During a shader pass I expect Optimizing shaders, streamed progress and a Skip button that signals the current request via `SWTOR_PREWARM_SKIP`. I use `collect-logs.sh` directly for Collect Logs and pass optional recipe consent once.
* I keep all launcher-owned runtime source in Blood. I use its built-in Objective-C selectors and the locked UI package's platform host. I reuse the 0.3 backend and hooks. The model experiments below stay separate. I haven't connected Sparkle or the preview links, including Get SWTOR and Open Game Folder, tested VoiceOver, or confirmed native window behavior, Dock presentation, live operations or timing on Apple hardware. I check running apps by bundle and executable name. I retry temporary Play refusals without repairing, pause motion while inactive and check for a delayed session for another minute after losing it. I can miss a game with only a temporary executable alias. I still need artwork rights review before distribution.

## What I verified on Linux

With Blood 0.0.25, Clang 21 and LLD available, I run the following from `blood-launcher`. I keep the compiler, workspaces and caches under `~/.cache/blood`. I use `BLOOD_CC` to select Clang if needed.

```sh
export BLOOD_JOBS=4
out=$(mktemp -d)
blood pkg fetch
blood check
blood lint
blood test
blood build --dev -o "$out/preview"
"$out/preview" --test-model
blood build --target macos-arm64 --dev --emit ir -o "$out/mac.ll"
mkdir "$out/objects"
(cd "$out/objects" && clang -target arm64-apple-macos15 -Wno-override-module -c "$out"/mac.ll/*.ll)
```

I passed check, lint, 21 tests, the Linux development build and the model demo. I compiled the Apple Silicon IR to arm64 Mach-O objects. I haven't linked the Mac UI host, built or signed the bundle on macOS, or run the commands above on a Mac.

I built the locked package headless on Linux. For actual rendering, Blood rejected the external UI package's access to my non-system WebGPU header. I staged the same locked package sources as local workspace members outside this checkout, removed external-source and callback grants from that copy of the manifest and used unchanged launcher sources. I used wgpu-native 29, FreeType, HarfBuzz and Vulkan. I checked 120 PNG dimensions and exercised the demo in Xvfb. Ctrl-Q exited cleanly. Destroying the X11 window externally with `xdotool windowclose` triggered a wgpu surface validation abort. I haven't verified window-manager close or a stock desktop Linux setup.

## Isolated model tests

* I test both selectors, focus, double Play during a save, failed saves, stale results and a second session with the UI scene and model. I use `--test-model` to exercise real files, ordered edits, launch checks and removal in a private temporary directory.
* I check the 0.3 settings, overlay, cursor, environment and Mac Driver keys. I use synthetic inputs for both hooks, a component, its manifest and the app identity. I test install, one legacy profile, repair, reset of selected prefix files, rollback and removal. I take both lock directories, hard-link the PID, reject symlinks, replace files atomically and undo successful writes in reverse on injected failure. Empty directories can remain. I don't implement descriptor-relative locking, recovery after process death, stale-owner recovery, full prefix replacement, engine acquisition, real identity verification or cache migration.
* I test the preloader's argument selection and renderer environment with simulated paths, DX12 availability, AC and battery. I request `FEX_FOLDCFGDISPATCH=1` only for game routes. The pinned FEX can ignore it. I recheck a simulated receipt against disk. I exercise child exit and cancellation with `printenv` and `sleep`. I leave the attached server, signal forwarding and inherited game descriptors to the existing backend. I supply a synthetic attempt ID to the receipt. I omit the process environment’s attempt ID, optional app icon and heat log settings.
* I build an in-memory ZIP with counters only. With one-use consent I validate and rebuild v1 DX9 recipes, sort them, strip counters and padding and check for suspicious text. I exclude raw logs, shaders and journals. My text checks are heuristic. I haven't audited real account data. The live build delegates export to the bundled collector.
* I test update tickets, cancellation, progress, acknowledgement, postponement and single use of the install and resume replies. I simulate success in the window. I haven't persisted update preferences or verified signed feeds, installed versions, quit handling with a staged update or a real restart.

## Why I stopped two integration paths

**Sparkle.** I can reproduce the first failure with this `package.blood` and a `reply.blood` containing only `namespace probe` in an empty directory.

```blood
Package {
    name: "probe"
    deps: [Dep { name: "objc", source: .Blood, allow_ffi: true }]
}
```

I run `blood pkg lock` and `blood check`. Blood 0.0.25 rejects `objc.add_method_to` at `class_builder.blood:197` because an external dependency cannot hold `std.Unsafe`. With the release's `pkg/objc` as a local workspace member and `source: .Blood` removed, I get a second failure with this `reply.blood`.

```blood
namespace probe
pub fn retain_reply(reply: objc.BlockRef<fn(i64) -> ()>) -> objc.ObjcBlock<fn(i64) -> ()> needs { objc.BlockRuntime } {
    objc.block_clone(reply)
}
```

I get `expected objc.ObjcBlock<fn(i64) -> ()>, found objc.BlockRef<fn(i64) -> ()>`. I need a supported way to keep an incoming reply block alive after the method returns and invoke it once on the main thread. I haven't connected the policy to a Sparkle user driver or delegate.

**Preloader recovery.** I compiled a minimal `pub fn main() -> u8 { 77 }` to arm64 Mac IR, assembled it with Clang and linked a Mach-O probe with `ld64.lld` and dynamic lookup. I never executed it. I used two distinct synthetic originals in a disposable tree and exercised the existing 0.3 hook functions. Install and ordinary repair kept both backups. After I substituted the probe for one live hook, repair accepted it as stock. The first backup's SHA-256 prefix changed from `f8c73ff9` to `b35555ad`. Uninstall restored the probe. The second stayed `a1ac3461`. I cannot guarantee a return to stock while older clients accept this file type. I keep compiled hooks out of the installation. I haven't established compatibility with all previous clients or a safe migration path.
