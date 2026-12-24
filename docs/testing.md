# Testing without touching the system

## Scoped local verification (`scripts/verify.sh`)

`scripts/verify.sh` classifies changed files relative to `--base` (default `origin/main`) plus
working-tree edits into only the verification gates they can affect (`docs`, `ci`, `scripts`,
`native`, `drivers`, or `full`; `--scope auto` is the default, and `--dry-run` prints the plan):

```sh
scripts/verify.sh                         # auto-classify changes against origin/main
scripts/verify.sh --scope docs            # docs & release-notes format only (<1 s)
scripts/verify.sh --scope scripts,drivers # explicit comma- or space-separated areas
scripts/verify.sh --scope full            # full lint, syntax, build, fixtures and btm
```

Core script changes (`src/som.sh`, `src/wine-wrapper.sh`, `build.sh`, `scripts/fixtures/lib.sh`)
and unmapped files automatically fall back to the full fixture suite. On Linux it stages the app
without Xcode (`./build.sh --stage-only`), runs the portable fixture groups on it as Checks does, and
prints a `NOT RUN (macOS only)` line for each step and group that needs a Mac. Keep verification lean: fix
real review findings directly without adding bloated or unjustified regression tests, and do not
re-run multi-round benchmarks on trivial non-performance follow-up deltas.

## Sandbox and fixture suites

`som.sh` takes `SWTOR_ON_MAC_ROOT=/abs/dir` (every path, official install included, under that
directory) and `SWTOR_ON_MAC_DRY_RUN=1` (print the changes, make none). The app passes both on,
so `SWTOR_ON_MAC_ROOT=/tmp/x "SWTOR on Mac.app/Contents/MacOS/SWTORonMac"` shows the window for
a sandbox. In a sandbox notifications go to `notifications.log`, and Play SWTOR opens only the sandbox's official app
(`SWTORonMac --play-target` prints what the button would do, without opening anything, and `--play-check` what a press does after the hook check). `scripts/test-sandbox.sh` builds a sandbox from an APFS clone of this Mac's
Broadsword Wine folder and a stand-in for the official app (its `Info.plist`, ad-hoc signed,
with the test's stand-ins for the launcher built in, so Gatekeeper never sees a changed copy
of Broadsword's signed app) and runs install, the settings, reinstall, the wrapper's update check (with a
stub engine and a local feed), a simulated launcher update and the app's hook check when it opens (`som.sh rehook`: it hooks
back in, leaves a running install and a launcher still writing alone; an update over 0.0.6,
0.1.3 and a development build removes their launchd job), leftover Wine processes (dummy programs under the sandbox engine and in
Broadsword's Wine folder: what `status` reports, that only they end, from `end-leftovers`,
install, uninstall and the wrapper, never while a wineserver of theirs runs, never another
prefix's, never Broadsword's `mac_wine`), the Wine session (a `mac_wine`-like call that starts
it returns at once although its system process lives on, `-p10`, nothing of the caller
inherited, one start for two calls at once), a failed
install, failed Mac driver and DirectX 12 switches (section 3c compares the whole planted install
after failures between driver swaps and after settings, registry, `env` and `dxvk.conf` writes), a Reinstall whose Wine setup fails (d9mt's bridge and `d3d9.dll` stay as they were), Collect Logs, what Play SWTOR would open, *Game keys by keyboard position* and *Raw
mouse-look* (the Mac driver's three files and the registry values, and what the game sees: a
probe program run as `swtor.exe` with Czech, German and US layouts, picked through the
driver's `WINEMAC_TEST_KEYBOARD_LAYOUT` test hook without changing the Mac's input source; the
app's PE side with the engine's own unix side, as an older installer leaves them), the
conflict cases and uninstall end to end, checking that uninstall
restores Broadsword's folder byte for byte, copies the game settings back and that no Wine
process is left behind. With an older app (`OLD_APP`, default `release/0.0.6`) it then tests the
way from 0.0.6 and back: a 0.0.6 install upgraded (a failed upgrade rolled back first: engine,
libraries, env and prefix as before, and Wine 9 still reads the prefix), everything kept and
the new engine in use; 0.0.6's Reinstall over it (Wine 9 runs programs in the prefix Wine 11
updated, game keys by position work); the upgrade again; and this version's Uninstall of a
0.0.6 install. With the previous release (`PREV_APP`, default `release/0.1.0`, the same
engine) it tests the way from it and back: this version's Reinstall over it changes only d9mt's
`d3d9.dll` in the prefix and adds the env lines (the engine's code stays the same, its
`winemetal.so` that of the previous release), and the previous release's Reinstall puts
prefix, engine and `env` back as it had them. A release build then goes on from a development
build (`DEV_APP`, default `release/0.1.1-dev.1`): its Reinstall removes the dev build's
`d9mt-ab.env` and test caches and keeps the prefix, engine and settings. It also checks
development builds' `d9mt-ab.sh`, the session report on a sample of d9mt's log lines, the
app's `ntdll.so` and `d3dx9_43.dll` in the engine (the engine's own kept as `.stock`, also
after an upgrade and a downgrade; a Reinstall that fails at its Wine setup or later leaves the `d3dx9_43.dll` it
found), and a wrapper copied by hand from the template (`@CONF@` not filled in, or
another install's `env`), which the window and Play treat as unhooked and Reinstall and the
app's hook check repair. `scripts/test-btm.sh` (also run by `test-sandbox.sh`, and on its own
without the official app) tests `som.sh btm-check` on planted log text (the real lines of a field
report, `SWTOR_ON_MAC_BTM_LOG`; a sandbox never reads macOS's log), the wrapper's notification
after `hold-launcher` exit 3 (it doesn't hold up the Wine call, and nothing keeps running),
`hold-launcher`'s exit 3 with dummy programs, and Collect Logs' line; also that loginwindow's
*scheduling* line alone counts as no end, and that a query that never answers is ended at its
limit (alone, from the wrapper, and in Collect Logs behind a slow GPU query). `scripts/test-update.sh` tests app updates with two Developer ID builds and a
local feed, as in SWGL on Mac.

`scripts/test-fixtures.sh [--jobs N] [--portable|--macos] [app] [group...]` runs the checks that need neither the official app nor
Wine, in a folder of their own (`FIXTURE_ROOT`) with an empty home and an empty sandbox (`--jobs N`
runs up to N groups at a time, each with a folder, home and sandbox of its own, and prints them in
the usual order).

Each group is in one of two lists in that script: `--portable` runs the groups that give the same
results on Linux, `--macos` those that read macOS itself (`hdiutil`, `swiftc`, Rosetta, `sysctl`,
`plutil` on its reports) or the compiled app, and `self` is in both. A group in no list, or in two,
stops every run. Checks runs the first on Linux (job `fixtures-linux`, four at a time) and the others
on the built app on macOS (job `build`, three at a time). On Linux the app is `./build.sh --stage-only
<dir.app>`: everything of it that nothing compiles or signs, from the same function as the full build,
and group `stage` holds that tree against the built app on macOS. The small stand-ins for macOS's
`plutil`, `stat -f` and `cp -c` in `scripts/shims/` are used there only, never on macOS or in the app.
The Linux job runs bash 5 and GNU tools; only the macOS groups run under macOS's bash 3.2.

For the 0.3 backend I run `scripts/test-fixtures.sh <dir.app> backend-030`. I use the staged
`Contents/Resources/backend/main.sh` with a private `SWTOR_ON_MAC_ROOT`, a planted official app
and `SWTOR_ON_MAC_TEST_MACOS_VERSION`. The current window still runs `som.sh`.

I supply a test payload through `SWTOR_ON_MAC_COMPONENT_SOURCE` in the sandbox. It holds
`engine-arm64/` and a C-sorted SHA-256 listing of every file relative to that directory
(`./bin/wine`, etc.) in `manifest-arm64.sha256`. I check the copied tree against this listing
before replacing the engine. I ship no Wine payload. The sandbox skips Wine prefix initialization
and Launch Services registration.

I read one event per line starting with `@protocol 1`. I use `@kv key value` for status and
settings, with spaces allowed in the value. I only accept a launch after `prepare-play` returns
`@ready broadsword-mac <path>`, `@done` and a zero exit status without an error.

I keep the old engine, prefix, settings and environment in place. I save the old wrappers and
Game Mode bundle in `rollback-03` and activate `generation=arm64` only after verifying the copy
and installing the hook. I test a failure halfway through the hook change with
`SWTOR_ON_MAC_TEST_FAULT=hook`. Rollback restores the old wrappers and bundle. Uninstall puts
the original preloaders back. In both cases I leave `prefix-arm64` in place to keep player data.

The groups: the
session report on a sample log (the suite's section 6f, which `test-sandbox.sh` runs from the same
file in `scripts/fixtures/`), the suite's end under a job runner on planted sandboxes, the d9mt
pin check (`scripts/check-d9mt-pin.sh` with a stand-in `gh` and planted answers), the AIR
codegen guard of the d9mt build (group `air-codegen`: `scripts/air-codegen-guard.sh` on planted
`air-codegen-id.txt` files, and through `scripts/build-d9mt.sh --check-air-codegen` with the id
that script records, so the group fails while that id is missing or is 0.1.7's), development
builds' `d9mt-ab.sh air-legacy` on a planted install (group `d9mt-ab`: the game gets
`D9MT_AIR_LEGACY=1` with a shader cache and pipeline archives of its own, kept from start to
start, `flush-cap-off` gives it `D9MT_FLUSH_CAP=0`, and the variables of Mullion's switches, those that turn one on and those that turn one
off, with the old `mullion-reset-waits` and `mullion-reset-waits-off` refused), Settings' Fewer GPU Batches gone (group
`flushcap`: on a planted install whose `settings.conf` has `flushcap=on`, `som.sh settings`
doesn't list it, `set flushcap` is refused, another setting's change drops it from
`settings.conf` and `env`, and the wrapper sets no `D9MT_FLUSH_CAP`), the release receipt (group `release-receipt`: `scripts/release-receipt.sh` on a planted
git repository and planted release files; each changed input fails verify before a stand-in
`gh`'s upload, a squash merge's equal tree passes), the version table (group `version-table`:
release and development versions in order through `build.sh`'s `bundle_version`, the packaged
wrapper's update check and `Installer.isNewer`, compiled with `swiftc`; a mapping without
1000 + N must fail), the exception ports `hold-launcher` passes on (group `exception-ports`: an
x86_64 probe started behind dead exception ports faults once, through the packaged
`hold-launcher`'s x86_64 slice it gets past the fault with no Rosetta error, and an unhandled
fault still ends it by `SIGSEGV`; the control, the probe itself in `hold-launcher`'s place, must
fail with Rosetta's `failed to send exception`; needs clang and Rosetta, skipped without them),
the architecture guard (group `pe-arch`: `scripts/check-pe-arch.sh` passes the packaged app, and
a made-up i386 `d9mt/d3d9.dll` fails), installed binaries with other bytes under the same version
(group `content-sync`: `som.sh install` on a planted Wine folder, engine and prefix; each changed
file is seen, `rehook` and Reinstall put the app's back byte for byte, a failed copy leaves d9mt's
files as they were, a running game is left alone; the control, versions compared alone, misses it),
the settings kept per renderer (group `settings-sets`: on a planted
install, an earlier version's `settings.conf` seeding both sets; DirectX 12 on and off swapping
the values shown, each set keeping its own, Retina one value for both, `swtor_RC2.exe`'s and
`env`'s DirectX 12 lines DirectX 12's; a DirectX 9-only setting refused while DirectX 12's set is
in effect; a change failing half way put back, a failed switch off Mullion restoring Mullion and the
original `env`, a failed copy leaving no lock; the hook check writing only `settings.conf`, and an earlier
version's install refusing DirectX 12's set until Update; a reader of 0.1.9 getting the DirectX 9
set; macOS 26.3 staying on `dx9`; the set in the session report. Settings greying out the DirectX 9-only rows is checked on
the Mac, by hand), DirectX 12 settings, the macOS 26.4 floor and engine-update `dxmt`/`gptk`
preservation (group `dx12`: release and development builds on macOS 26.4+ and 27.0, default
`mullion-mtl3` driver, release refusal of `set dx12driver` and forcing `mullion-mtl3` over
carried-over dev drivers, a release's hook check leaving a development driver's `env` alone (the app
blocking Play until Update, and its screen measurements, are group `dx12-app`, on the built app),
refusal and DirectX 9 fallback on macOS 26.3, window fitting, and engine
unpack/reinstall keeping `dxgi/dxmt` and `dxgi/gptk` intact without touching d9mt's bridge), bundled
Mullion for DirectX 12 (group `dx12-mullion`: `som.sh set` on a planted install with the engine's
real `dxmt` tree, downloaded once into `.cache/`, and stand-in bundled `Resources/mullion/` trees in
the layout of my fork's builds: Mullion (Metal 3) installed by default in releases without
downloading, release refusal of `set dx12driver` and forcing `mullion-mtl3` over carried-over
`dx12driver=gptk`, dev-build switching across all `DX12_DRIVERS`, `env` naming the build from its
`VERSION`, the engine's files kept as `.stock` and put back byte for byte, d9mt's bridge behind the
tree's `winemetal.so` link untouched, a tree left by Mullion v0.5-alpha.3 switched to the fork's
build or put back with its NVIDIA shims gone, a missing bundled file, a bundle whose `VERSION` names
another commit or another engine's tree refused with nothing changed, a local dev override
(`LOCAL`), `env` without DirectX 12 while Mullion isn't in place, and Native fullscreen kept from
`swtor_RC2.exe` (DirectX 9 only: refused while DirectX 12 is on, `swtor.exe`'s `NativeFullscreen`
its own and `swtor_RC2.exe`'s off, with a control giving it the DirectX 9 value that fails)), the Mullion pin check (group `mullion-pin`:
`scripts/check-mullion-pin.sh` with a stand-in `gh` and planted answers, a commit without a green
push run failing), development builds' D3DMetal import (group
`dx12-gptk`: `som.sh dx12-gptk` on made-up Game Porting Toolkit images, real disk images made
with `hdiutil`, into a planted engine, with a stand-in `codesign`: beta 3's layout imported, the
`.stock` copies and `lib/external` kept, `env` naming the import; another layout, shim, hash or
signature refused with nothing changed; an import that fails halfway puts the engine's own files
and `env` back, and a `gptk_restore` that can't finish keeps the import for the next try),
and the suite's `orphan_as`. That helper starts a stand-in with a rewritten argv[0], as Wine 11 shows its
processes. The argv[0] reaches the rewriting shell in the environment, never on its command line:
a game path there (section 2c's) makes that shell look like the game to `swtor-running.sh` and
the job runner, which then stops the suite's job. Both `orphan` and `orphan_as` return only once
the stand-in runs its program (`orphan_ready`, up to 5 s; a fixed delay sometimes still saw the
shell before its exec), and section 6d waits until its stand-in maps the server file that
`--reap` looks for (`orphan_maps`, an mmap, not an open file). A stand-in that isn't ready fails
the checks after it without running them, while it still runs something else and once after it
ended, so a check (a negative one above all) can't pass without its process. For the same reason section 2b's call by
executable names the launcher's file name outside any app's `Contents/MacOS` (the app checks only
the name): the launcher's own path there would make the call look like the running launcher, the
one process that stops the suite's job (group `is-launcher`). A check runs its `eval` string in
the suite's own shell, so no string may call `exit` outside a subshell: the suite would end there
with no `FAIL` line and no counts. Section 14a checks that over the suite and the fixture groups;
group `eval-exit` checks that check, and the suite's "app files gone" checks on a planted file.
Stand-ins
for `wine`, `wineserver`, `open` and the like fail the run if a check starts one. Under a job
runner (`JOB_ID` and `JOB_ROOT` set) both scripts refuse an output folder that isn't named (the
suite's default is `/tmp/som-sandbox`) or lies in `/tmp` or `$TMPDIR`; the job's adapter puts it
in the job's run directory. The suite then keeps its text output whatever the result, and removes
the sandbox's heavy children (`home/`, `prev-engine/`, `dev-engine/`). After a failure it first
keeps a reproducer set in `repro/`: the run's inputs (`inputs.txt`: the apps' versions and
CDHashes, the official app's version, the scripts' commit, macOS), SWTOR on Mac's files with the
prefix's registry, and its logs. If that copy fails (a full disk), `home/` itself is kept, moved
to `repro/home`.

`scripts/nfprobe.sh` runs the AppKit probe for native fullscreen (`scripts/nfprobe.m`, #96): a
native program, no Wine, no game files and no network, that asks whether macOS takes a borderless
window that covers the screen into a fullscreen Space. It builds the probe with `clang` and runs
each mode with a time limit: a titled, resizable window as the control, then the borderless window
with `FullScreenPrimary` (A), the same made titled and resizable only while in the Space (B, as
SDL2 does), and A and B again with the presentation options `FullScreen|HideDock|HideMenuBar`. Each
run enters the Space, hands activation to a helper app and gets it back, leaves the Space and exits
by itself, and prints the notifications with their times, the window's frame and style before, in
and after, the screen's frame and safe area, the first `nextDrawable` after the return, and a
verdict line: `entered`, `refused`, `failed` or `no verdict`. If the control can't enter and leave,
the session can't judge (a hosted runner, an SSH session): the script prints `no verdict` and
exits 1. `--control-without-toggle` is its failing control, and `--display` adds a run on a second
display that reports what happens to the window when that display goes away. Run it in a logged-in
GUI session that nobody is using: each run takes the screen for a few seconds. The probe isn't part
of the app.

`scripts/test-app-icon.sh` tests the game's icon and name in the Mac driver: it cuts
`swtor_app_icon_path` and `swtor_set_app_identity` out of `patches/winemac-app-icon.patch`, builds
them with a C compiler and runs the first on a readable, a missing, an empty and no
`SWTOR_APP_ICON`, the second on a stand-in LaunchServices with each part missing in turn, and with a
readable, a missing, an empty and no `SWTOR_APP_BUNDLE`. It also checks that the patch sets the
identity before the process becomes a foreground app. Each check runs again on a control without its
guard or in the wrong order, which must fail. `scripts/test-fixtures.sh` runs it in its `app-icon`
group.

`scripts/test-wine-waits.sh` tests what `patches/ntdll-msync-waits.patch` and
`patches/winemac-swtor-mouse.patch` no longer wait for, without Wine or AppKit. Like the native
fullscreen test below, it cuts plain C out of the patches. `scripts/msync-waits-test.c` runs msync's
sleepers and releasers against each other on the system's own wait calls (in turn, many threads at
once, two processes, a wait on two semaphores) and counts wake calls and clock reads.
`scripts/raw-mouse-test.c` times a re-centre against a busy main thread and checks the `RAWMOUSE`
numbers and the pointer's coordinates (notch, Retina, a second display). Each is then built with one
thing broken at a time, such as no sleeper count or the old blocking call, and must fail.
`SANITIZE=thread` runs it under a sanitizer. `scripts/test-fixtures.sh` runs it in its `nativefs`
group.

`scripts/test-nativefs-decide.sh` tests the Mac driver's native fullscreen decision without
AppKit, Wine or a GUI: it cuts the plain C between the "nativefs decision" markers out of
`patches/winemac-native-fullscreen.patch`, builds `scripts/nativefs-decide-test.c` against it with
`clang` and runs it (which windows qualify, the 300 ms and 150 ms waits, d9mt's style-then-frame
order, another screen, the fight guard, failed entries and exits, the player's exit, the settle
after a display change), then builds it against two broken stubs, one that never enters and one
that ignores the player's exit, which must fail. `scripts/test-fixtures.sh` runs it in its
`nativefs` group. `scripts/nfwinprobe.c` is the window probe for the same patch, built like the
keyboard probe and run as `swtor.exe` under the engine with the app's Mac driver: a popup covering
the primary monitor goes windowed (the style, then the rect, as d9mt does), fullscreen again, is
hidden, shown and closed, and every window message it gets is logged without times, so a run with
`NativeFullscreen=y` compares line by line with one with `n` or with the engine's own driver. It
needs a logged-in GUI session and the app active (a click on its window, or a helper that hands
activation over).
