# PURE Blood v2 preview

I built this separate app for a side-by-side comparison of the updated launcher design. **I simulate the installation, saves, links, game, clock and updater in the window.** Play cannot start a real session. I use a new temporary tree for the filesystem demo. I don't read an existing install, invoke a backend script, contact a feed or write a diagnostic archive from the UI.

I keep all launcher code in Blood. I use Blood's own `ui` host for native windows, text, accessibility and drawing. The pinned upstream package compiles its platform sources, including Objective-C on Mac. I package only the resulting executable and resources.

## My local Mac build

I start in the repository root on Apple Silicon with macOS 15 or later, Xcode 27 selected, GitHub CLI and a Developer ID Application certificate with its private key. The simulated 0.3 installer still requires macOS 27. I use a separate bundle identifier, a temporary output directory and no update feed. I run this block in Bash or zsh. It stops before launch if signing fails. With multiple certificates I set `SWTOR_ON_MAC_SIGN_IDENTITY` to the exact Developer ID Application name first.

```sh
(
  set -eu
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
  blood build --dev -o "$exe"
  cp Info.plist "$app/Contents/"
  cp assets/*.png assets/*.ttf assets/*.txt assets/background.jpg "$res/"
  cp "$tools/THIRD-PARTY-NOTICES.md" "$tools/UNICODE-LICENSE.txt" "$res/"
  cp ../src/assets/launcher/Art/swtor-logo.png ../LICENSE ../release-notes/0.1.18.1.md "$res/"
  for n in 16 32 128 256 512; do
    sips -z "$n" "$n" assets/AppIcon.png --out "$icons/icon_${n}x${n}.png" >/dev/null
    sips -z "$((n*2))" "$((n*2))" assets/AppIcon.png --out "$icons/icon_${n}x${n}@2x.png" >/dev/null
  done
  iconutil -c icns -o "$res/AppIcon.icns" "$icons"
  identity="${SWTOR_ON_MAC_SIGN_IDENTITY:-}"
  if [ -z "$identity" ]; then
    identity=$(security find-identity -v -p codesigning | awk -F'"' '/"Developer ID Application: / {print $2}')
  fi
  case "$identity" in "Developer ID Application: "*) ;; *) exit 1 ;; esac
  codesign --force --options runtime --timestamp --sign "$identity" "$app"
  codesign --verify --deep --strict --verbose=2 "$app"
  printf 'Preview in %s\n' "$out"
  "$exe" --test-model
  open -n "$app"
)
```

I only use this build locally. For the image set I set `out` to the printed directory, then run the following from any directory.

```sh
exe="$out/SWTOR Blood Preview.app/Contents/MacOS/SWTORBlood"
"$exe" --render "$out/screens"
"$exe" graphics
```

I can replace `graphics` with any name in `src/pages.blood` or append one name to the render command. I use the same view to render all 38 states at 1100 × 700 points at 1× and 2× and at 760 × 540 at 1×. I keep those 114 images out of git.

## My comparison

1. I switch Ready to DirectX 12 and press Command-comma. In Graphics I check the selection, switch back to DirectX 9 and check VSync on and MetalFX off. I select 60 FPS and press Escape.
2. I click Play twice while a save is pending. I expect Starting once, then Running. I open Graphics and check the elapsed time continues. I close the drawer, click Show Game and check the focus notice. Command-E simulates exit. I expect Ready again.
3. I use Command-Page Down and Command-Page Up to cycle through fixtures. I use the arrow keys on tabs and Escape to dismiss details, confirmations and drawers. I try Reduce Motion and Reduce Transparency in Launcher. I use Command-Q to quit. I use Ctrl for Command on Linux.

I use the neutral crest and the 1600 × 1000 background from the updated launcher design. The artwork differs from the original 0.3 background. I still need a distribution rights review before release. I rasterize the SVG glyphs for `ui`, use the existing logo, and composite the artwork scrims before upload. I include Inter, Barlow Condensed, Blood and icon notices in `assets`. I see differences in Inter weight, text metrics and spacing, blur, shadows and the two-stop action gradient. I approximate motion with fades, hover feedback, a status pulse and the 46-bar waveform. I haven't matched spring travel, spinner timing, every line wrap or native window chrome. I use fixture copy and bundled patch notes. I haven't tested VoiceOver, system accessibility preferences or Metal rendering. I slow the clock timer to one second with motion off. I haven’t wired window occlusion to pause decorative ticks.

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

I passed check, lint, 16 tests, the Linux development build and the model demo. I compiled the Apple Silicon IR to arm64 Mach-O objects. I haven't linked the Mac UI host, built or signed the bundle on macOS, or run the commands above on a Mac.

I built the locked package headless on Linux. For actual rendering, Blood rejected the external UI package's access to my non-system WebGPU header. I staged the same locked package sources as local workspace members outside this checkout, removed external-source and callback grants from that copy of the manifest and used unchanged launcher sources. I used wgpu-native 29, FreeType, HarfBuzz and Vulkan. I checked 114 PNG dimensions and exercised the demo in Xvfb. Ctrl-Q exited cleanly. Destroying the X11 window externally with `xdotool windowclose` triggered a wgpu surface validation abort. I haven't verified window-manager close or a stock desktop Linux setup.

## Sandbox boundaries

* I test both selectors, focus, double Play during a save, failed saves, stale results and a second session with the UI scene and model. I use `--test-model` to exercise real files, ordered edits, launch checks and removal in a private temporary directory.
* I check the 0.3 settings, overlay, cursor, environment and Mac Driver keys. I use synthetic inputs for both hooks, a component, its manifest and the app identity. I test install, one legacy profile, repair, reset of selected prefix files, rollback and removal. I take both lock directories, hard-link the PID, reject symlinks, replace files atomically and undo successful writes in reverse on injected failure. Empty directories can remain. I don't implement descriptor-relative locking, recovery after process death, stale-owner recovery, full prefix replacement, engine acquisition, real identity verification or cache migration.
* I test the preloader's argument selection and renderer environment with simulated paths, DX12 availability, AC and battery. I request `FEX_FOLDCFGDISPATCH=1` only for game routes. The pinned FEX can ignore it. I recheck a simulated receipt against disk. I exercise child exit and cancellation with `printenv` and `sleep`. I haven't implemented native app activation, the attached server, signal forwarding, inherited game descriptors or process observation. I supply a synthetic attempt ID to the receipt. I omit the process environment’s attempt ID, optional app icon and heat log settings.
* I build an in-memory ZIP with counters only. With one-use consent I validate and rebuild v1 DX9 recipes, sort them, strip counters and padding and check for suspicious text. I exclude raw logs, shaders and journals. My text checks are heuristic. I haven't audited real account data or enabled export from disk.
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
