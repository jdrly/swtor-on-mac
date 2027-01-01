# SWTOR on Mac domain context

The glossary of SWTOR on Mac, the macOS app that runs the official Star Wars: The Old Republic
Mac app's game on its own Wine engine with d9mt. Use these terms in issues, pull requests, code,
log lines, the window's text and release notes.

This glossary defines **language, not implementation**. ADRs in [`docs/adr/`](docs/adr/index.md)
own the decisions, and the README with its pages in [`docs/`](docs) describes the behaviour in detail. If a term you need is
missing, add it here in the same pull request and say so in the PR description. Every definition
names its source; what is not decided is marked _Open_.

## Broadsword's side

**Official app**
`Star Wars - The Old Republic.app` from swtor.com. It must be installed and started once before
SWTOR on Mac does anything; SWTOR on Mac never downloads the launcher or the game (README,
*Install*).
_Avoid_: “the SWTOR app” when SWTOR on Mac could be meant.

**Launcher**
Broadsword's login and patching window inside the official app. It starts the game and quits
about 30 seconds later (README, *Known issues*; docs/how-it-works.md).

**DirectX 12 client**
`swtor_RC2.exe`, Broadsword's DirectX 12 build of the game, which the patcher puts next to
`swtor.exe` in `retailclient`. Only the Windows launcher can start it; SWTOR on Mac starts it in
place of `swtor.exe` with the experimental DirectX 12 setting (macOS 26.4 and later; off by
default) (docs/settings.md; [ADR 0009](docs/adr/0009-dx12-in-releases-and-bundled-mullion.md)).
_Avoid_: “DX12 exe”, “RC2”.

**Broadsword's Wine folder**
`~/Library/Application Support/com.broadsword.swtor/Star Wars - The Old
Republic/swtor-precompiled/Libraries/Wine`: the official app's Wine, which is also its Wine
prefix (docs/how-it-works.md, *What it changes*; `src/som.sh`).

**`mac_wine`**
Broadsword's helper that makes the launcher's Wine calls. SWTOR on Mac never ends it (docs/how-it-works.md;
`src/som.sh`).

**Preloader**
`bin/wine64-preloader` and `bin/wine-preloader` in Broadsword's Wine folder. Every Wine process
the launcher starts goes through it (docs/how-it-works.md).

## The hook

**Wrapper**
`src/wine-wrapper.sh`, installed in the preloaders' place. It reads `env` and runs the command on
SWTOR on Mac's engine and prefix, or on Broadsword's real preloader when those are missing
(docs/how-it-works.md; `src/wine-wrapper.sh`).

**`bin-real/`**
The folder next to `bin/` that holds Broadsword's preloaders (moved, not changed), plus
`hold-launcher` and `setsid-exec` (docs/how-it-works.md, *What it changes*).

**Launcher hook**
The wrapper in the preloaders' place. A launcher update can remove it; the *hook check* puts
it back when the app opens, else the window shows *Repair the Launcher Hook* (docs/how-it-works.md, *Launcher
updates*). `som.sh`
tells it apart from Broadsword's own preloaders and from another tool's wrapper (`src/som.sh`).
_Avoid_: “patch”, “mod” (it changes no game file).

**Hook check**
`som.sh rehook`, run by the app each time it opens and before *Play SWTOR* when the hook is
gone: puts the wrapper back if a launcher update replaced it, puts the app's binaries back where
the installed ones of the same version have other bytes, and leaves it alone while an
install runs, another wrapper is there or the launcher is still changing its Wine (docs/how-it-works.md,
*Launcher updates*; [ADR 0005](docs/adr/0005-no-background-helper.md)). Nothing of SWTOR on Mac
runs while the app is closed.
_Avoid_: “watcher”, “daemon”, “background service”.

**launchd job**
`cz.jandrly.swtoronmac.watch`, which versions up to 0.1.3 set up (launchd started it when
Broadsword's `Wine/bin` changed). Install and Uninstall remove it since 0.1.4.

## SWTOR on Mac's side

**Engine**
`engine/`: the Wine engine the game runs on, CrossOver 26.3 with Wine 11 (athei's build
`cx-26.3.0-8`), downloaded at install time and pinned by size and sha256, with d9mt's winemetal
bridge and SWTOR on Mac's builds of `ntdll.so` and `d3dx9_43.dll` (and of the Mac driver, when a setting needs it)
in place of the engine's own files, which are kept as `.stock` (docs/how-it-works.md, *What it changes*; README,
*Pinned components*; `src/som.sh`; ADR-0001). In 0.3, `engine-arm64/` is Mach9 (`v0.9.0`) with
SWTOR on Mac's builds of `ntdll.so`, `winemac.so`, `d3dx9_43.dll`, `kernel32.dll` (with Mach9's
original kept as `kernel32.dll.stock`), FEX, d9mt and Mullion (`prebuilt.lock`;
[ADR 0010](docs/adr/0010-mach9-arm64.md)).
_Avoid_: “Wine version” for the engine as a whole, “bottle”.

**Prefix**
`prefix/`: the game's Wine prefix, an APFS clone of Broadsword's, updated for the engine, with
d9mt's `d3d9.dll` in `system32`, plus Mullion's `d3d12core.dll` in `system32` while DirectX 12
is on with Mullion (removed when DirectX 12 is off or switched away from Mullion)
(docs/how-it-works.md, *What it changes*).

**Install, Reinstall, Update to X.Y.Z**
Install sets everything up, all or nothing (ADR-0003). Reinstall is Install again; it is safe to
repeat and keeps the game's and SWTOR on Mac's settings. *Update to X.Y.Z* is the window's
button after an app update; it brings the installed setup up to the app's version (README,
*Install*; docs/updates.md).

**Uninstall**
Copies the game settings back to Broadsword's prefix, puts Broadsword's preloaders back and
deletes the engine, prefix, settings and an older version's launchd job; logs and d9mt's caches stay (README,
*Uninstall*).

**Install manifest**
`install-manifest.json`: what Install changed, for Uninstall, including the sha256 of
Broadsword's original preloaders (docs/how-it-works.md, *What it changes*; `src/som.sh`).

**`env`, `settings.conf`, `dxvk.conf`**
`settings.conf` holds the Settings window's settings; `env` (what the wrapper applies) and
`dxvk.conf` (d9mt's options) are made from it (docs/settings.md).

**Wine session**
The prefix's wineserver and Wine's system processes. The wrapper brings it up through
`hold-launcher --start-session`; the wineserver ends 10 seconds after the last Wine process
(docs/how-it-works.md; `src/helpers/hold-launcher/hold_launcher.c`).

**`hold-launcher`**
The wrapper's session helper, and the game's parent: with `--run-game` it takes the wrapper's
place, runs the game as its child and logs in `hold.log` how long it ran and how it ended. Its
name dates from 0.1.1, when it held the launcher open; it no longer does
(`src/helpers/hold-launcher/hold_launcher.c`).

**Leftover Wine processes**
Processes of the engine that belong to this prefix's session while no wineserver of it runs.
*End Leftover Wine Processes*, Install, Uninstall and the registry settings end them (docs/how-it-works.md;
README, *Troubleshooting*).

**Game Mode link**
`gamemode/Star Wars - The Old Republic.app` (`gamemode/SWTOR.app` in 0.1.17 and older), a bundle
with `LSSupportsGameMode` around a clone of the engine's loader,
and the link to it that the wrapper makes at each game start in `$TMPDIR/winetemp-…/`, so macOS
turns Game Mode on (docs/how-it-works.md).

**d9mt**
The Direct3D 9 to Metal driver the game draws with, Jan Drlý's fork of neo773's d9mt-v2,
[jdrly/d9mt](https://github.com/jdrly/d9mt), bundled at a pinned commit (`scripts/build-d9mt.sh`,
`prebuilt/d9mt`; README, *Credits and licenses*).

**Mullion**
The Direct3D 12 driver the DirectX 12 client (`swtor_RC2.exe`) runs on by default (macOS 26.4 and
later): [dttdrv/mullion](https://github.com/dttdrv/mullion) as my fork,
[jdrly/mullion](https://github.com/jdrly/mullion), builds it, bundled and signed inside the app
(`Contents/Resources/mullion/`) and installed over the engine's `dxmt` tree only while the setting
wants it (`build.sh`; `src/som.sh`, `MULLION_*` and `install_mullion`; docs/how-it-works.md,
*What it changes*; [ADR 0009](docs/adr/0009-dx12-in-releases-and-bundled-mullion.md)).
_Avoid_: “DXMT” for it (DXMT is what Mullion is built on, and the engine's own tree).

**Mullion pin**
The fork's build `build.sh` bundles into the app: `MULLION_COMMIT` and its `swtor-builds` asset,
pinned by size and sha256 in `src/som.sh`, checked against the fork's CI by
`scripts/check-mullion-pin.sh` (docs/building.md, *Mullion pin*).

**Pipeline state cache**
d9mt's record of the pipelines the game used, which it builds again in the background while the
game loads (`D9MT_STATE_CACHE`, `state/` in d9mt's per-user cache folder). Uninstall leaves d9mt's
caches (README, *What to expect*; docs/how-it-works.md, *What it changes*).

**DX9 pipeline recipe**
I identify a DirectX 9 pipeline by its shader origins, hashes, link choice and
render state. I can opt in to including learned recipes in Collect Logs. I confirm each zip
and can turn the saved choice off in Diagnostics ([ADR 0015](docs/adr/0015-dx9-pipeline-seed.md)).

**DX9 pipeline seed**
I can bundle a read-only set of common recipes in `swtor-seed-common.d9mtstate`
so d9mt can prepare pipelines before the first draw. I record its verified hash
in the launch receipt ([ADR 0015](docs/adr/0015-dx9-pipeline-seed.md)).

**DX12 pipeline seed**
I can bundle an optional pipeline list for Mullion in `swtor-dx12-seed.bin`.
I install it with the engine, verify it at DirectX 12 launch and pass it to
Mullion through `d3d12.pipelineList` ([Building 0.3](docs/building.md)).

**Offline DX9 prewarm**
I use the optional d9mt helper to compile recorded pipelines from local game
files before Play. I keep its Wine prefix separate and reuse the game's AIR
and PSO caches ([ADR 0016](docs/adr/0016-offline-dx9-prewarm.md)).

## Settings and diagnostics

**Performance Overlay**
In 0.3 I can show d9mt’s performance numbers in the DirectX 9 game independently
of Metal HUD ([Settings](docs/settings.md#performance-overlay-in-03)).

**Cursor Size**
In 0.3 I can ask Wine’s Mac driver to enlarge the game’s cursors and scale
their click points on both renderers. I leave the macOS arrow and I-beam
alone ([Settings](docs/settings.md#cursor-size-in-03)).

**Launch receipt**
`launch-receipt.txt` in the logs for 0.3. I record the Wine launch PID, selected game,
generation, compatibility rules, frame limit, scene scale, component revisions (including
`kernel32_revision`) and staged component hashes before Wine starts. I check the files on
disk at launch. A later process started by `start.exe` can have a different PID ([README](README.md)).

**MetalFX Upscaling**
One preset shared by DirectX 9 and DirectX 12. It scales only the 3D scene, keeping the interface
at full resolution. Off by default (docs/settings.md).

**Raw mouse-look**
While the game hides the pointer to turn the camera, the mouse's own moves come from
GameController's `GCMouse` through an input thread of SWTOR on Mac's Mac driver, and the macOS
pointer stays frozen. On by default (docs/settings.md).
_Avoid_: “raw input” (SWTOR has none).

**Native fullscreen**
The Game setting *Native fullscreen (own Space)*: SWTOR on Mac's Mac driver moves the game's
borderless, screen-covering window into a fullscreen Space of its own (`NativeFullscreen=y` for
`swtor.exe`), so Cmd-Tab and Mission Control switch Spaces. Off by default; while another app is
in front the game isn't drawn (docs/settings.md).
_Avoid_: “native fullscreen” for the game's own *Fullscreen* display modes; the setting is the
Space around them.

**Game keys by keyboard position**
The game sees every key by its position on a US keyboard (`PhysicalKeyboard=y`), for layouts whose
keys type something else (docs/settings.md).

**Debug Logging**
The Troubleshooting setting that makes d9mt and the Mac driver log in detail (`STATS`, `PACE`,
`THREADCPU`, `RAWMOUSE` lines) for the next game start; it costs a little performance (docs/settings.md;
docs/logs-and-debugging.md). For DirectX 12 on Mullion it also turns on Mullion's session header,
`STATS` and `DIAG MEM` lines.

**Collect Logs**
*SWTOR on Mac > Collect Logs…*: a zip for bug reports, `SWTOR-on-Mac-logs-<date>.zip`, with
SWTOR on Mac's logs and the official launcher's, account names, e-mail addresses, the user name
and the Mac's name replaced and without the game's command line; a leak check leaves out a file
that still has one (README, *Getting help*; docs/logs-and-debugging.md; `src/collect-logs.sh`).

**App Background Activity**
macOS's setting for the launcher, in System Settings > Login Items. When
it is off, macOS ends what the launcher left running when it quits ~30 s after Play: the Wine
session with it, so the game hangs without a window. `som.sh btm-check` finds that in macOS's log;
the window, a notification at the next Play and Collect Logs say so (README, *Troubleshooting*;
docs/how-it-works.md; `src/som.sh`).
_Avoid_: “BTM” (Background Task Management) in the window's text and release notes; it is fine in
code.

**Attempt ID**
A random value the wrapper makes for one game start. The session report uses it to match
`wine.log` to the exit or signal that `hold-launcher` recorded in `hold.log`
(docs/logs-and-debugging.md).

**Session report**
`session-report.sh`: a summary of the last game session from `wine.log` (frame rate, hitches,
compile waits, memory, the GPU's failures, d9mt's pipeline state cache), for d9mt and Mullion;
`--compare` puts 2 to 5 sessions side by side, `--mark` counts a fixed interval after the mark
(docs/logs-and-debugging.md).

**Settings set**
SWTOR on Mac keeps a set of settings for each renderer, DirectX 9's and DirectX 12's, in one
`settings.conf`, and *DirectX 12 (experimental)* picks the one in effect (on macOS 26.4 and later;
below 26.4, DirectX 9's set applies). Some settings are global, and the DirectX 9 only ones are off
and greyed out in DirectX 12's set (docs/settings.md, *DirectX 12*; `src/som.sh`,
`SETTINGS_GLOBAL`, `SETTINGS_DX9_ONLY`; [ADR 0009](docs/adr/0009-dx12-in-releases-and-bundled-mullion.md)).

**Renderer**
What a session drew with, as the session report names it: DirectX 9 on d9mt, or the DirectX 12
client on Mullion or on D3DMetal (the wrapper's `SWTOR on Mac DirectX 12:` line in `wine.log`,
and Mullion's session header). Sessions on different renderers compare side by side, never as an
A/B/A (docs/logs-and-debugging.md).

**Display limit**
The most frames per second macOS lets a screen show now (`NSScreen`'s `maximumFramesPerSecond`),
which can be below the refresh rate of the screen's mode: 30 on a 60 Hz panel. The session report
names it from d9mt's `SCREEN-INFO` line, Collect Logs for the main screen at collection
(docs/logs-and-debugging.md).
_Avoid_: calling it the Frame Rate Limit, the setting that caps the game itself.

**Instrumented** / **ordinary play**
Frame times from d9mt's profiling (Debug Logging on, `D9MT_PROFILE`) or Mullion's `MULLION_STATS`
(Debug Logging on) are *instrumented*; play with Debug Logging off is *ordinary play*, whose frame
times only the Metal HUD shows. A report never calls instrumented numbers the player's frame rate.

**Mark**
In a before/after field test: one Cmd-Tab away from the game and back, standing at the spot; the
session report's `--mark <s>` measures `<s>` seconds from 5 s after it.

**Sandbox**
A run of `som.sh` with `SWTOR_ON_MAC_ROOT=/abs/dir`: every path, the official install included,
lives under that directory. `SWTOR_ON_MAC_DRY_RUN=1` prints the changes without making them
(docs/testing.md).

## Releases

**Release**
A signed, notarized version `X.Y.Z` on GitHub Releases, offered as an update through the feed
(docs/building.md, *Releasing*).

**Development build**
A test build `X.Y.Z-dev.N`, published only as a GitHub pre-release, never in the feed, with a
badge, Debug Logging on by default and no automatic update checks (docs/updates.md, *Development builds*).
_Avoid_: “beta”, “nightly”.

**A/B switches**
`d9mt-ab.sh`: d9mt's test switches for the next game starts in a development build
(`state-off`, `vsync-off`, `cold=<name>`, …), and Mullion's (`mullion-check-ranges`,
`mullion-present-off`, …), kept in `d9mt-ab.env`, which only a development
build reads (docs/updates.md, *Development builds*).

**Receipt**
`release/<version>/RECEIPT`, written by `scripts/release.sh`: the source tree a release
candidate was built from and the sha256 of its DMG, deltas, feed and notes, with the gates run on
exactly those files. `scripts/release-receipt.sh verify` checks it before and after publishing
(docs/building.md, *Releasing*).

**Feed**
`appcast.xml` of the latest GitHub release, signed with Sparkle's EdDSA key, which the app and
the wrapper's daily check read (docs/updates.md).
_Avoid_: “update server”.

**Release notes**
`release-notes/<version>.md`, used unchanged in the GitHub release, the update window and on
swonmac.com, in the format of [release-notes/README.md](release-notes/README.md).
