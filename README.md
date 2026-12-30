# SWTOR on Mac

**0.3 development branch.** I’m building a new launcher for macOS 27. On macOS 26 I link to
[v0.1.18.1](https://github.com/jdrly/swtor-on-mac/releases/tag/v0.1.18.1), the release described below.
I ask before upgrading a 0.1.x install. Play checks the hook through `backend/main.sh prepare-play`.
Show Game brings a running session forward. I lock renderer changes and defer update relaunches
until the session ends. Closing the window leaves the game running. I pin Mach9 v0.8.1,
the Wine and FEX replacements, d9mt `f92d2a0` and Mullion in [prebuilt.lock](prebuilt.lock).
I use stand-ins for PR checks.
See [Building 0.3](docs/building.md) and [ADR 0010](docs/adr/0010-mach9-arm64.md).

I check *Only on battery* when the game starts. I apply the Frame Rate Limit through
d9mt on DirectX 9 and a session config for Mullion on DirectX 12. I leave the game's
settings files alone. On DirectX 9 I can choose Off, Quality (75%), Balanced (67%)
or Performance (50%) for [MetalFX Upscaling](docs/settings.md#graphics-in-03).
I set Anti-Aliasing in the game to Off or Medium for upscaling.

I apply **Native Fullscreen** only to the two game clients. When it’s on, I ask
Wine to place the top of the desktop below the camera housing. When it’s off,
I leave that space available. I disable emulated display mode changes throughout
the Wine session so the game and its helpers agree on the top edge.

I include the latest [launch receipt](CONTEXT.md#settings-and-diagnostics) in Collect Logs
as `logs/launch-receipt.txt`. If a component changed, a native `d3dx9_43.dll` is in the
game folder or prefix, or the renderer settings disagree, I stop before starting the
game and record the reason under `verification`.

I request Wine's `eventcount` wake mode for both game clients and record the
request in the launch receipt. With **Debug Logging** on, I include Wine's
`heat-*.log` counters in Collect Logs when the logs folder is safe to use.
I check the mode in Wine's log to see whether the engine used it.

I copy the old player settings into the Mac user's profile on upgrade. On the first
Play I look for a compatible DirectX 9 pipeline state cache. I keep DirectX 12
shaders separate so I can roll back safely. I keep the last five verified starts
in [the session logs](docs/adr/0012-arm64-cache-profile-and-log-capture.md).

I use **Ignore Keyboard Layout for Keybinds** in Game & Input to bind keys by
position. In Maintenance I can **Check Now** independently of Automatic Updates.
**Collect Logs** shows **Collecting…** until it finishes.

## Current release (0.1.18.1)

SWTOR on Mac is a free macOS app for people who play Star Wars: The Old Republic with
Broadsword's official Mac app on Apple Silicon. It installs a newer Wine engine and the
[d9mt](https://github.com/jdrly/d9mt) graphics driver underneath the official app. The game's
Direct3D 9 calls then go straight to Metal, and macOS turns on Game Mode for the game.

You still log in and press Play in the official launcher, and the launcher looks and works the
same. SWTOR on Mac doesn't download or change the game or the launcher, and it doesn't touch the
game's memory or network traffic. In the official install it moves Broadsword's two Wine
preloaders aside and puts its own wrapper in their place. Uninstall puts them back the way
Broadsword ships them.

SWTOR on Mac is an unofficial community project. It is not made, endorsed or supported by
Broadsword Online Games, Electronic Arts, Lucasfilm or Disney, and you use it at your own risk.
Its developer, Jan Drlý, answers all questions about it as Pharaphobia on
[Discord](https://discord.gg/AnV3fZWz2b) and in
[GitHub issues](https://github.com/jdrly/swtor-on-mac/issues). Please don't send reports about
SWTOR on Mac to Broadsword or SWTOR customer support.

<img src="docs/screenshots/installed.png" width="720" alt="The SWTOR on Mac window after an install">

## Contents

For players:

- [What it does](#what-it-does)
- [Current version](#current-version)
- [Install](#install)
- [What to expect](#what-to-expect)
- [Getting help](#getting-help)
- [Troubleshooting](#troubleshooting)
- [Known issues](#known-issues)
- [Uninstall](#uninstall)

For developers, and anyone who wants to see exactly what it changes:

- [How it hooks into the official app](#how-it-hooks-into-the-official-app)
- [Game start](#game-start)
- [The stack](#the-stack)
- [Patches](#patches)
- [Testing](#testing)
- [Building and releasing](#building-and-releasing)
- [Pinned components](#pinned-components)
- [Documentation](#documentation)
- [Credits and licenses](#credits-and-licenses)

## What it does

The official Mac app runs the Windows game on Wine. SWTOR on Mac keeps that design and replaces
the parts underneath it:

- The game runs on CrossOver 26.3 with Wine 11, the engine that
  [SWGL on Mac](https://github.com/jdrly/swgl-on-mac) also uses. SWTOR on Mac downloads it
  at install time from [jdrly/wine-engine](https://github.com/jdrly/wine-engine), a copy of
  athei's release, and checks it against a pinned sha256.
- d9mt translates the game's Direct3D 9 calls to Metal. It compiles shaders for Metal and caches
  them on disk.
- macOS gives the game Game Mode. Retina Mode, on by default, lets the game render at the
  display's full resolution. Without it the game goes up to the resolution macOS shows the
  display at, such as 1920 x 1080 on a 4K display at its default scaling.
- The game gets its own copy of Broadsword's Wine prefix, so your game settings come along and
  Broadsword's prefix stays as it was.

The app itself is a small window with an Install button, a Play SWTOR button and a Settings
window. Settings has Retina mode, vsync, a frame rate limit for heat and battery, the video memory
d9mt reports to the game, Game Mode, the Metal HUD, game keys by keyboard position for non-US
layouts, raw mouse-look and its speed, debug logging and update checks.
[docs/settings.md](docs/settings.md) explains each one.

The app updates itself with [Sparkle](https://sparkle-project.org). It is signed with a
Developer ID and notarized by Apple. Nothing of SWTOR on Mac runs while the app is closed. There
is no login item and no launchd job.

<img src="docs/screenshots/installing-steps.png" width="360" alt="Installing, with each step listed"> <img src="docs/screenshots/settings.png" width="360" alt="The Settings window"> <img src="docs/screenshots/installed-dark.png" width="360" alt="The installed state in dark mode">

[docs/screenshots](docs/screenshots) has the rest, including the notice, a failed install,
Uninstall and every Settings pane.

## Current version

The current release is [0.1.18.1](https://github.com/jdrly/swtor-on-mac/releases/tag/v0.1.18.1),
published on 24 December 2026. Every release lists its changes on the
[releases page](https://github.com/jdrly/swtor-on-mac/releases) and on
[swonmac.com](https://swonmac.com).

0.1.18.1 fixes the rectangular, blocky patches DirectX 9 could show with Anti-Aliasing on High or
Very High since 0.1.18 ([jdrly/d9mt#304](https://github.com/jdrly/d9mt/pull/304)).

It pins d9mt
[`bb1072f`](https://github.com/jdrly/d9mt/tree/bb1072f1ecef9f9f9b6543d3c48afadeb8f2c493)
(the same store action for depth and stencil when their anti-aliasing resolve is folded into the
pass that drew them, samples kept after a resolve in a pass of its own, and no colour resolve into a
texture the same pass reads) and, as 0.1.18 did, Mullion
[`376c6da`](https://github.com/jdrly/mullion/tree/376c6daefd72873533c5863cd0bae9e9925c9366). Both
keep their shader compilers (d9mt the AIR codegen `25fc2491` of 0.1.8 to 0.1.18, Mullion the shader
converter `4e3ece09bd25` of `f52b91e`), so the shaders 0.1.18 converted stay valid.

[docs/building.md](docs/building.md#d9mt-pin) lists everything the d9mt pin brings, and
[docs/building.md](docs/building.md#mullion-pin) covers the Mullion pin.

Earlier releases: [0.1.18](https://github.com/jdrly/swtor-on-mac/releases/tag/v0.1.18) took waits
off the game's main thread in Wine and in raw mouse-look, showed SWTOR's own icon and name in macOS,
kept a lower fullscreen resolution you chose in the game and kept DirectX 12's converted shaders
across restarts of the Mac,
[0.1.17](https://github.com/jdrly/swtor-on-mac/releases/tag/v0.1.17) added MetalFX
Upscaling, Native fullscreen on notched MacBooks and the fullscreen resolution sync,
[0.1.12.1](https://github.com/jdrly/swtor-on-mac/releases/tag/v0.1.12.1) fixed a
DirectX 9 Metal 4 residency lifetime crash (`d9mt` `141f8d0`),
[0.1.12](https://github.com/jdrly/swtor-on-mac/releases/tag/v0.1.12) fixed notched Native
fullscreen freezes and added DirectX 12 late-fence diagnostics, and
[0.1.11](https://github.com/jdrly/swtor-on-mac/releases/tag/v0.1.11) introduced experimental
DirectX 12 on Mullion (macOS 26.4+), DirectX 9 frame-memory and `d3dx9_43.dll` optimizations, and
scaled lower-resolution fullscreen (`EmulateModeset=y`; 0.3 forces it off with
`emulate_modeset=false` in `WINE_COMPATDB`).

## Install

You need:

- A Mac with Apple Silicon and macOS 26 or later. SWTOR on Mac is developed on macOS 27.
- The official SWTOR Mac app from [swtor.com](https://www.swtor.com), installed in Applications
  and started once so it has set up the game. SWTOR on Mac refuses to install without it.
- Rosetta. macOS offers it the first time you start the official app.
- About 2 GB of free space, and an internet connection for the install. The Wine engine is a
  235 MB download.

Then:

1. Download `SWTOR-on-Mac-<version>.dmg` from
   [Releases](https://github.com/jdrly/swtor-on-mac/releases), open it and drag SWTOR on Mac
   into Applications.
2. Quit the SWTOR launcher and the game.
3. Open SWTOR on Mac and click **Review Notice…**. Read it, tick *I understand and accept the
   risk*, click **Continue** and then **Install SWTOR on Mac**. The
   install takes a minute or two, and the window lists each step as it runs.
4. Click **Play SWTOR**, or start SWTOR from the official app as you always do. Log in and press
   Play in the launcher.

You can run the install again at any time with **Reinstall**. It keeps your game settings and
SWTOR on Mac's settings.

## What to expect

The first minutes of play may stutter, and so may a new area or effect the first time you see
it. d9mt compiles each of the game's shaders for Metal the first time the game uses it, then
caches the result. It also records which pipelines the game used and builds them again in the
background while the next session loads, so later sessions stutter less.

About 30 seconds after you press Play, the official launcher quits and plays the system alert
sound once, as it does without SWTOR on Mac. macOS keeps the launcher's icon in the Dock
as running in the background until the game ends. Don't quit it from the Dock while you play,
because macOS then ends the game with it.

When the official launcher updates its own Wine, it puts Broadsword's files back in place of
SWTOR on Mac's wrapper. The next time you open SWTOR on Mac or click Play SWTOR, it hooks itself
back in. Until then, the game runs on Broadsword's own setup.

SWTOR on Mac checks for its own updates once a day and asks before it installs one. Choose
**SWTOR on Mac > Check for Updates…** to check right away. After an update, click **Update to
&lt;version&gt;** in the window with the launcher and the game closed. That brings the installed
setup up to the app's version. [docs/updates.md](docs/updates.md) has the details.

## Getting help

1. Choose **SWTOR on Mac > Collect Logs…**. After 10 to 30 seconds it saves
   `SWTOR-on-Mac-logs-<date>.zip` to your Desktop. **Show in Finder** shows it there.
2. Create a post in #swtor-on-mac-issues on the
   [SWTOR on Mac Discord](https://discord.gg/AnV3fZWz2b) with the zip and a few lines on what
   happened and when, and tag @Pharaphobia. Or attach both to a
   [GitHub issue](https://github.com/jdrly/swtor-on-mac/issues/new/choose).

Collect Logs replaces your home folder, user name, account names, e-mail addresses and Mac's name
in what it copies. It leaves out serial numbers, device identifiers and the game's command line,
which carries account details. A last check drops any file that still contains one of them and
lists it in `left-out.txt`. [docs/logs-and-debugging.md](docs/logs-and-debugging.md) lists
everything in the zip.

Turn on Settings > Troubleshooting > Debug Logging only when asked. It makes the next game
start's logs much more detailed and costs some performance.

## Troubleshooting

The window shows the state of the official app, Rosetta, SWTOR on Mac, the launcher hook, d9mt
and the engine. Most problems show up there first.

*Official SWTOR app: Not found.* Install it from [swtor.com](https://www.swtor.com) into
Applications and start it once.

*Rosetta: Not installed.* Start the official SWTOR app once. macOS offers to install Rosetta.

*A button says the launcher, the game or Wine is running.* Quit the SWTOR launcher and the game.
SWTOR on Mac's Wine ends by itself a few seconds later.

*Leftover Wine processes.* Click **End Leftover Wine Processes**. Install, Uninstall and the
settings stored in Wine's registry end them first anyway.

*Launcher hook: Removed by launcher update.* Click **Repair the Launcher Hook**. If the launcher
is still updating, SWTOR on Mac waits. Open it again a little later.

*Another Wine wrapper is installed.* Another tool or a manual setup already replaced Broadsword's
Wine preloaders. SWTOR on Mac leaves it alone unless you confirm, and then keeps a copy in
`~/Library/Application Support/SWTOR on Mac/backup/`.

*The launcher closes after Play and the game never shows up.* macOS doesn't allow the launcher
to run in the background. Open System Settings > Login Items, and under *App Background
Activity* turn on Star Wars - The Old Republic, which may be listed as Broadsword. Then press Play
again. SWTOR on Mac's window says when this happened in the last 24 hours, the next Play posts a
notification, and Collect Logs lists the last 7 days.

*An install failed.* The window says why, and the install rolled back. The full log is
`~/Library/Logs/SWTOR on Mac/install.log`. Click **Try Again**, or send the Collect Logs zip.

*The game doesn't start, crashes or looks wrong.* Collect Logs and report it. To compare with the
official setup, uninstall SWTOR on Mac. The official app then runs exactly as Broadsword ships
it. If the problem stays after Uninstall, it isn't caused by SWTOR on Mac.

## Known issues

- A rare GPU error can freeze the whole screen, not only the game. macOS may restart the
  graphical session and return you to the login screen. If it happens, open SWTOR on Mac soon
  afterwards and send the Collect Logs zip, which holds the GPU errors of the last 2 hours.
- On 8 GB and 16 GB Macs the game gets 2 or 3 GB of video memory instead of the official app's
  4 GB, so busy places can show blurry or missing textures. Raise *Video Memory Profile* in
  Settings > Graphics if macOS has memory to spare.
- Raw mouse-look is on by default. If mouse-look feels wrong, turn it off in Settings > Mouse to
  compare, and report it with Debug Logging on. Its speed matches your pointer speed from about a
  second into the first mouse-look.
- With *Game keys by keyboard position* on, keys follow US positions, so on Czech and German
  layouts the game swaps the names of Z and Y.
- With *Native fullscreen (own Space)* on, the game isn't drawn while another app is in front,
  so a recording or stream of it from the same Mac freezes at every Cmd-Tab.
- Retina Mode and the keyboard and mouse settings can only change while the launcher and the game
  are closed, because they live in Wine's registry.
- If you open the Cartel Market right after closing it, the game sometimes ignores the press. It
  does the same on Windows. Press again.
- SWTOR on Mac supports only the official Mac app from swtor.com. It doesn't work with the Windows
  or Steam version in CrossOver or another Wine setup.

## Uninstall

Quit the launcher and the game, open SWTOR on Mac and click **Uninstall…**. It copies your game
settings, UI layouts and key bindings back to Broadsword's prefix first and keeps the previous
ones beside them as `settings-backup-<time>`. Then it puts Broadsword's Wine files back and
deletes SWTOR on Mac's engine, prefix, settings and downloads. Your characters live on the server
and don't change. Logs stay in `~/Library/Logs/SWTOR on Mac`. Then move the app to the Bin.

If the app is gone or Uninstall can't run, you can remove SWTOR on Mac by hand with the Terminal
commands in [docs/how-it-works.md](docs/how-it-works.md#removing-it-by-hand). Unlike Uninstall,
they don't copy your game settings back, and they delete SWTOR on Mac's prefix, which holds your
current UI layouts and key bindings. Copy the settings folder first, as that page describes.

## How it hooks into the official app

```mermaid
flowchart TB
  app["SWTOR on Mac.app<br/>window, som.sh, Collect Logs"]
  subgraph bw["Official install, Broadsword's files"]
    launcher["SWTOR launcher"]
    wine64["Wine/bin/wine64<br/>unchanged"]
    pre["Wine/bin/wine64-preloader<br/>SWTOR on Mac's wrapper"]
    real["Wine/bin-real/<br/>Broadsword's preloaders, moved unchanged"]
    bprefix["Broadsword's Wine prefix<br/>read, cloned once"]
    gamefiles["Game files<br/>read only"]
  end
  subgraph ours["~/Library/Application Support/SWTOR on Mac"]
    env["env, settings.conf, dxvk.conf"]
    engine["engine/<br/>CrossOver 26.3, Wine 11, patched ntdll.so, d3dx9_43.dll and winemac.so, winemetal bridge"]
    prefix["prefix/<br/>d9mt d3d9.dll in system32"]
  end
  app -- "Install" --> pre
  app -- "Install" --> ours
  launcher --> wine64 --> pre
  pre -- "reads" --> env
  pre -- "no env or no engine" --> real
  pre --> engine
  bprefix -. "APFS clone at install" .-> prefix
  engine --> exe["swtor.exe"]
  prefix --- exe
  gamefiles --- exe
  exe --> d3d9["d9mt d3d9.dll"] --> bridge["winemetal bridge"] --> metal["Metal"]
```

The official launcher starts every Wine process through `bin/wine64`, which loads
`bin/wine64-preloader`. Install moves Broadsword's two preloaders into `bin-real/` and puts
SWTOR on Mac's wrapper script, [`src/wine-wrapper.sh`](src/wine-wrapper.sh), in their place. The
wrapper runs each command on SWTOR on Mac's engine and prefix. If those are missing, it hands the
command to Broadsword's own preloader.
[ADR 0003](docs/adr/0003-hook-through-the-preloaders.md) records why the hook sits there.

This is everything Install changes in Broadsword's install, under `~/Library/Application
Support/com.broadsword.swtor/Star Wars - The Old Republic/swtor-precompiled/Libraries/Wine`:

| | Before | After |
|---|---|---|
| `bin/wine64-preloader`, `bin/wine-preloader` | Broadsword's Wine preloaders | SWTOR on Mac's wrapper script |
| `bin-real/` | not there | Broadsword's preloaders, moved unchanged, and two small helpers, `hold-launcher` and `setsid-exec` |

SWTOR on Mac only reads the game files, the launcher app and Broadsword's Wine prefix. It
clones the prefix once with APFS. Everything else lives in its own folders under
`~/Library/Application Support/SWTOR on Mac`, `~/Library/Caches/SWTOR on Mac` and
`~/Library/Logs/SWTOR on Mac`. The only processes it ever ends are leftover Wine processes of its
own engine.

Install is all-or-nothing. It refuses while the launcher or the game runs, prepares everything in
SWTOR on Mac's folders first, changes Broadsword's folder last and rolls back if any step fails.
It records each change in `install-manifest.json`, and Uninstall uses that record to restore the
folder. The sandbox test checks that Uninstall restores Broadsword's folder byte for byte.

The wrapper starts the engine's wineserver in a session of its own, so the game keeps running
after the launcher quits. For the game, `swtor.exe`, it also writes the game's output to
`wine.log` and runs the game through a small app bundle with `LSSupportsGameMode`, so macOS turns
Game Mode on. When the game ends, nothing of SWTOR on Mac
keeps running. [ADR 0005](docs/adr/0005-no-background-helper.md) records that rule.
[docs/how-it-works.md](docs/how-it-works.md) covers every file and step.

## Game start

```mermaid
flowchart TB
  open["Open SWTOR on Mac"] --> rehook1["som.sh rehook<br/>hooks back in after a launcher update"]
  open --> btm24["som.sh btm-check 24h<br/>App Background Activity notice in the window"]
  play["Play SWTOR"] --> rehook2["som.sh rehook"] --> official["Official app opens<br/>log in, press Play"]
  official --> wcall["Each Wine call goes through the wrapper"]
  wcall --> session["hold-launcher --start-session<br/>ends leftovers, starts wineserver -p10"]
  session -- "leftovers ended, exit 3" --> btm1h["som.sh btm-check 1h, detached<br/>notification if macOS ended the last session"]
  session --> isgame{"swtor.exe?"}
  isgame -- "no" --> other["The engine runs the call"]
  isgame -- "yes" --> prep["Daily update check, frame rate limit,<br/>Game Mode link, wine.log"]
  prep --> run["hold-launcher --run-game<br/>swtor.exe on the engine and prefix"]
  run --> holdlog["hold.log: run time, exit code"]
```

Collect Logs, `src/collect-logs.sh`, gathers these files along with system information such as
the macOS version, chip, memory, memory pressure and swap, and the display limit macOS sets. It redacts every file before it goes into the zip:

```mermaid
flowchart LR
  logs["~/Library/Logs/SWTOR on Mac<br/>wine.log and the 4 before it, hold.log, install.log, rehook.log"] --> cl
  conf["env, settings.conf, dxvk.conf, install-manifest.json"] --> cl
  diag["~/Library/Logs/DiagnosticReports<br/>crash, hang and spin reports, 7 days"] --> cl
  ulog["macOS unified log<br/>GPU errors, 2 hours; btm-check, 7 days"] --> cl
  llogs["The official launcher's logs"] --> cl
  gset["The game's client_settings.ini in the app's prefix<br/>its [Renderer] section only"] --> cl
  gset12["The DirectX 12 client's client_settings_DX12.ini<br/>its [Renderer] section only"] --> cl
  cl["collect-logs.sh<br/>redaction, then a leak check"] --> zip["SWTOR-on-Mac-logs-date.zip"]
```

## The stack

| Part | What it is | Where |
|---|---|---|
| The window | A SwiftUI app that runs the installer and shows its progress | [`src/native`](src/native) |
| The installer | `som.sh`, a `/bin/bash` 3.2 script: status, install, uninstall, settings, the hook check | [`src/som.sh`](src/som.sh) |
| The wrapper | The script in the preloaders' place | [`src/wine-wrapper.sh`](src/wine-wrapper.sh) |
| Helpers | `hold-launcher` starts the Wine session and runs the game; `setsid-exec` starts a program in a new session | [`src/helpers`](src/helpers) |
| Wine engine | CrossOver 26.3 with Wine 11, built by athei, downloaded at install time from [jdrly/wine-engine](https://github.com/jdrly/wine-engine) | [ADR 0001](docs/adr/0001-one-engine-crossover-26-3.md), [ADR 0006](docs/adr/0006-engine-downloaded-from-jdrly-wine-engine.md) |
| Graphics | d9mt's `d3d9.dll` and its `winemetal` bridge, Direct3D 9 to Metal | [`prebuilt/d9mt`](prebuilt/d9mt) |
| Wine patches | SWTOR on Mac's builds of Wine's Mac driver, `ntdll.so` and `d3dx9_43.dll` | [`patches`](patches), [`prebuilt`](prebuilt) |
| Updates | Sparkle 2.10.0, with an EdDSA-signed feed | [`build.sh`](build.sh) |
| Collect Logs | The script behind the menu item | [`src/collect-logs.sh`](src/collect-logs.sh) |

The engine's own `ntdll.so`, `d3dx9_43.dll`, `winemac.so` and Wine's `d3d9.dll` stay in place
next to SWTOR on Mac's builds as `.stock` and `.wine` copies.

## Patches

SWTOR on Mac builds three Wine components from the engine's own sources, athei/wine at
[`d23b397`](https://github.com/athei/wine/tree/d23b39774528237cafe49f9a073286f854b779c0) (also
as an [archive in jdrly/wine-engine](https://github.com/jdrly/wine-engine/releases/download/cx-26.3.0-8/wine-d23b39774528237cafe49f9a073286f854b779c0-source.tar.gz)),
with these patches:

- [`patches/ntdll-msync-alert-fd.patch`](patches/ntdll-msync-alert-fd.patch). CodeWeavers' msync
  port stores a thread's msync alert index in the field where Wine 11 keeps the thread's alert
  file descriptor. When a thread that did an alertable wait exits, Wine closes that field as a
  descriptor, which closes an unrelated file, pipe or kqueue. With msync on, the patch leaves it
  alone, the same guard as athei/wine `12927acab0` on another branch.
- [`patches/ntdll-foreign-thread-faults.patch`](patches/ntdll-foreign-thread-faults.patch). When
  a thread Wine didn't create faults, such as one of Metal's own threads, Wine's signal handler
  looks for that thread's Wine data, finds none and faults inside itself. The process then hangs
  on one busy core, with no crash report and nothing in `wine.log`. The patch gives such a fault
  its default action, so the process ends with that signal instead of hanging. It is
  OmniTroid/wine#8, ported to these sources. Wine's own threads take the same path as before.
- [`patches/ntdll-msync-waits.patch`](patches/ntdll-msync-waits.patch). When one
  thread hands work to another through a semaphore, msync made a system call to wake that thread
  on every release, awake or not. A release now makes the call only when a thread may be asleep on
  the semaphore, in this process or another. A wait also reads the clock only when it is about to
  sleep. The `ntdll.so` built with these three patches is always installed.
- [`patches/d3dx9-fixed-copies.patch`](patches/d3dx9-fixed-copies.patch) and
  [`patches/d3dx9-clean-constant-tables.patch`](patches/d3dx9-clean-constant-tables.patch) make
  D3DX9's effect calls cheaper without changing what they do. The effect setters and the shader
  constant store copy values of the common sizes inline instead of calling `memcpy`, and a
  shader's constant walk is skipped when nothing it reads changed since its last upload, since
  the walk would upload nothing. The device and the state manager get the same calls as before.
- [`patches/d3dx9-counters.patch`](patches/d3dx9-counters.patch) writes one `D3DX9-COUNTERS`
  line a second to `wine.log` with the counts of the effect calls, only while
  `WINE_D3DX9_COUNTERS=1` is set. It is there to measure what the effects cost.
- [`patches/d3dx9-equal-sets.patch`](patches/d3dx9-equal-sets.patch): with
  `WINE_D3DX9_SKIP_EQUAL_SETS=1`, which the wrapper sets for the game only, an effect setter
  that writes the value a parameter already holds leaves it clean, as Wine's `SetFloat` and
  `SetInt` already do. A game that sets every parameter again at each effect phase then doesn't
  rerun the shaders' preshaders or upload unchanged constants at the next commit. The device ends
  up with the same values at every draw.
- [`patches/d3dx9-scene-scale.patch`](patches/d3dx9-scene-scale.patch) lets shaders and
  preshaders use the scaled scene dimensions and texel steps when `D9MT_SCENE_SCALE` is set.
  Only `renderTargetSize` and `screenSize` vectors matching the current single-sample
  backbuffer qualify.
  The `d3dx9_43.dll` (x86_64) built with all five patches is always installed.
- [`patches/winemac-physical-keys.patch`](patches/winemac-physical-keys.patch) for *Game keys by
  keyboard position*. The game sees each key by its position on a US keyboard, while chat still
  types in your layout.
- [`patches/winemac-swgl-relative-mouse.patch`](patches/winemac-swgl-relative-mouse.patch) and
  [`patches/winemac-swgl-input-thread.patch`](patches/winemac-swgl-input-thread.patch), unchanged
  copies of SWGL on Mac's mouse-look patches. While the game hides the pointer, the macOS pointer
  stays put and the game gets relative motion from GameController's `GCMouse`. An input thread
  sends those moves to the Wine server as they arrive, about 1000 a second for a typical mouse.
  Stock Wine moves the real pointer for every `SetCursorPos` the game calls and delivers moves
  about one display refresh late.
  These patches are for 0.1; for 0.3 see [Mouse-Look in 0.3](docs/settings.md#mouse-look-in-03).
- [`patches/winemac-swtor-mouse.patch`](patches/winemac-swtor-mouse.patch), SWTOR's changes to
  those two. It matches the camera speed to the pointer speed set in System Settings and turns
  off the parts SWG needs and SWTOR doesn't. The game no longer waits for the app's main thread
  when it re-centres the pointer in mouse-look or asks where the pointer is.
- [`patches/winemac-native-fullscreen.patch`](patches/winemac-native-fullscreen.patch), *Native
  fullscreen (own Space)*: the game's borderless fullscreen window goes into a fullscreen Space of
  its own and out again, without the size-move messages and waits of a stock transition.
- [`patches/winemac-app-icon.patch`](patches/winemac-app-icon.patch): the game's Dock and Cmd+Tab
  icon comes from the official app's `.icns`, with the margin macOS icons have. Stock Wine makes one
  from the exe's icon that fills the whole square and looks larger than other apps'. The game is
  also named *Star Wars - The Old Republic* there and in the menu bar, not *wine*.

SWTOR on Mac installs the patched Mac driver only while *Game keys by keyboard position*, *Raw
mouse-look* or *Native fullscreen (own Space)* is on. The build scripts, [`scripts/build-ntdll.sh`](scripts/build-ntdll.sh),
[`scripts/build-d3dx9.sh`](scripts/build-d3dx9.sh) and
[`scripts/build-winemac.sh`](scripts/build-winemac.sh), also build an unpatched copy. They check
that it matches the engine's own file and that the patches change only the functions they target. Upstream Wine has no fix for the `SetCursorPos` mouse-look problem yet, so the mouse
patches stay.

d9mt carries its own changes. Its [repository](https://github.com/jdrly/d9mt) has them, and
[docs/building.md](docs/building.md#d9mt-pin) lists the ones in the pinned commit.

## Testing

Every pull request and every push to `main` runs
[`.github/workflows/checks.yml`](.github/workflows/checks.yml). It lints the scripts with
shellcheck and the workflows with actionlint, checks the scripts' syntax under macOS's
`/bin/bash` 3.2, builds the app on macOS 27 with Xcode 27, checks that every binary in it runs on
macOS 26, runs the installer in an empty sandbox and runs the fixture checks on the packaged
app. I also run the launcher model and render nine previews from the built app
([docs/building.md](docs/building.md)).

The installer's end-to-end test needs the official app, so it runs on a developer's Mac, never
against the real install:

- [`scripts/test-sandbox.sh`](scripts/test-sandbox.sh) builds a sandbox from an APFS clone of
  Broadsword's Wine folder and a stand-in for the official app. It runs Install, every setting,
  Reinstall, a simulated launcher update, leftover Wine processes, a failed install, Collect Logs,
  updates from and back to older releases, and Uninstall. Uninstall must restore Broadsword's
  folder byte for byte and leave no Wine process behind.
- [`scripts/test-btm.sh`](scripts/test-btm.sh) tests the background activity check on planted
  log lines.
- [`scripts/test-fixtures.sh`](scripts/test-fixtures.sh) runs the checks that need neither the
  official app nor Wine. CI runs it too.
- [`scripts/test-update.sh`](scripts/test-update.sh) tests app updates with two signed builds and
  a local feed.

`SWTOR_ON_MAC_ROOT=/abs/dir` moves every path the installer uses under one folder, and
`SWTOR_ON_MAC_DRY_RUN=1` prints the changes without making them. The app passes both on.
[docs/testing.md](docs/testing.md) describes each check.

## Building and releasing

`scripts/build-d9mt.sh`, `scripts/build-winemac.sh` and `scripts/build-ntdll.sh` build the
binaries in `prebuilt/` reproducibly from pinned sources. `build.sh` assembles `dist/SWTOR on
Mac.app` from a fresh clone and needs Xcode 27. Agents build, sign, notarize, check and
publish every release on my Mac, which holds the signing certificate and Sparkle's EdDSA key,
with no approval step. Before publishing, a binary-diff gate compares the release's app with the
release candidate I played and with the last release, and `scripts/release-receipt.sh verify`
checks the files and the source tree against the build's receipt. No workflow builds or signs a release.
[docs/building.md](docs/building.md) has the build and release steps,
[docs/developing.md](docs/developing.md) the unified DirectX 9 and DirectX 12 local development
workflow, and [ADR 0007](docs/adr/0007-releases-from-the-maintainers-mac.md) the reasons releases
are built on my Mac.

## Pinned components

| Component | Source | sha256 |
|---|---|---|
| Wine engine `cx-26.3.0-8`, CrossOver 26.3 with Wine 11.0, x86_64 WoW64 | [jdrly/wine-engine cx-26.3.0-8](https://github.com/jdrly/wine-engine/releases/download/cx-26.3.0-8/wine-cx-26.3.0-8-macos-x86_64.tar.xz) | `1976c3310a1f8be2f8e9a46fcb524f77b4316df3d281d94af2c8542bef60456d` |
| Mullion `376c6da`, my fork's build, bundled in the app (installed when DirectX 12 is on with a Mullion driver on macOS 26.4+; Mullion on Metal 3 by default and always in releases) | [jdrly/mullion swtor-builds](https://github.com/jdrly/mullion/releases/download/swtor-builds/mullion-swtor-376c6daefd72873533c5863cd0bae9e9925c9366.tar.xz) | `19abdd1c8a7964cdb5dc643bf210737ddfe89f5bc7c5f0405911bb38f86e1603` |
| Sparkle 2.10.0, bundled | [sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle/releases/tag/2.10.0) | `c2bf58aa8387266ac179357b1415d6f2635f044da8be41042af32425dae6da0c` |
| d9mt `bb1072f`, bundled in `prebuilt/d9mt` | [jdrly/d9mt](https://github.com/jdrly/d9mt/tree/bb1072f1ecef9f9f9b6543d3c48afadeb8f2c493) | see `prebuilt/d9mt` |
| Wine sources for the Mac driver and `ntdll.so`, athei/wine `d23b397` | [athei/wine](https://github.com/athei/wine/tree/d23b39774528237cafe49f9a073286f854b779c0), codeload tar.gz; the same archive in [jdrly/wine-engine](https://github.com/jdrly/wine-engine/releases/download/cx-26.3.0-8/wine-d23b39774528237cafe49f9a073286f854b779c0-source.tar.gz) | `7002111d61bbf28e88cc2504080747d27d074907a7e278f6c78cf6cefe09746e` |
| llvm-mingw 20261006, only to configure that build | [mstorsjo/llvm-mingw](https://github.com/mstorsjo/llvm-mingw/releases/tag/20261006) | `a7a19b11048e89372637d26279cdb7c430ed3cf8c1e224310421312bf986ebf6` |

Release 0.1.18.1 was built from `main` with d9mt `bb1072f` and Mullion `376c6da`. Release 0.1.18 was built from `main` with d9mt `aff5c3e` and Mullion `376c6da`. Release 0.1.17 was built from `main` with d9mt `5e29745` and Mullion `dcaa47a`. Release 0.1.12.1 was built from the `release/0.1.12.1` branch with d9mt `141f8d0` and Mullion `6ef43e2`. Release 0.1.12 was built from `main` with d9mt `2b73bb9` and Mullion `6ef43e2`. Release 0.1.11.1 was built from the `release/0.1.11.1` branch with the d9mt and Mullion builds
0.1.11 shipped. Release 0.1.11 was built from `main` with d9mt `99fb1f0` and Mullion `f52b91e`. Release 0.1.10 was built from `main` with d9mt `b195bc2`. Release 0.1.9 was built from `main` with d9mt `9b64581`. Release 0.1.8 was built from `main` with d9mt `f5439a6`. Release 0.1.7.1 was built from `main` with d9mt `1d33ea4`, as was release 0.1.7. Release 0.1.6 was built from `main` with d9mt `b532e9c`. Release 0.1.5.1 was built from the
`release/0.1.5` branch with the d9mt build it shipped.

## Documentation

- [docs/settings.md](docs/settings.md): the window, the Play SWTOR button and every setting.
- [docs/updates.md](docs/updates.md): app updates, the engine download and development builds.
- [docs/logs-and-debugging.md](docs/logs-and-debugging.md): what Collect Logs collects, Debug
  Logging, session reports and d9mt's live debug flags.
- [docs/how-it-works.md](docs/how-it-works.md): every file SWTOR on Mac changes or creates, the
  wrapper, launcher updates and removal by hand.
- [docs/testing.md](docs/testing.md): the sandbox test and the fixture checks.
- [docs/building.md](docs/building.md): building and releasing.
- [docs/developing.md](docs/developing.md): local DirectX 9 and DirectX 12 development (local
  d9mt and Mullion builds, engine layout and test loop).
- [docs/adr](docs/adr/index.md): the design decisions.
- [CONTEXT.md](CONTEXT.md): the terms the project uses.
- [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md).

## Credits and licenses

- Star Wars: The Old Republic, its launcher and its game files belong to their owners,
  Broadsword Online Games, Electronic Arts, Lucasfilm and Disney. SWTOR on Mac ships none of
  them.
- [d9mt](https://github.com/jdrly/d9mt) by Jan Drlý is a fork of neo773's
  [d9mt-v2](https://github.com/neo773/d9mt-v2) with code from DXVK and DXMT. It is under the
  zlib license, and its winemetal bridge under LGPL-2.1-or-later, with its source in `bridge/` of
  the pinned commit. Its licenses and notices ship in the app under `Resources/Licenses/d9mt`.
- [Wine](https://www.winehq.org), LGPL-2.1-or-later, comes from CodeWeavers'
  [CrossOver 26.3 sources](https://www.codeweavers.com/crossover/source) with athei's patches in
  [athei/wine](https://github.com/athei/wine), built and bundled by athei. athei's release of
  the engine is gone, so [jdrly/wine-engine](https://github.com/jdrly/wine-engine/releases/tag/cx-26.3.0-8)
  hosts the same file, byte for byte, next to the Wine source it was built from. SWTOR on Mac
  downloads the engine from there at install time and doesn't bundle it.
- Wine's Mac driver and `ntdll.so`, LGPL-2.1-or-later, are built from the engine's sources with
  the [patches](#patches) above. They ship in the app with Wine's license and the patches under
  `Resources/Licenses/winemac` and `Resources/Licenses/ntdll`.
- [Sparkle](https://sparkle-project.org) handles app updates. It is under the MIT license, with
  bsdiff and other notices in the app under `Resources/Licenses/sparkle`.
- I use Launcher Kit (MIT) and Barlow Condensed (SIL Open Font License 1.1) in the 0.3 window.
- SWTOR on Mac follows the example of [SWGL on Mac](https://github.com/jdrly/swgl-on-mac).

[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) lists what the app bundles and what it downloads
at install time, with their licenses. The app has the same file under `Resources/Licenses`.

STAR WARS is a registered trademark of Lucasfilm Ltd. Star Wars: The Old Republic and SWTOR are
trademarks of their respective owners. Mac is a trademark of Apple Inc.

## License

The code in this repository is under the [zlib license](LICENSE). The patches in `patches/`
change Wine and so stay under Wine's LGPL-2.1-or-later. The files in `prebuilt/` and everything
the build or the installer downloads keep their own licenses. d9mt's are in `prebuilt/d9mt`, the
Mac driver's in `prebuilt/winemac` and `ntdll.so`'s in `prebuilt/ntdll`.
