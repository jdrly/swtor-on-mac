# Building 0.3

I use my M5 Max for development builds and headless tests. I run
`scripts/verify.sh --scope full` to check the launcher with fixture components.
For the same Xcode 27 build as CI I run `SWTOR_ON_MAC_STANDIN=1 ./build.sh`.

On every pull request and on pushes to `main` and `0.3`, I run `lint` and the portable Bash 3.2
fixtures on GitHub's Linux runners. I require both to pass for `gate`. For public
releases and pin checks I can start the [Depot Mac build](../.depot/workflows/checks.yml)
manually with `workflow_dispatch` to check the app, model, previews and Mac fixtures. I keep
signing, notarization and publication on my Mac.

I use `scripts/stage-components.sh --standin <new-directory>` for an offline fixture.
Without that flag I download the pinned archives and verify their SHA-256 hashes
before unpacking them. I keep the downloads under `$SWTOR_ON_MAC_CACHE_DIR/downloads`.

I pin Wine `2ac12aa` (ntdll, Mac driver and d3dx9), Wine `eda3ccf` (kernel32
own-PID module snapshot fast path), FEX `a266c2b` (`NativeLeafCalls` Group 4:
`_wcsicmp`, `_stricmp`, `sinf`, `cosf`), d9mt `7be8ae5` and Mullion `ac664ff`
in [prebuilt.lock](../prebuilt.lock). I keep d9mt's licenses, notices
and private `d9mtmetal` bridge together under `components-arm64/d9mt/`.
I run `scripts/stage-components.sh --bundle <new-directory>` to stage the replacements
and `scripts/stage-components.sh --verify-release <new-directory>` to check them.

I can add a curated, metadata-only DX9 pipeline seed at
`src/d9mt/swtor-seed-common.d9mtstate` locally. I stage it under
`components-arm64/d9mt/` and record its SHA-256 in `MANIFEST`. I leave it
out of stand-ins. For a local component override I supply it in the override's
`d9mt/` directory. I can build without it ([ADR 0015](adr/0015-dx9-pipeline-seed.md)).

I check for tracked pipeline seeds in `scripts/verify.sh` and in the
`lint` job on every pull request. For a pinned bundle I can set
`SWTOR_ON_MAC_DX12_SEED` to a nonempty regular file outside the checkout.
I stage it as `mullion/swtor-dx12-seed.bin` under `components-arm64/`.
For a local component override I put it at that relative path inside
`SWTOR_ON_MAC_COMPONENTS_DIR` instead. I check the file against its SHA-256
in `MANIFEST` at release verification and Install. I install it under
`engine-arm64/mullion/` and verify it again at DirectX 12 launch. I quote its
`Z:` path in `d3d12.pipelineList` in Mullion's `session.conf`, even without a
frame limit. I record `dx12_pipeline_seed=none` or `bundled:<12 hex digits>`
in the launch receipt. I can build without either seed. I need a Mullion build
with pipeline list support to use the file.

I record the optional `d9mt/aarch64-windows/d9mt-prewarm.exe` from the same
driver build in `MANIFEST`. I install it beside a hard link to `d3d9.dll` in
`engine-arm64/d9mt/` and verify both with `manifest-arm64.sha256`. I use a C
compiler for the portable `backend-030` lease tests.

I check that the pinned ntdll, Mac driver, d3dx9, kernel32 and FEX archives name the same
Mach9 version and SHA-256 as the engine. I include the lock digest in the component
manifest and check it at Install and launch to keep Wine and its server compatible.
I accept relative Wine Mono links only to regular files inside `share/wine/mono/`.
I disable `mscoree` for `rundll32.exe` so new prefixes skip Mono installation.

For local development I can point `SWTOR_ON_MAC_COMPONENTS_DIR` at a complete
replacement tree with its own `VERSION` in the format of `prebuilt.lock`. I check
the `engine:` lines in `wine/{ntdll,macdrv,d3dx9,kernel32}/VERSION` and `fex/VERSION`
against that file, then bundle it as the lock Install uses to download Mach9.
I use `./build.sh --install` for a Developer ID build.
I keep Mach9’s `mmdevapi.dll`. Repair Engine replaces an older audio override with
the copy from the verified Mach9 archive.

Before installing or sharing a build I run
`scripts/eval-built-app.sh "dist/SWTOR on Mac.app"` on macOS. I verify the signature,
launcher symbols and component manifest, then run `cmd /c exit 0` with the bundled
replacements on a temporary copy of Mach9 and a fresh prefix. I use `--skip-wine`
for static checks alone. On Linux I skip signature and symbol checks too.
I use `--allow-standin` only for fixtures.

I use `scripts/test-sandbox.sh` with the official app installed and closed to check
the hook, repair and uninstall on copies of the original preloaders.

I write `prefix-arm64/mac-driver.reg` on Install, migration and prefix reset.
Before Play I check the prefix against `settings-03.conf` and `cursor-03.conf` and import any changes
with Wine. I set Retina, native fullscreen and keyboard position for the prefix,
keep the screen below the camera housing and enable raw mouse-look for both clients.
I pass the mouse speed to both games and enable d9mt profiling only for DirectX 9
with Debug Logging on. I clear the Steam overlay setting before starting Wine.
With Native Fullscreen on I enable `warn+nativefs` for both clients, even with Debug
Logging off.

I run `scripts/release.sh --no-release` to prepare the signed candidate. I keep
0.1.19 first in the update feed for macOS 26. I require macOS 27 for the second
item (0.3.x or 1.0.x).
After I test the candidate I record each result with
`scripts/release-receipt.sh gate release/<version> <name> pass|fail`. I require
`launcher-renders`, `d9mt-hash-debug`, `migration`, `rollback` and `game-identity`.
I run `scripts/release.sh` to verify the receipt and create the draft from those
same files.

I use `scripts/release.sh --dev` for both development builds (`X.Y.Z-dev.N`) and
release candidates (`X.Y.Z-rc.N`). I publish only the signed, notarized and stapled
DMG as a GitHub pre-release. Before building a public candidate I unset
`SWTOR_ON_MAC_COMPONENTS_DIR` and `SWTOR_ON_MAC_KIT_DIR` so I use the pinned
components and Launcher Kit. I add `--no-release` to keep the DMG local.

I keep both kinds of pre-release out of the feed. I start both counters
at 1 and stop development builds at 98999.
Sparkle orders `1.0.0-dev.1` (build `0.9999.9999.1001`) before `1.0.0-rc.1`
(build `0.9999.9999.100001`) and both before `1.0.0`.

## How I built 0.1.x

# Building and releasing

For day-to-day DirectX 9 and DirectX 12 development with local d9mt or Mullion trees, see
[docs/developing.md](developing.md).

- `scripts/build-d9mt.sh` builds d9mt (x86_64) at a pinned commit of
  [jdrly/d9mt](https://github.com/jdrly/d9mt) in a scratch clone into `prebuilt/d9mt`
  (Homebrew bash, mingw-w64, cmake, ninja, Xcode; an LLVM 15 build for macOS 26 via
  `D9MT_LLVM`): d9mt's `scripts/fetch-deps.sh` (dxbc-spirv at its pin with d9mt's patches),
  then a build from scratch every time. It is reproducible: `SOURCE_DATE_EPOCH` is the commit's
  time, and the same `D9MT_WORK` path gives the same `d3d9.dll`. (0.1.1's `winemetal.dll` is
  0.1.0's: the bridge's source is the same, and `SOURCE_DATE_EPOCH=1792149856` builds it byte
  for byte. 0.1.2's `d3d9.dll` is d9mt main `2a1bc00` built with `SOURCE_DATE_EPOCH=1792457826`,
  the time of `c3f46ce`, which has the same tree: byte for byte the file 0.1.2-dev.2 and dev.3
  were tested with. 0.1.4 pins main `b0d4597` and 0.1.6 main `b532e9c`, each built with its own
  commit time; from `8b22a99` on, `winemetal.so` must come from an LLVM built for macOS 26.0,
  `otool -l winemetal.so` showing minos 26.0, since d9mt #110's macOS 26 path is in it. The
  script sets `MACOSX_DEPLOYMENT_TARGET=26.0` itself and refuses an LLVM built for a newer
  macOS; d9mt's `scripts/build-llvm-unixside.sh` builds one for 26.0. From `b532e9c` to
  `1d33ea4` the bridge also had to report the AIR cache lineage 0.1.5.1
  (`build/bridge/air-codegen-id.txt`, d9mt ADR-0006), or the script stopped: another toolchain
  that changes the shader compiler's code would make every player recompile their shaders.
  From `f5439a6` on, the script records the AIR codegen id itself, `AIR_CODEGEN`, and
  `scripts/air-codegen-guard.sh` stops the build unless that file is one line and the line is,
  whole, the recorded id's with no lineage, or a later id's with the lineage of `AIR_LINEAGE`'s
  release. `scripts/build-d9mt.sh --check-air-codegen <file>` runs only that guard.)
- `build.sh` assembles `dist/SWTOR on Mac.app` with Sparkle and Mullion from the shared host cache
  (`SWTOR_ON_MAC_CACHE_DIR`, default `${XDG_CACHE_HOME:-$HOME/.cache}/swtor-on-mac`, managed by
  `scripts/cache-env.sh` with atomic locking, verified downloads, content-stamped deps and
  automatic `ccache` wiring for Wine/C builds). If I interrupt staging with Ctrl-C or TERM,
  I discard the partial output and release the locks held by that build. Plain `./build.sh` is ad-hoc signed for CI and
  fixture tests; flags are combinable: `--fast` restages only changed scripts and driver binaries
  when the launcher stamp (stored outside `.app` under `$SWTOR_ON_MAC_CACHE_DIR/stamps/`) matches
  and re-signs only changed Mach-Os plus the outer bundle; `--sign` signs inside-out with Developer
  ID + hardened runtime (failing loudly if the identity is absent); `--adhoc` opts into ad-hoc
  signing; `--install` copies to `/Applications` with Developer ID signing unless `--adhoc` (or
  `SWTOR_ON_MAC_ADHOC=1`) is set. `--stage-only <dir.app>` makes only what nothing compiles or signs,
  without Xcode, for the fixture groups on Linux. `scripts/restage-mac.sh` restages updated scripts and driver
  binaries directly into `/Applications/SWTOR on Mac.app` (or a target `.app`) with Developer ID
  signing and `codesign --verify --deep --strict`. Before signing, `build.sh` stops unless every
  bundled Windows binary has its folder's architecture (`scripts/check-pe-arch.sh`: x86_64, and
  i386 for `wine/i386-windows/winemac.drv`); `scripts/build-d9mt.sh`, `scripts/restage-mac.sh`
  and `scripts/verify.sh` run the same check. Needs Xcode 27 (macOS 27 SDK); the app runs on
  macOS 26 and later. The app's `Resources/VERSIONS` (in Collect Logs too) names its components
  and the source tree it was built from: `source <git tree id of HEAD> clean`, or `changed` when
  the working tree had changes, or `source unknown` outside a git checkout.
- `scripts/release.sh` signs a copy with the Developer ID (hardened runtime; the helpers get
  `allow-dyld-environment-variables`, the app and Sparkle no exceptions), builds the DMG,
  notarizes and staples it, and builds the Sparkle feed (`appcast.xml` with delta updates from
  the last 5 versions in `release/updates/`, checked by `scripts/check-appcast.swift`), then
  drafts the GitHub release (`--sign-only`, `--no-notarize`, `--no-release` for local runs
  and the release build; `--dev` for development builds). Before it builds a release, it checks
  the notes' title, summary and Discord invite (release-notes/README.md).
- I build the 0.3 launcher with Swift 6 and the Launcher Kit pinned in `kit.lock`. I verify the
  archive hash and its manifest on both platforms because Linux stages the same Barlow Condensed
  font and licenses. I can set `SWTOR_ON_MAC_KIT_DIR` for local work. The release script refuses it.
- I compile `src/AppIcon.icon` and the three `AppIcon.icon` documents under
  `src/assets/launcher/DockIcons/` separately with `xcrun actool`. Each has its own cache entry.
  I keep the Old Republic catalog and copy all four compiled icons to `Resources/Art/` for the
  Dock picker. `--stage-only` skips these compiled files.
- I run `scripts/render-launcher-kit.sh [output-directory]` against the built app. It builds the app
  if missing and checks eleven PNGs for size and content. I use `.cache/launcher-kit-previews/` by
  default. I keep the Depot build's `launcher-kit-previews` artifact for seven days.
- `scripts/build-winemac.sh` builds Wine's Mac driver (`winemac.so`, x86_64, and its PE sides
  `x86_64-windows/` and `i386-windows/winemac.drv`) from the sources the engine is built from
  (athei/wine at the commit athei/wine-build's release names, pinned sha256; configured like
  athei's build; the engine download pinned in `src/som.sh` for linking) with
  `patches/winemac-physical-keys.patch`, SWGL on Mac's `winemac-swgl-relative-mouse.patch` and
  `winemac-swgl-input-thread.patch` (unchanged copies), `winemac-swtor-mouse.patch`,
  `winemac-native-fullscreen.patch`, `winemac-metalfx-host.patch` and `winemac-app-icon.patch`, in that order, into `prebuilt/winemac`, together with an
  unpatched build: `scripts/winemac-compare.py` checks that one against the engine's own
  `winemac.so` and that the patches change only the keyboard and mouse functions, the native
  fullscreen, MetalFX host and app icon functions and the options; the PE sides are checked by their imports and
  sections. It also refuses if a patch hides the cursor by turning it off (`[NSCursor hide]`),
  which would cost Direct presentation (Xcode, Rosetta, Homebrew bison; llvm-mingw pinned as in
  athei's build). The build is reproducible (the PE sides without their debug info).

  To test the experimental MetalFX host, use the app’s Mac driver (keep Raw mouse-look,
  Game keys by keyboard position or Native fullscreen on). In a development build set
  `D9MT_METALFX=1` in `d9mt-ab.env`. The wrapper sets `SWTOR_METALFX_HOST=1` for `swtor.exe`.
  The driver also accepts `MetalFXHost=y` under the Mac Driver registry key for that game.
  Start in *Fullscreen (Windowed)* at desktop resolution and lower the resolution.
  For a lower-resolution launch the wrapper checks that the DX9 renderer settings request
  that mode and the saved dimensions match the game window. With a matching d9mt build,
  the image fills the screen with centered bars where needed. Set `SWTOR_METALFX_TRACE=1`
  for geometry changes in `wine.log`. There’s no Settings switch.

- `scripts/build-ntdll.sh` builds Wine's `ntdll.so` (the x86_64 unix side) from the same sources
  with `patches/ntdll-msync-alert-fd.patch`, `ntdll-foreign-thread-faults.patch` and
  `ntdll-msync-waits.patch`, in that order, into `prebuilt/ntdll`. CodeWeavers' msync port
  keeps a thread's msync alert index in the field Wine 11 keeps its alert file descriptor in,
  and a thread's exit closes it: every thread that did an alertable wait closes an unrelated
  file descriptor when it exits (a file, another thread's wineserver pipe, a kqueue); with
  msync the first patch leaves it alone, as athei/wine `12927acab0` does on another branch. The
  second is OmniTroid/wine#8, ported: a fault on a thread Wine didn't create (no TEB, such as
  Metal's completion queue) made the signal handler fault inside itself, so the process hung at
  full CPU with the fault lost; such a fault now gets its default action and is sent again, so
  it ends the process. The third leaves out msync's `__ulock_wake` call when a semaphore is
  released and no thread can be asleep on it: a process counts its own sleepers, and msync's
  reference count tells whether another process has the semaphore. It also moves the clock read
  of a wait with a relative timeout to where the wait is about to sleep. The build is
  configured as athei's `build-wine.sh` configures the engine (`--with-unwind`, unoptimized)
  against the engine's macOS 26.5 SDK (the Command Line Tools'), together with an unpatched
  build: `scripts/ntdll-compare.py` checks that one against the engine's own `ntdll.so`
  (exports, imports, libraries and the code of every function the same; the files differ in
  the linker's layout only) and that the patches change exactly the functions
  its `PATCHED_ONLY` names (`pthread_exit_wrapper`, the three fault handlers, msync's semaphore
  release and waits, and the patches' own helpers) and add an import of `raise`. The
  sources come from `.cache/`, a local copy (`WINE_SRC_CACHE`; the commit is on no branch of
  athei/wine any more) or codeload. The build is reproducible.

- `scripts/build-d3dx9.sh` builds Wine's `d3dx9_43.dll` (the x86_64 PE side; no process of the
  game loads the i386 one) from the same sources with `patches/d3dx9-fixed-copies.patch`,
  `d3dx9-clean-constant-tables.patch`, `d3dx9-counters.patch`, `d3dx9-equal-sets.patch` and
  `d3dx9-scene-scale.patch`, in that order, into
  `prebuilt/d3dx9`. The first copies parameter values and shader constants of the common sizes
  inline instead of calling `memcpy`; the second skips a shader's constant walk when nothing it
  reads changed since its last upload (the walk would upload nothing); the third adds a
  `D3DX9-COUNTERS` line a second with the effect calls' counts, written only when
  `WINE_D3DX9_COUNTERS=1` is set (a development build can put it in `d9mt-ab.env`); the fourth,
  with `WINE_D3DX9_SKIP_EQUAL_SETS=1` (the wrapper sets it for the game), leaves a parameter
  clean when a setter writes the value it already holds. A commit then skips uploading
  those unchanged values. The fifth reads `D9MT_SCENE_SCALE` at first effect creation. With
  a scale from 0.5 to 0.9, `SetVector` adjusts `renderTargetSize` and `screenSize` to d9mt's
  scene dimensions before comparing values when the supplied sizes match the backbuffer.
  It also adjusts `shadowDitherCinematicMutiplier` to disable shadow dither jitter and
  narrow the seven-tap shadow filter so spatial upscaling doesn't amplify the dither pattern.
  Both adjustments skip multisampling, backbuffers below 1280×720 and parameter block
  recording. Run `scripts/test-d3dx9-scene-scale.sh` for the C tests with ASan and UBSan.
  The DLL builds on Linux x86_64, not on a Mac:
  the DLL has no unix side, and the engine's PE side was built with llvm-mingw 20261006, whose
  Linux release the script pins (configure finds its `x86_64-w64-mingw32-gcc` and builds for the
  MSVC target, `-g -O2`, as the engine's). It needs a C compiler, make, flex, bison 3, python3,
  curl and xz. Together with it comes an unpatched build: `scripts/d3dx9-compare.py` checks that
  one against the engine's own `d3dx9_43.dll` (exports, imports and the code of every function
  the same: the instructions with their immediates and offsets, each address they use named by
  the symbol it falls in, a switch table by where its entries branch) and that the patches change only the functions they name and
  add only the imports of the counters (`GetEnvironmentVariableA`, `QueryPerformanceCounter`,
  `QueryPerformanceFrequency`). The build paths are mapped and the link time stamp is 0, so the
  build is reproducible (the DLL without its debug info).

`prebuilt/` holds the d9mt binaries, the Mac driver, `ntdll.so` and `d3dx9_43.dll`, so `build.sh` works from a fresh clone. Build outputs
(`dist/`, `release/`) are not committed; DMGs, deltas and `appcast.xml` are release assets.

## Releasing

Agents build, sign, notarize, check and publish every release on my Mac. The Developer ID
certificate, the notary credentials and Sparkle's EdDSA key exist only there. No workflow builds
a release or signs with the Developer ID; the Checks workflow's build is ad-hoc signed and goes
nowhere. Nobody approves a step or clicks anything once I've played the release
candidate. [ADR 0007](adr/0007-releases-from-the-maintainers-mac.md) has the reasons. Every release has
been built on my Mac, by agents since 0.1.2: no tag's run of the old Release workflow ever
finished.

1. **The release candidate.** The app at a commit of `main`, through the checks its changes call
   for (the fixture groups, `scripts/test-sandbox.sh`, the d9mt pin's checks; CONTRIBUTING.md,
   *Definition of Done*). I play it.
2. **The version PR.** `APP_VERSION` in `build.sh`, `release-notes/<version>.md` and the
   README's current version and *Pinned components* line, squash-merged into `main`. Its Checks
   run includes the d9mt pin check (below).
3. **The build**, in a clean checkout of the squash commit: `./build.sh`, then
   `scripts/release.sh --no-release`. It signs, notarizes and staples the DMG, builds the feed
   with deltas from the last five releases' DMGs in `release/updates/`, checks the feed with
   `scripts/check-appcast.swift` and applies every delta. It then writes the **receipt**,
   `release/<version>/RECEIPT` (`scripts/release-receipt.sh`): the version, build and channel, the
   source tree the app was built from (the `source` line of its `VERSIONS`: git's tree id and
   whether the working tree was clean), the notes' sha256 and the sha256 of the DMG, each delta
   and `appcast.xml`. No keys, user names or paths. I record each result with
   `scripts/release-receipt.sh gate release/<version> <name> pass` or `fail`, which first
   checks that the files are still the receipt's. Every `verify` checks the last entry for
   each gate. A failure blocks publication until I rerun that gate and record a pass.
   I can add `--require-gate <name>` to any `verify` command, once per gate, to catch missing
   results too.
4. **The checks of the DMG's own app**, without Wine: `codesign --verify --deep --strict`,
   `spctl` for the app and the DMG, `stapler validate`, the `Info.plist` keys and versions, the
   feed (`check-appcast.swift`, and it names the version), `som.sh status` in an empty sandbox
   and `scripts/test-btm.sh`.
5. **The binary-diff gate**, two comparisons of the DMG's app. Both have to pass.
   - Against the release candidate I played: every Mach-O file is byte-identical or differs only
     in its signature (compared after `codesign --remove-signature`), and d9mt's and Wine's
     Windows files (the DLLs and `.drv` files) are byte-identical. Any other file differs only in
     the version files (`Info.plist`, `app.properties`, `VERSIONS`), `Licenses/README.txt`,
     `Assets.car` (actool's output isn't reproducible) and what the version PR changed.
   - Against the last release's published app: a file differs only where the commits between the
     two releases changed it or what it is built from. The files from `prebuilt/` (d9mt, the Mac
     driver, `ntdll.so`, `d3dx9_43.dll`) are the committed ones byte for byte, Mach-O files up to their
     signature, and each changed script is its source at the squash commit.

   A file added, removed or changed anywhere else stops the release. The first comparison shows
   that the build being published is the one I played; the second, that nothing changed since
   the last release that the commits don't explain.
6. **Publish**, after `scripts/release-receipt.sh verify release/<version> --commit <squash commit>
   --notes release-notes/<version>.md` passes and the squash commit is on `origin/main`. Verify
   reads only and runs nothing of the commit: the files against the receipt's hashes, the DMG's
   name, the channel and the feed's versions against the receipt, an app built from a clean tree,
   and at the commit to be tagged the same source tree (a squash merge's equal tree passes),
   build.sh's `APP_VERSION` and the notes, and the notes file to upload. It fails before anything
   is uploaded. Then:
   `gh release create v<version> --target <squash commit> --latest --title "SWTOR on Mac <version>" --notes-file release-notes/<version>.md`
   with exactly the DMG, the deltas and `appcast.xml`. The tag this creates starts no build. The
   Site workflow runs on the published release and rebuilds swonmac.com.
7. **Verify.** `scripts/release-receipt.sh verify release/<version> --release v<version>`
   downloads the release's assets and compares them with the receipt, the same files with the
   same hashes, naming each one. Then check that `https://github.com/jdrly/swtor-on-mac/releases/latest/download/appcast.xml` names
   the new version, that the release is the latest, and that the Site run passed.

Changing the notes after the build doesn't rebuild anything. The change is a notes-only commit,
the feed's `<description>` (the notes as Markdown, in CDATA) is replaced with the new notes, and
the feed is checked again with `scripts/check-appcast.swift`. Its signatures cover the DMG and
the deltas, not the description, so they stay valid. `scripts/release-receipt.sh write
release/<version> release-notes/<version>.md` then writes the receipt again with the new feed and
notes; with the DMG and the deltas unchanged it keeps the gate runs. The release is published from
the notes' commit, whose tree may differ from the receipt's only in `release-notes/<version>.md`.

Development builds' `--dev` writes a receipt too (the DMG only) and verifies it against `HEAD`
before it creates the pre-release; so does the one-go `scripts/release.sh` below before its draft.

Development builds (`APP_VERSION` `X.Y.Z-dev.N`, on the `dev` branch):
`./build.sh && scripts/release.sh --dev`. It signs, notarizes and staples the DMG, then
creates the GitHub pre-release `v<version>` with the DMG and `release-notes/<version>.md`, and
no feed. The other modes refuse dev versions. `build.sh` stops on any version that isn't
`X.Y.Z`, `X.Y.Z.W` or `X.Y.Z-dev.N` with N from 1, in numbers without leading zeros.

Local development builds are numbered with the next release (for example `0.1.11-dev.909` while
`0.1.10` is the latest release), and stay on my Mac:
`SWTOR_ON_MAC_VERSION=0.1.11-dev.909 ./build.sh --install` (Developer ID signed by default; use
`./build.sh --fast --install` or `scripts/restage-mac.sh` for fast binary/script restaging), then
*Update to 0.1.11-dev.909* in the app. Any development DMG sent to the maintainer or players must
be signed, notarized and stapled via `scripts/release.sh --dev --no-release` (never an ad-hoc
`.zip` or `.dmg`). Its CFBundleVersion, `0.1.10.1909`, sorts above `0.1.10` and below
`0.1.11` (historically, `0.1.10-dev.909` mapped to `0.1.9.1909` over `0.1.9`).
To test a local Mullion build in a development build, pass `SWTOR_ON_MAC_MULLION_DIR=/path/to/mullion`
(refused for release builds; see [docs/developing.md](developing.md)).

`./build.sh && scripts/release.sh` also does everything in one go (sign, notarize, feed, a draft
release with the DMG, the deltas and the feed), without the gates above.

## d9mt pin

`scripts/check-d9mt-pin.sh` checks the pin against d9mt's own CI: `prebuilt/d9mt/VERSION` is the
`COMMIT` of `scripts/build-d9mt.sh`, that commit is on `jdrly/d9mt`'s `main`, and d9mt's `Checks`
workflow has a green run of exactly that commit (a push, a nightly run or a run by hand; a pull
request's run tests another tree and doesn't count). The Checks workflow runs it on every pull
request, the version PR's included. A pin older than d9mt's CI (before `45fcedb`)
passes with a note. Exit status 1 means the pin fails; 2 means GitHub didn't answer or d9mt's run
hasn't finished, which is no verdict: run it again.

`bb1072f`, d9mt main after jdrly/d9mt#304, is the driver of 0.1.18.1.
Since `aff5c3e` it adds:

- **MSAA resolves (#304):** a depth-stencil resolve folded into the pass that drew it stores both
  depth and stencil when either is stored. Mixed store actions, which Metal doesn't allow, corrupted
  whole blocks with Anti-Aliasing on High or Very High in 0.1.18. A resolve in a pass of its own
  keeps the samples, except at `Present`, and a colour resolve no longer folds into a pass whose
  shaders read its destination.
- **Present path (#300):** a drawable request that ended without a drawable for a frame is posted
  again at once while the window is visible, and `D9MT_PROFILE` or `D9MT_PRESENT_TRACE` logs a
  `DELIVERY` line.
- **Staging window (#301):** a submission signals only the bytes whose copies it contains, so a
  staging block isn't reused before the GPU has copied it. `D9MT_PROFILE` logs a `STAGING` line.

It does not change the AIR codegen: the bridge still reports `25fc2491…` with no lineage, as
0.1.8's to 0.1.18's did, so players keep d9mt's converted shaders and pipeline archives. Nothing
under `bridge/` or the AIR code changed, so `winemetal.so` and `winemetal.dll` are 0.1.18's files.

`aff5c3e`, d9mt main after jdrly/d9mt#298, was the driver of 0.1.18.
Since `5e29745` it adds:

- **A Metal shader cache for each game (#296, #298):** `<user cache>/d9mt/<exe>/com.apple.metal`
  instead of the folder every CrossOver app shares, set when `d3d9.dll` loads, before anything in
  the process can make Metal fix the shared one. At start d9mt removes Metal's usage index there
  once it reaches 768 KB. `D9MT_USE_DEFAULT_METAL_CACHE=1` turns this off.
- **Three changes of the `swtor` app profile (#298):** at most one submission a frame at
  `SetRenderTarget` and none at `EndScene`, the MSAA depth-stencil resolve folded into the pass that
  drew it (the colour resolve still fits there), and the depth discard at `Present` with MSAA too.
- **Partial depth clears inside the render pass** on depth textures the game also samples (#293,
  `inpassClear`, on in the `swtor` profile).
- **MetalFX and switches (#295):** scaled sizes never round below half, which MetalFX refuses (50 %
  with Retina Mode off), a fourth scaler slot, one warning when MSAA turns scene scaling off, and a
  narrower `D9MT_CLEAR_VISIT_CARRY` (off by default).
- An `swg` app profile with the generic defaults (#294), and build scripts that refuse unknown
  arguments and a driver of the wrong architecture (#299).

It does not change the AIR codegen: the bridge still reports `25fc2491…` with no lineage, as
0.1.8's to 0.1.17's did, so players keep d9mt's converted shaders and pipeline archives. Metal's own
cache starts empty in its new folder, so Metal compiles some shaders once more.

`5e29745`, d9mt main after jdrly/d9mt#292, was the driver of 0.1.17.
Since `2b73bb9` it adds:

- **Direct MetalFX 3D scene scaling (`D9MT_SCENE_SCALE`, #290, #292):** renders only the 3D scene
  at the chosen scale factor (`0.75`, `0.67`, `0.50`) and runs `MTLFXSpatialScaler` directly into
  the native-resolution backbuffer before UI draws (eliminating intermediate 4K copies, wasted
  4K clears, and scaled depth-stencil stores), with separate scene and present scaler pools and
  managed host aspect-fit presentation (#249, #283, #288).
- **Residency and memory lifetime fixes (#272, #285, #292):** keeps buffer host memory mapped
  until residency snapshots retire (shipped in 0.1.12.1), fences residency removals on the exact
  prior submitted serial, bounds shadow-backing demand, and fixes `LockRect` readback sizing for
  plain bump surfaces (#255).
- **Optional overlay, CS, and pacing switches:** performance overlay (#264, #286, with `g_pso_lock`
  read lock in #292), `D9MT_CS_CONSTANTS` (#274, #292), `D9MT_CS_QUEUE_WAKE` (#271, #292),
  `D9MT_PROFILE=0` gate fix (#292), and split `STATS`/`ELIG` diagnostics (#281).

It does not change the AIR codegen: the bridge still reports `25fc2491…` with no lineage, as
0.1.8's to 0.1.12's did, so players keep the shaders 0.1.8 to 0.1.12 compiled.

`2b73bb9`, d9mt main after jdrly/d9mt#229, was the driver of 0.1.12.
Since `99fb1f0` it adds:

- one more field of the `swtor` app profile (default off, with a 0/1 environment override):
  - opt-in shadow-visit reordering with lazy shadow-map renaming (d9mt ADR-0009; pool cap
    `D9MT_SHADOW_POOL_SIZE`, default 12; `generic` stays off), `reorderShadowVisits`,
    `D9MT_REORDER_SHADOW_VISITS`, #229.

It does not change the AIR codegen or the bridge (`bridge/`): the bridge reports `25fc2491…` with
no lineage, as 0.1.8's to 0.1.11's did, so players keep the shaders 0.1.8 to 0.1.11 compiled. It
changes only the driver (`d3d9.dll`); `winemetal.so` and `winemetal.dll` are byte for byte
0.1.11's (and 0.1.10's).

`99fb1f0`, d9mt main after jdrly/d9mt#226, was the driver of 0.1.11. Since `b195bc2` it added:

- three more fields of the `swtor` app profile (eight of its nine fields now differ from `generic`,
  each with a 0/1 environment override):
  - the auto depth-stencil discarded at `EndScene` and `Present` while every window starts with a
    full clear of it (C7; guarded, turns off for the session on the first miss),
    `discardDepthAtPresent`, `D9MT_DISCARD_DEPTH_AT_PRESENT`, #223;
  - a render pass whose draws neither test nor write depth or stencil leaving its depth-stencil out
    (C8; with the attachment optimization, when the pass has a colour target, no depth/stencil clear,
    no occlusion query and no pixel shader writing depth; `STATS` adds `dsDrop`),
    `dropUnusedDepthAttachment`, `D9MT_DROP_UNUSED_DEPTH_ATTACHMENT`, #225;
  - shader constant and spec data uploads packed in their rings at 16 bytes instead of 256 (C10;
    fixed-function, clip-plane and vertex-blend buffers stay at 256; `STATS` adds
    `upSpec`/`upSpecKiB` and `upWrap`), `constUploadAlign16`, `D9MT_CONST_UPLOAD_ALIGN16`, #226;
- on the generic path, a vertex shader with relative addressing no longer reads another draw's
  constants when it reads a register directly past the ones the game set, #224.

None of them changes the AIR codegen or the bridge (`bridge/`): the bridge reports `25fc2491…` with
no lineage, as 0.1.8's to 0.1.10's did, so players keep the shaders 0.1.8 to 0.1.10 compiled. All
four change only the driver (`d3d9.dll`); `winemetal.so` and `winemetal.dll` are byte for byte
0.1.10's.

`b195bc2`, d9mt main after jdrly/d9mt#222, was the driver of 0.1.10. Since `9b64581` it added:

- an app profile of SWTOR's own, which an exe named `swtor.exe` selects (d9mt ADR-0008), #212.
  Every other exe selects the generic one; `D9MT_APP_PROFILE=swtor` or `generic` overrides the
  exe's choice, for tests and A/Bs. Five fields of the profile differ for SWTOR, and each has a
  0/1 environment override:
  - static buffers mapped directly on every memory profile, `D9MT_STATIC_BUFFERS_DIRECT`, #218;
  - a depth/stencil clear drawn in a viewport inside the open pass, `D9MT_INPASS_CLEAR`, #219;
  - the open pass kept across a visit that only clears other targets,
    `D9MT_KEEP_PASS_OVER_CLEAR_VISIT`, #220;
  - a pixel shader's Metal library made when a draw or the state cache's prewarm first asks for
    it, instead of at the shader's creation (C5; its SM3-to-IR step still starts at creation),
    `D9MT_PS_PREFETCH=1` gives the old behaviour, #221;
  - flushes capped at strong hints (C4), `D9MT_FLUSH_CAP=0` turns the cap off, #222. Settings'
    *Fewer GPU Batches*, which set the same cap, is gone in 0.1.10 (docs/settings.md);
- a sampler's `D3DSAMP_MIPMAPLODBIAS` applied on Apple10 GPUs (M5), which every Mac dropped;
  `D9MT_SAMPLER_LOD_BIAS=0` turns it off, #215;
- a Lock that syncs the CS thread for queued draws even when an older GPU use retires during the
  check, #217;
- a TIMESTAMPFREQ query's `GetData` that stays `S_OK` on the first call, #213;
- `SCREEN-INFO` in an ordinary log, without Debug Logging, #211, and the texture kind warning
  naming the bound texture's size, mip levels and format, #210;
- `D9MT_RT_SAMPLE`, off unless set: a sampler of the render thread's time by module, #216;
- a STATS counter of the Locks that wait and the hash suite's `unlimited` memory profile, #214,
  and the GPU gates' bench set, #207.

None of them changes the AIR codegen: the bridge reports `25fc2491…` with no lineage, as 0.1.8's
and 0.1.9's did, so players keep the shaders 0.1.8 compiled. #221 and #222 change only the driver
(`d3d9.dll`). #215 changes the bridge's Metal side
(`winemetal_unix.c`, `winemetal.h`), which is outside the id; `winemetal.dll` is byte for byte
0.1.9's.

`9b64581`, d9mt main after jdrly/d9mt#206, was the driver of 0.1.9. Since `f5439a6` it added:

- Metal's pipeline archive written at the bridge's DLL detach, before Wine's exit kill, instead
  of only from `atexit` inside it, so a session's archive loads at the next start; and Metal's
  leftover `*.metallib` temporaries older than 600 s removed from the archive folder, #196;
- indexed triangle fans drawn as triangle lists, #197;
- the CS command that only reached a stub no longer sent, #192;
- PACE's d9mt share measured as per-device outer-entry time, #201, and the STATS window's
  StretchRect and ColorFill counters read under the device lock, #205;
- `D9MT_DIAG_BURN_US`, off unless set: a CPU cost of known size per Present, the control for a
  speed guard, #203;
- profiler counters and the per-function profiler build, #193, #202, #204 and #206, which run
  only with `D9MT_PROFILE` or in a profiler build, and the hash suite's profile variant, #195.

None of them changes the AIR codegen: the bridge reports `25fc2491…` with no lineage, as 0.1.8's
did, so players keep the shaders 0.1.8 compiled. #196 changes the bridge's Metal side
(`winemetal_unix.c` and the PE side's `DllMain`), which is outside the id. `AIR_LINEAGE` stays
0.1.8: a later id would have to carry back to 0.1.8's cache, the one players have.

`f5439a6`, d9mt main after jdrly/d9mt#190, was the driver of 0.1.8, the one release that changes
the AIR codegen on purpose. Since `1d33ea4` it added:

- the AIR target per macOS, #167: AIR 2.8 and Metal 4.0 on macOS 26, AIR 2.9 and Metal 4.1 on
  macOS 27 and later, in the bitcode and in the container. `D9MT_AIR_LEGACY=1` writes 0.1.7's
  fields, as a support switch;
- dxbc-spirv at `76236b82` with four d9mt patches, #168;
- the pixel shader function chosen by each draw's `D3DSHADE_FLAT`, #169;
- Apple's position-invariance form for SM3 vertex shaders, #172;
- the fixed-function batch, #173: a flat fragment shader, DXVK's fog, clip plane and
  DOTPRODUCT3 fixes, the fixed-function vertex shader compiled with `-fpreserve-invariance`, and
  cube and volume textures in fixed-function stages;
- Metal's pipeline archives in a folder per AIR identity and AIR target, #174;
- `D9MT_DEPTH_BIAS_VS=1`, #175, off by default: the constant depth bias applied in the vertex
  shader on float depth formats;
- `D3DRS_FILLMODE` sent to Metal, so a wireframe draw is a wireframe, #165;
- d9mt's own CI and test scripts, #160 and #176 to #190. None of them changes the driver's or
  the bridge's code. #181 lists the codegen's files in byte order in the bridge's build, so the
  AIR codegen id no longer depends on the locale of the shell that starts the build.

#167, #168 and #172 changed the AIR codegen, so the bridge reports a new id, `25fc2491…`, with no
lineage: every player's shaders recompiled once after the update to 0.1.8. #175 changes no codegen
and is off by default. Metal's pipeline archives are rebuilt too, and #174 deletes the folders
earlier versions left behind on the first start; a folder that a running game still holds stays
until that game has ended. `scripts/build-d9mt.sh` records the id in `AIR_CODEGEN` and stops a
build that reports another one (above), because a second new id would make every player
recompile again. The id doesn't depend on my Mac: GitHub's hosted runner and a rented M1, each
with Xcode 27.0 and its own LLVM 15.0.7 from d9mt's recipe, build the same one.

`1d33ea4`, d9mt main after jdrly/d9mt#155, was the driver of 0.1.7. Since `73511be` (#125, a
StretchRect sub-rect resolved at its offset) it added the GPU-fault fixes #133, #135 to #137, #147, #148
and #151, the DXVK hang fixes #138 and #139, the anti-aliasing compression fix for M1–M4 #140, the
pipeline descriptor changes #156 and #157, and the diagnostics #134, #141, #154 and #155. The bridge
changed, but its AIR codegen id was still `38243f7b…` (lineage 0.1.5.1), so players kept 0.1.6's
shader cache. #156 and #157 changed how render pipelines are described to Metal, so Metal's own
pipeline archive missed once for those pipelines. `b532e9c`, main after jdrly/d9mt#122, keeps
the shaders players compiled with 0.1.5.1 on macOS 27 (#122: the AIR cache keyed on the shader
compiler's code, with 0.1.5.1's cache adopted; AIR codegen id `38243f7b…`, lineage 0.1.5.1). It
brings shaders
tagged with the AIR version macOS 26 accepts (#110), textures sampled before their first write
read as empty (#105), a GPU hang ends the game (#53), the per-draw vertex copy clamped from the
first vertex (#57), the GPU canary on every present and at most every 250 ms otherwise (#67), and
the default-off A/B switches `D9MT_PSO_ASYNC_FLUSH` (#114), `D9MT_FLUSH_CAP` (#113) and
`D9MT_COMPILE_MAXCONC` (#117). Before them came the frame cap `D9MT_FPS_CAP` (#47), the present
path's drawable kept until the GPU is done with it (#26), the PSO key changes (#32 to #34, #40;
the state cache's mapping version 4), the state cache journal (#35), and fixed-function and
argument-table fixes (#37, #38). Issue and pull request numbers are in
[jdrly/d9mt](https://github.com/jdrly/d9mt).

## Mullion pin

`build.sh` downloads Mullion, the DirectX 12 driver, from my fork
[jdrly/mullion](https://github.com/jdrly/mullion) and bundles it into
`Contents/Resources/mullion/` (signed and notarized with the app; `SWTOR_ON_MAC_MULLION_DIR`
overrides it for local development builds and is refused for release builds). The fork's SWTOR
workflow builds every commit pushed to the `swtor-on-mac` branch and publishes it to the
`swtor-builds` pre-release as `mullion-swtor-<commit>.tar.xz`, with a `VERSION` file (the
`git describe` line, `commit:`, `codegen:`, the toolchain and the run). The pin is the
`MULLION_*` block of `src/som.sh`: `MULLION_COMMIT`, `MULLION_TITLE`, `MULLION_URL`,
`MULLION_API_URL`, `MULLION_SIZE` and `MULLION_SHA256` (the workflow's summary prints them), plus
`MULLION_FILES` when the archive's files change. A new pin is a pull request of its own, with the
notices line in `THIRD_PARTY_NOTICES.md` and the README's *Pinned components*.

`scripts/check-mullion-pin.sh` checks it: the URL and title name the commit, the commit is on
the fork's `swtor-on-mac`, the asset at `MULLION_API_URL` has that name, size and sha256, and the
fork's SWTOR workflow has a green push run of exactly that commit. The Checks workflow runs it on
every pull request. Its exit statuses are the d9mt pin's. Both `build.sh` and `som.sh` also refuse
a pinned bundle whose `VERSION` names another commit than `MULLION_COMMIT`.

Releases 0.1.18 and 0.1.18.1 pin the fork's `376c6da` (jdrly/mullion#139 and #140). #139: the keys
of converted shaders name the GPU by its model instead of an ID macOS gives anew at every restart, a
pipeline the archives don't have compiles outside the archive lock, Metal's usage index is removed
at startup from 768 KB, a predicated command list run twice in one call waits for its predicate each
time, and a resize to the same size keeps the MetalFX scaler. #140: the `swtor_RC2.exe` profile turns
`d3d12.immediateMarkers` and the new `d3d12.reportUMA` off (`MULLION_CONFIG` turns either on again),
and `TRANSFER` and `HITCH` name more causes and count GPU time that settles late. The shader converter
is unchanged from `f52b91e` (`codegen 4e3ece09bd25`, `airconv 123`), but the new keys make the first
start convert the game's shaders once more.

Release 0.1.17 pinned the fork's `dcaa47a` (jdrly/mullion#138: pass-level parallel MetalFX 3D scene
scaling `MULLION_SWTOR_SCENE_SCALE` with typeless RT/DS matching and lock-free candidate lookup,
lossless depth/color compression fixes, `MULLION_D3D12_ASYNC_ARCHIVE` and
`MULLION_D3D12_QUEUE_RESIDENCY` enabled by default in the `swtor_RC2.exe` profile, ColorSync and
autorelease leak fixes, and an opt-in working-set allocation guard for 8 GB Macs,
`MULLION_D3D12_LIMIT_ALLOCATIONS=1`, off by default; shader converter unchanged from
`f52b91e`, `codegen 4e3ece09bd25`, `airconv 123`).

Release 0.1.12 pinned the fork's `6ef43e2` (jdrly/mullion#63: diagnostics-only `MULLION-LATE-FENCE:`
lines for fence waits past `MULLION_LATE_FENCE_MS`, default 150 ms, `0` disables; shader converter
unchanged from `f52b91e`, `codegen 4e3ece09bd25`, `airconv 123`).
