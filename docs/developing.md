# Developing SWTOR on Mac

How to build, modify and test SWTOR on Mac for both renderers — DirectX 9 on
[d9mt](https://github.com/jdrly/d9mt) (macOS 26.0+) and the experimental DirectX 12 client
(`swtor_RC2.exe`) on [Mullion](https://github.com/jdrly/mullion) or Apple's D3DMetal
(macOS 26.4+) — from one checkout.

For reproducible prebuilts, pins and releasing see [docs/building.md](building.md). For the
sandbox and fixture test suites see [docs/testing.md](testing.md). For the design contract behind
DirectX 12 in releases and bundled Mullion see
[ADR 0009](adr/0009-dx12-in-releases-and-bundled-mullion.md).

## 1. One checkout, one build (`./build.sh`)

One checkout on `main` builds a single app containing both renderers. All prebuilt binaries for
DirectX 9 and Wine (`prebuilt/d9mt`, `prebuilt/winemac`, `prebuilt/ntdll`, `prebuilt/d3dx9`) are
committed, and `build.sh` fetches and caches the pinned Sparkle framework, Mullion archive,
compiled icon, helpers and Swift binary in the shared host cache (`SWTOR_ON_MAC_CACHE_DIR`,
default `${XDG_CACHE_HOME:-$HOME/.cache}/swtor-on-mac`, verified by SHA-256 and shared across
worktrees). Building requires Apple Silicon macOS with Xcode 27 (macOS 27 SDK); the resulting app
runs on macOS 26.0 and later (DirectX 12 requires macOS 26.4+).

```sh
# Release-channel build into dist/SWTOR on Mac.app (APP_VERSION in build.sh, ad-hoc signed for CI/fixtures)
./build.sh

# Fast restage of changed scripts/binaries (<1 s when launcher stamp matches)
./build.sh --fast

# Development-channel build installed to /Applications (Developer ID signed by default)
SWTOR_ON_MAC_VERSION=0.1.12-dev.1 ./build.sh --install

# Fast in-place restage into /Applications/SWTOR on Mac.app (Developer ID signed)
scripts/restage-mac.sh
```

**Test in a sandbox first (never against the real install when the sandbox can cover it):**

```sh
# Dry-run or inspect som.sh in an isolated root (every path, official app included, lives under it)
SWTOR_ON_MAC_ROOT=/tmp/som-dev SWTOR_ON_MAC_DRY_RUN=1 \
  "dist/SWTOR on Mac.app/Contents/Resources/som.sh" status

# Open the built app window against that sandbox
SWTOR_ON_MAC_ROOT=/tmp/som-dev "dist/SWTOR on Mac.app/Contents/MacOS/SWTORonMac"

# End-to-end installer suite (clones Broadsword's Wine folder into a sandbox; never touches live)
scripts/test-sandbox.sh
```

Only copy the tested bundle to `/Applications` and click **Update to `<version>`** (or
**Reinstall**) against your live install when you need a real game session that the sandbox
cannot run:

```sh
# Copy the exact bundle already tested in dist/:
[ -d "dist/SWTOR on Mac.app" ] && rm -rf "/Applications/SWTOR on Mac.app" && ditto "dist/SWTOR on Mac.app" "/Applications/SWTOR on Mac.app"
```

(Passing `--install` to `build.sh` rebuilds from scratch before copying — if you use `--install`,
repeat the same `SWTOR_ON_MAC_VERSION` and, when overriding Mullion, `SWTOR_ON_MAC_MULLION_DIR`
variables so it does not replace your build with the default release build and pinned Mullion.)

`SWTOR_ON_MAC_VERSION` must match `X.Y.Z`, `X.Y.Z.W` or `X.Y.Z-dev.N` (with `N >= 1`, no leading
zeros). A `-dev.N` version maps `CFBundleVersion` below `X.Y.Z` and above the previous release:
`0.1.11-dev.1` → `0.1.10.1001`, `0.1.0-dev.1` → `0.0.9999.1001`, `1.0.0-dev.1` → `0.9999.9999.1001`
(`bundle_version` in `build.sh`), so Sparkle never downgrades a development build to the previous
release and offers `X.Y.Z` once published.

### 0.1.x release vs development builds

Both release and development builds include the experimental DirectX 12 toggle (macOS 26.4+),
keep both renderer settings sets in `settings.conf`, and bundle Mullion in
`Contents/Resources/mullion/`. Development builds (`X.Y.Z-dev.N`, compiled with `-D SWTOR_DEV`)
differ only in genuinely development-only behaviour:

| Behaviour | Release (`X.Y.Z`) | Development (`X.Y.Z-dev.N`) |
|---|---|---|
| **Development build** badge & About line | Off | On |
| DirectX 12 Driver selector (Settings & `som.sh set dx12driver`) | Hidden / refused; always uses Mullion (Metal 3) (`mullion-mtl3`) | Shown / allowed (`mullion-mtl3` default, `mullion`, `gptk`, `gptk-mtl3`) |
| Debug Logging default | Off by default on fresh install (Reinstall preserves the current setting) | On by default at first install/Reinstall of each dev version |
| Automatic update checks (Sparkle + wrapper) | On by default (configurable in Settings) | Off (`SUEnableAutomaticChecks=NO`; *Check for Updates…* still works) |
| A/B switches (`Contents/Resources/d9mt-ab.sh` + `d9mt-ab.env`) | Not bundled / ignored | Bundled and sourced by `env` |
| Apple D3DMetal DMG import (`som.sh dx12-gptk <dmg>`) | Refused | Allowed |
| Local Mullion override (`SWTOR_ON_MAC_MULLION_DIR`) | Refused | Allowed |

### Fast UI compile check

I run `SWTOR_ON_MAC_COMPILE_ONLY=1 ./build.sh` to compile the kit and `src/native/launcher/*.swift`
into `.cache/compile-check/SWTORonMac` without changing `dist/`. The 0.3 launcher reads its channel
from the built app’s Info.plist.

## 2. Developing with a local d9mt tree (DirectX 9)

`scripts/build-d9mt.sh` builds x86_64 `d3d9.dll`, `winemetal.dll` and `winemetal.so` from a git
repository into `prebuilt/d9mt/` in a scratch clone (never directly inside your working d9mt
checkout, because d9mt's build does not track header dependencies and always runs from scratch).

**Prerequisites (macOS):** Homebrew bash (`>= 4.3`, on `/opt/homebrew/bin`), `mingw-w64`, `cmake`,
`ninja`, Xcode (with the Metal toolchain), and an x86_64 static LLVM 15.0.7 install prefix built
for macOS 26.0 (`MACOSX_DEPLOYMENT_TARGET=26.0`). Build that LLVM once from `jdrly/d9mt` using its
`scripts/build-llvm-unixside.sh`; `scripts/build-d9mt.sh` sets `MACOSX_DEPLOYMENT_TARGET=26.0`
and refuses an LLVM or `winemetal.so` targeting a newer macOS.

**Building from a local `jdrly/d9mt` clone:**

`scripts/build-d9mt.sh` clones `D9MT_SRC` (default GitHub) into `D9MT_WORK` (default
`/tmp/swtor-on-mac-d9mt`) and checks out `COMMIT` (the 40-hex commit pinned in the script). To
test a local change:

1. Commit your change in your local `jdrly/d9mt` clone.
2. Update `COMMIT=<40-hex-sha>` in `scripts/build-d9mt.sh` to that commit (and remove `D9MT_WORK`
   or set a fresh `D9MT_WORK` if the scratch clone's `origin` previously pointed elsewhere).
3. Run `scripts/build-d9mt.sh`, rebuild `dist/SWTOR on Mac.app`, and verify in a sandbox first
   (copy `dist/SWTOR on Mac.app` to `/Applications` — or repeat with `SWTOR_ON_MAC_VERSION=0.1.11-dev.1 ./build.sh --install` — only when play-testing on your Mac):

```sh
D9MT_SRC=/path/to/d9mt \
D9MT_LLVM=/path/to/llvm-x86_64 \
D9MT_WORK=/tmp/swtor-on-mac-d9mt \
scripts/build-d9mt.sh

SWTOR_ON_MAC_VERSION=0.1.11-dev.1 ./build.sh
```

**AIR codegen guard:** after building the bridge, `scripts/build-d9mt.sh` runs
`scripts/air-codegen-guard.sh` on `build/bridge/air-codegen-id.txt` against `AIR_CODEGEN`
(`25fc2491f11d0902328bd623fa12d2d73b7eeebb877e6dfd30d85b78c8e7a6c2`) and `AIR_LINEAGE` (`0.1.8`).
Any toolchain or shader-compiler change that alters the id stops the build so players are not
forced through a full shader recompile by accident. To check an `air-codegen-id.txt` file on its
own:

```sh
scripts/build-d9mt.sh --check-air-codegen /path/to/air-codegen-id.txt
```

Only change `AIR_CODEGEN` in `scripts/build-d9mt.sh` when intentionally changing AIR codegen (or
add a lineage entry carrying back to `0.1.8` in d9mt).

**Where d9mt lands:**

- Build output: `prebuilt/d9mt/{d3d9.dll,winemetal.dll,winemetal.so,VERSION}` (plus licenses).
- App bundle (`build.sh`): `Contents/Resources/d9mt/` (licenses in `Contents/Resources/Licenses/d9mt/`).
- Installed setup (`som.sh`):
  - Engine: `engine/lib/wine/x86_64-unix/winemetal.so` and `engine/lib/wine/x86_64-windows/winemetal.dll`.
  - Prefix: `prefix/drive_c/windows/system32/d3d9.dll` (Wine's own kept as `d3d9.dll.wine`).

For modifying the patched Wine components (`patches/`), use `scripts/build-winemac.sh` and
`scripts/build-ntdll.sh` on macOS and `scripts/build-d3dx9.sh` on Linux x86_64 (each verifies its
patches against an unpatched rebuild; see [docs/building.md](building.md)).

## 3. Developing with a local Mullion tree or CI artifact (DirectX 12)

Mullion is developed in [jdrly/mullion](https://github.com/jdrly/mullion) on the `swtor-on-mac`
branch. Its switches, log lines, CI build and archive format are documented in
`jdrly/mullion`'s `docs/swtor/README.md`.

### Option A: Download a CI artifact or `swtor-builds` tarball

The fork's SWTOR workflow (`.github/workflows/swtor.yml`) produces two formats:

- **GitHub Actions workflow artifact** (PR or push runs, 7-day retention) — already an unpacked
  staged directory:

  ```sh
  RUN_ID=1234567890
  COMMIT=f52b91e0ea32712a335efdc1c775e8e5715cbb62
  rm -rf /tmp/mullion-ci
  gh run download "$RUN_ID" -R jdrly/mullion -n "mullion-swtor-$COMMIT" -D /tmp/mullion-ci
  ```

- **`swtor-builds` pre-release tarball** (published on every green push to `swtor-on-mac`):

  ```sh
  COMMIT=f52b91e0ea32712a335efdc1c775e8e5715cbb62
  gh release download swtor-builds -R jdrly/mullion -p "mullion-swtor-$COMMIT.tar.xz" -D /tmp
  rm -rf /tmp/mullion-ci && mkdir -p /tmp/mullion-ci
  tar -xJf "/tmp/mullion-swtor-$COMMIT.tar.xz" -C /tmp/mullion-ci
  ```

### Option B: Build locally from a `jdrly/mullion` checkout

On macOS with the toolchains described in `jdrly/mullion`'s `docs/swtor/README.md` (§ CI: Xcode
27 with the Metal toolchain, `meson`, `ninja`, `toolchains/llvm-mingw`, `toolchains/llvm` built
for macOS 15.0 without assertions, and `toolchains/wine`), initialize submodules, verify compiler
selection, and stage into `install/`:

```sh
git submodule update --init --recursive

# Put llvm-mingw's x86_64-w64-mingw32-* exec shims first (ahead of any Homebrew mingw-w64 from
# d9mt), and append toolchains/llvm-mingw/bin last so its unprefixed clang never shadows Apple's
# clang for the native side (same pattern as scripts/build-winemac.sh):
rm -rf toolchains/cross-bin && mkdir -p toolchains/cross-bin
for t in "$PWD/toolchains/llvm-mingw/bin/"x86_64-w64-mingw32-*; do
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$t" >"toolchains/cross-bin/${t##*/}"
  chmod 755 "toolchains/cross-bin/${t##*/}"
done
export PATH="$PWD/toolchains/cross-bin:$PATH:$PWD/toolchains/llvm-mingw/bin"
[ "$(command -v x86_64-w64-mingw32-gcc)" = "$PWD/toolchains/cross-bin/x86_64-w64-mingw32-gcc" ] ||
  { echo "x86_64-w64-mingw32-gcc is $(command -v x86_64-w64-mingw32-gcc), not llvm-mingw's" >&2; exit 1; }

meson setup build --cross-file build-win64.txt --buildtype release --strip \
  --prefix "$PWD/install" \
  -Denable_d3d12=true -Denable_nvapi=false -Denable_nvngx=false \
  -Dnative_llvm_path=toolchains/llvm -Dwine_install_path=toolchains/wine
meson compile -C build
meson install -C build --no-rebuild --quiet
rm -f install/*/*.dll.a
codesign --force --sign - install/x86_64-unix/winemetal.so
{
  git -c diff.ignoreSubmodules=all describe --always --dirty
  echo "commit: $(git rev-parse HEAD)"
  echo "codegen: $(sed -n 's/^#define MULLION_CODEGEN_ID "\([0-9a-f]\{12\}\).*/\1/p' build/mullion_codegen.h) (airconv $(sed -n 's/^#define AIRCONV_VERSION //p' src/airconv/airconv_public.h))"
} >install/VERSION
```

### Pointing a development build at it (`SWTOR_ON_MAC_MULLION_DIR`)

`build.sh` expects the directory to contain `VERSION` and every file listed in `MULLION_FILES` in
`src/som.sh` (`x86_64-windows/{d3d10core,d3d11,d3d12,d3d12core,dxgi,winemetal}.dll` and
`x86_64-unix/winemetal.so`). Point `SWTOR_ON_MAC_MULLION_DIR` at the matching directory from
Option A or Option B:

```sh
# From Option A (CI artifact or unpacked tarball):
SWTOR_ON_MAC_VERSION=0.1.11-dev.1 SWTOR_ON_MAC_MULLION_DIR=/tmp/mullion-ci ./build.sh

# From Option B (local jdrly/mullion checkout):
SWTOR_ON_MAC_VERSION=0.1.11-dev.1 SWTOR_ON_MAC_MULLION_DIR=/path/to/mullion/install ./build.sh
```

**Release builds refuse `SWTOR_ON_MAC_MULLION_DIR`.** A release build always uses the archive
pinned by `MULLION_COMMIT`, `MULLION_URL` and `MULLION_SHA256` in `src/som.sh`, verifies its
SHA-256 and `VERSION` commit fresh on every build, and requires the license files (`LICENSE`,
`LICENSE-LLVM.txt`, `SOURCE`, `licenses/`).

For a local development override, `build.sh` writes `Contents/Resources/mullion/LOCAL` (a SHA-256
over `VERSION` and `MULLION_FILES`) and records `mullion local-<12-hex>` in
`Contents/Resources/VERSIONS`. `som.sh` accepts a `LOCAL` bundle without checking `VERSION`'s
`commit:` against `MULLION_COMMIT` and reports `Mullion (local build)` in `wine.log`.

**Activating and confirming the local build:**

1. Verify installer/settings behaviour in a sandbox first (`SWTOR_ON_MAC_ROOT=/tmp/som-dev` or
   `scripts/test-sandbox.sh`).
2. When ready to play-test on your Mac (macOS 26.4+), copy the tested `dist/SWTOR on Mac.app`
   bundle to `/Applications` (`[ -d "dist/SWTOR on Mac.app" ] && rm -rf "/Applications/SWTOR on Mac.app" && ditto "dist/SWTOR on Mac.app" "/Applications/SWTOR on Mac.app"` —
   or rebuild with both `SWTOR_ON_MAC_VERSION=...` and `SWTOR_ON_MAC_MULLION_DIR=...` plus
   `./build.sh --install`), run **Update to `<version>`** (or **Reinstall**), and enable
   **Settings > Graphics > DirectX 12 (experimental)** with a Mullion driver (default: Mullion on
   Metal 3, `mullion-mtl3`; via CLI: `som.sh set dx12 on`, and optionally `som.sh set dx12driver
   mullion-mtl3` or `mullion`).
3. After starting the game, confirm it actually ran on your local Mullion build rather than
   falling back to DirectX 9 (`swtor.exe`):

```sh
grep -E 'SWTOR on Mac DirectX 12:|Mullion: session' "$HOME/Library/Logs/SWTOR on Mac/wine.log"
```

Expect `swtor_RC2.exe, driver mullion-mtl3 (dxgi=dxmt), MULLION_D3D12_METAL4=0` (or `driver mullion`
if Metal 4 is selected in a development build) and `Mullion (local build)` (plus the
`Mullion: session` header when Debug Logging is on).

### Where Mullion lands and how `som.sh` installs it

- App bundle (`build.sh`): `Contents/Resources/mullion/` (ad-hoc signed by `build.sh`; Developer
  ID signed inside-out by `scripts/release.sh`), with licenses in
  `Contents/Resources/Licenses/mullion/`.
- Installed setup (`som.sh`, `install_mullion`): only while DirectX 12 is on with a Mullion driver
  on macOS 26.4+, `som.sh` copies `MULLION_FILES` directly from `Contents/Resources/mullion/` into
  `engine/lib/wine/dxgi/dxmt/` (no runtime download), and also copies `d3d12core.dll` into
  `prefix/drive_c/windows/system32/d3d12core.dll` (Wine's `compatdb` `dxgi=dxmt` tree does not
  route `d3d12core.dll` and the stock engine has no placeholder for it, so `d3d12.dll` imports it
  from `system32`):
  - Keeps the engine's original `d3d10core.dll`, `d3d11.dll`, `dxgi.dll` and `winemetal.dll` as
    `<name>.stock` (verified by SHA-256).
  - Replaces `dxgi/dxmt/x86_64-unix/winemetal.so` (which starts as a symlink to the main tree)
    with Mullion's own file via atomic rename, never writing through the symlink.
  - Removes stale files from older pins (`MULLION_OLD_FILES`: `nvapi64.dll`, `nvngx.dll`) and
    writes `engine/lib/wine/dxgi/dxmt/.mullion` (`bundle-<sha256>`). `mullion_ready` checks both
    `.mullion` and that `prefix/drive_c/windows/system32/d3d12core.dll` matches the bundled copy.
  - Turning DirectX 12 off (or switching to D3DMetal) restores the `.stock` files and the symlink
    and removes `prefix/drive_c/windows/system32/d3d12core.dll` and `.mullion`.
- Compatdb rule in `env` (`WINE_COMPATDB`):

  ```text
  v=5
  name=swtor-on-mac;exe=*;dxgi=wined3d
  name=swtor-dx12;exe=swtor_RC2.exe;dxgi=<tree>
  ```

  `<tree>` is `dxmt` for Mullion (`mullion`, `mullion-mtl3`) or `gptk` for D3DMetal (`gptk`,
  `gptk-mtl3`). When launching `swtor_RC2.exe`, `wine-wrapper.sh` also overrides
  `WINEDLLOVERRIDES="d3d9=b"` so the DirectX 12 client never loads d9mt's `d3d9.dll`.

### Testing Apple D3DMetal updates (`som.sh dx12-gptk`, development builds only)

The engine ships Apple's D3DMetal from Game Porting Toolkit 4.0 beta 2. In a development build,
`som.sh dx12-gptk` supports importing **Game Porting Toolkit 4.0 beta 3** from the disk image you
downloaded from Apple (any other layout or shim SHA-256 is refused with nothing changed). With the
launcher and game closed, run:

```sh
# Fixture verification without installing first (macOS, planted DMGs):
scripts/test-fixtures.sh "dist/SWTOR on Mac.app" dx12-gptk

# Against a sandbox that already has SWTOR on Mac installed with the current engine:
SWTOR_ON_MAC_ROOT=/tmp/som-installed \
  "dist/SWTOR on Mac.app/Contents/Resources/som.sh" dx12-gptk ~/Downloads/Game_Porting_Toolkit_4.0_beta_3.dmg

# Or against the live install (for a real play session, after installing the dev app to /Applications):
"/Applications/SWTOR on Mac.app/Contents/Resources/som.sh" dx12-gptk ~/Downloads/Game_Porting_Toolkit_4.0_beta_3.dmg
```

`som.sh dx12-gptk` refuses release builds and refuses while the launcher or game is running. It
mounts the disk image read-only (and the nested `Evaluation environment for Windows games *.dmg`
if present), checks Apple's code signature (`=anchor apple`) on `libd3dshared.dylib` and
`D3DMetal.framework`, verifies beta 3's shim SHA-256s (`d3d10`, `d3d11`, `d3d12`, `d3d12core`,
`dxgi`, `nvapi64`, `nvngx-on-metalfx` renamed to `nvngx`), installs the shims into
`engine/lib/wine/dxgi/gptk/` (keeping the engine's own as `.stock`), and puts Apple's libraries in
`engine/lib/external/gptk-import/` with an `IMPORTED` record.

To use the imported D3DMetal, enable **DirectX 12 (experimental)** and select a **D3DMetal**
driver (`gptk` or `gptk-mtl3`) in Settings (or via CLI: `som.sh set dx12 on` and
`som.sh set dx12driver gptk`). Reinstall or Update puts the engine's own D3DMetal back.

## 4. Engine layout invariant (never cross the bridges)

DirectX 9 (d9mt), DirectX 12 on Mullion and DirectX 12 on D3DMetal share one CrossOver 26.3
engine, so their native bridges and DXGI trees **must stay strictly isolated**:

```text
~/Library/Application Support/SWTOR on Mac/
├── prefix/drive_c/windows/system32/
│   ├── d3d9.dll                          <- d9mt PE driver (swtor.exe via d3d9=n,b; swtor_RC2.exe overrides d3d9=b)
│   └── d3d12core.dll                     <- Mullion only while DirectX 12 is on (not routed by compatdb dxgi=dxmt)
└── engine/lib/
    ├── wine/
    │   ├── x86_64-unix/
    │   │   ├── winemetal.so              <- d9mt's bridge ONLY (NEVER Mullion's)
    │   │   ├── ntdll.so                  <- app's patched ntdll.so (.stock kept)
    │   │   └── winemac.so                <- app's patched Mac driver when enabled (.stock kept)
    │   ├── x86_64-windows/
    │   │   ├── winemetal.dll             <- d9mt's bridge ONLY (NEVER Mullion's)
    │   │   └── d3dx9_43.dll              <- app's patched d3dx9_43.dll (.stock kept)
    │   └── dxgi/
    │       ├── dxmt/                     <- swtor_RC2.exe ONLY (compatdb dxgi=dxmt)
    │       │   ├── x86_64-unix/winemetal.so    <- stock: symlink ../../../x86_64-unix/winemetal.so
    │       │   │                                  Mullion on: REPLACED atomically with Mullion's file
    │       │   └── x86_64-windows/*.dll        <- stock (.stock) or Mullion's 6 DLLs
    │       └── gptk/                     <- swtor_RC2.exe ONLY (compatdb dxgi=gptk)
    │           ├── x86_64-unix/*.so            <- symlinks to external/libd3dshared.dylib (or gptk-import/)
    │           └── x86_64-windows/*.dll        <- engine's D3DMetal shims (or dx12-gptk import; .stock kept)
    └── external/
        ├── libd3dshared.dylib            <- engine's own (loaded by CrossOver ntdll in EVERY Wine process)
        ├── D3DMetal.framework            <- engine's own
        └── gptk-import/                  <- dev dx12-gptk only; loaded by swtor_RC2.exe via CX_APPLEGPTK_LIBD3DSHARED_PATH
```

| Tree | Used by | Why it must stay separate |
|---|---|---|
| `lib/wine/x86_64-{unix,windows}/winemetal.{so,dll}` | `swtor.exe` (d9mt) | d9mt's bridge ABI and AIR compiler belong to d9mt alone; sharing a `winemetal` with Mullion breaks one renderer or the other. |
| `lib/wine/dxgi/dxmt/` | `swtor_RC2.exe` (Mullion) | Starts with `x86_64-unix/winemetal.so` as a symlink to the main tree. `install_mullion` must **replace the symlink** (write temp + rename), never write through it, or d9mt's bridge is overwritten. |
| `lib/wine/dxgi/gptk/` + `lib/external/gptk-import/` | `swtor_RC2.exe` (D3DMetal) | CrossOver's `ntdll` loads `lib/external/libd3dshared.dylib` into every Wine process (launcher and DirectX 9 included), so `dx12-gptk` imports into `gptk-import/` and routes only `swtor_RC2.exe` there via `CX_APPLEGPTK_LIBD3DSHARED_PATH`. |
| `WINE_COMPATDB` | 0.3 on Mach9 | I keep DXGI enabled because the DirectX 9 client queries video memory for its texture budget. I set `MULLION_USE_DEFAULT_METAL_CACHE=1` and `gcmouse=false` for `swtor.exe` and select `dxgi=dxmt` for `swtor_RC2.exe`. |

This layout is enforced by `engine_dxgi_ok` in `src/som.sh` on unpack, by the `dx12`,
`dx12-mullion` and `dx12-gptk` fixture groups, and by `scripts/test-sandbox.sh` (install checks
and sections 17 and 17b).

### Checking a 0.3 launch

I record the component SHA-256 digests in `components-arm64/MANIFEST` and refresh
them after signing. For local builds I use the commit in each component’s
`VERSION` or report `unknown`. Only pinned builds fall back to the lock.
I compare the installed files with the manifest at launch and record the results
in `launch-receipt.txt` and `wine.log`. I check the bundled WOW64 DLL against
the payload inventory because I leave Mach9’s WOW64 runtime in place.

I require the eventcount marker in a local `ntdll.so` and warn for an older pin.
With Debug Logging on, I check the first line of the client’s `heat-<pid>.log`
in the session report and Collect Logs. I warn when I cannot confirm the requested
wake mode. I rotate counters and request logs with the last five starts.
For a strict check of the bridges’ Objective-C classes I run
`python3 -I scripts/check-objc-collisions.py path/to/d9mtmetal.so path/to/winemetal.so`.
I treat collisions as warnings during release verification. I read the runtime class list even when the linker strips the symbols.

## 5. Fast local test and verification loop

### Lint, bash 3.2 syntax, and scoped verification (Linux or macOS)

All scripts run under macOS's `/bin/bash` 3.2 (no bash 4 features). Run diff-scoped verification
with `scripts/verify.sh` (`--scope auto` by default), or individual gates directly:

```sh
scripts/verify.sh
git ls-files -z '*.sh' | xargs -0 shellcheck -S warning
git ls-files -z '*.sh' | xargs -0 -n 1 /bin/bash -n
actionlint
```

On Linux, `/bin/bash -n` checks the host's Bash (usually Bash 5); run that line on macOS's system
`/bin/bash` (or check CI's `build` job on `xcode-27`) for the true Bash 3.2 syntax check.

### Fixture checks without the official app or Wine (`scripts/test-fixtures.sh`)

Runs against a built `dist/SWTOR on Mac.app` in an isolated `FIXTURE_ROOT` with stand-ins that
fail the run if anything tries to launch Wine or the official app:

```sh
# All fixture groups (macOS, after ./build.sh)
scripts/test-fixtures.sh

# Only those that need macOS, three at a time, as Checks runs them there
scripts/test-fixtures.sh --jobs 3 --macos

# The portable groups on Linux, on the app staged without Xcode, as Checks runs them there
./build.sh --stage-only ".cache/stage/SWTOR on Mac.app"
scripts/test-fixtures.sh --jobs 4 --portable ".cache/stage/SWTOR on Mac.app"

# Specific groups (fast loop for DirectX 12, Mullion, settings sets, A/B switches)
scripts/test-fixtures.sh "dist/SWTOR on Mac.app" dx12 dx12-mullion settings-sets session-report-dx12 d9mt-ab
```

`scripts/verify.sh` does both steps on Linux. A new group goes into `FX_ALL` and into one of
`FX_GROUPS_PORTABLE` and `FX_GROUPS_MACOS` in `scripts/test-fixtures.sh`; until it does, nothing
runs. Groups that need macOS are left out on Linux and named (`NOT RUN (macOS only)`). They run on a
Mac or in CI's `build` job.

### Pin checks (Linux or macOS, needs `gh`)

```sh
scripts/check-d9mt-pin.sh           # jdrly/d9mt main + green Checks run + prebuilt/d9mt/VERSION match
scripts/check-mullion-pin.sh        # jdrly/mullion swtor-on-mac + asset size/sha256 + green push run
```

Exit codes for both: `0` green, `1` pin failure, `2` no verdict (GitHub unreachable or CI run
still in progress; pass `--wait <minutes>` to wait for an in-progress run).

### A/B switches in development builds (`d9mt-ab.sh`)

`d9mt-ab.sh` writes `~/Library/Application Support/SWTOR on Mac/d9mt-ab.env` (sourced only by
development builds' `env`, preserved across Settings changes and Reinstall, and logged in
`wine.log` and `session-report.sh`). **Each call replaces all active switches** with the ones
given on that command line (combine switches in one call if you want several active at once), and
reusing a `cold=<name>` directory reuses its warm cache — pick a new name for every cold run (or
clear with `reset --clean`). Examples below are alternatives:

```sh
AB="/Applications/SWTOR on Mac.app/Contents/Resources/d9mt-ab.sh"

"$AB"                               # show active switches
"$AB" flush-cap-off                 # DirectX 9: D9MT_FLUSH_CAP=0
"$AB" cold=run1 state-off           # DirectX 9: fresh shader/PSO cache + no state cache (new name per cold run)
"$AB" mullion-check-ranges          # DirectX 12 Mullion: MULLION_D3D12_CHECK_RANGES=1
"$AB" mullion-guard-static          # DirectX 12 Mullion: MULLION_D3D12_GUARD_STATIC_RANGES=1
"$AB" mullion-present-off           # DirectX 12 Mullion: MULLION_PRESENT_THREAD=0
"$AB" mullion-msaa-compress         # DirectX 12 Mullion: MULLION_TEX_MSAA_COMPRESSION=1
"$AB" reset --clean                 # clear switches and delete d9mt-ab/ test caches
```

Pass `SWTOR_ON_MAC_ROOT=/abs/dir` to target a sandbox instead of your home folder.

### Session reports (`scripts/session-report.sh`)

Summarizes `~/Library/Logs/SWTOR on Mac/wine.log` for both DirectX 9 (`d9mt`) and DirectX 12
(`Mullion`) sessions run with Debug Logging on (instrumented numbers; see
[docs/logs-and-debugging.md](logs-and-debugging.md)):

```sh
SR="/Applications/SWTOR on Mac.app/Contents/Resources/session-report.sh"

"$SR" --keep                                     # summarize last session and save it in sessions/
"$SR" --mark 120 --compare a.log b.log c.log     # compare 2–5 sessions side by side (same renderer)
```

### End-to-end sandbox suite on macOS (`scripts/test-sandbox.sh`)

Never test against your real SWTOR install when a sandbox can do it (`SWTOR_ON_MAC_ROOT=/abs/dir`
and `SWTOR_ON_MAC_DRY_RUN=1`; both work with `som.sh` and the app binary). On Apple Silicon macOS
with the official SWTOR app installed:

```sh
scripts/test-sandbox.sh             # full suite (DirectX 9 on macOS 26.0+, DirectX 12 on macOS 26.4+)
scripts/test-btm.sh                 # App Background Activity check (no official app needed)
```

I describe the sandbox and fixture groups in [Testing](testing.md).
