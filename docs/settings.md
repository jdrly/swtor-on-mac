# The window and settings

The main window, the Play SWTOR button and the Settings window in detail. The [README](../README.md) covers install and everyday use.

## Launcher in 0.3

I use one resizable window for setup, Play and maintenance. I open Graphics
with **Cmd+,** and use the arrow keys to switch tabs. In **MetalFX Upscaling**, **Cursor Size** and
overlay **Position**, I use the up and down arrows and press **Return** to
choose an option. **Escape** closes the open menu, confirmation, license
text or drawer in front of me. It leaves the game running.
I open **Patch Notes** and **Social** from the top right and **Legal info**
from the footer. While the game runs, I see the elapsed time and **Show Game**.
I choose from ten built-in Dock icons in **Settings > Launcher**. When I quit, the Dock
returns to the bundle icon. My choice reappears the next time I open the app.
In **Wallpapers**, just below **App Icon**, I choose from eight built-in
backdrops. I save that choice locally on this Mac. My wallpaper pauses when
the window loses focus or is hidden, drops to a still image during gameplay,
and resumes when I return.
If I turn off **Launcher Animations** or turn on **Reduce Motion** in macOS,
I see a still image and the waveform and transitions stop.

## Graphics in 0.3

In **Graphics > Display**, I turn **VSync** on by default for both DirectX 9 and
DirectX 12 and show the toggle under both renderers ([ADR 0019](adr/0019-dx12-vsync-visibility.md)).
On DirectX 9, I override the game's Vertical Sync setting whether VSync is on or
off (`d3d9.presentInterval=1` or `0`). On DirectX 12, when **Frame Rate Limit**
is **Off** (or disabled on AC power with **Only on battery**), VSync caps the
game to the main screen's display limit (60 to 240 FPS, falling back to 60 if
macOS gives no usable rate); with VSync off and no active frame rate limit,
DirectX 12 runs uncapped ([ADR 0017](adr/0017-dx12-display-limit.md),
[ADR 0018](adr/0018-dx12-vsync-on-ac-power.md)). Each renderer shows its own
description under the toggle and saves to the same `vsync` preference.

I leave **MetalFX Upscaling** off by default. On DirectX 9 I can render the
3D scene at **Quality (75%)**, **Balanced (67%)** or **Performance (50%)**
of each display dimension and keep the interface at full resolution. I set
Anti-Aliasing in the game to Off or Medium. DirectX 12 hides the menu and
keeps my choice for the next DirectX 9 session.

I keep the preset when I migrate from 0.1.x. From earlier 0.3 development
builds I read On as Balanced and Off as Off. Once I save settings, those
older builds cannot read the preset names in `settings-03.conf`. My original
0.1.x settings stay intact for rollback.

When I turn **Game Mode** off in **Game & Input**, I keep the game icon in
the Dock and Cmd+Tab. I still see the game name in Cmd+Tab and the menu bar,
but the Dock can label it `wine`. I request Game Mode only when the switch is on.
I apply the Metal HUD to the game and leave the session helpers alone.

In **Graphics > Performance**, I offer **Off**, **30**, **40**, **60** and **120**
for **Frame Rate Limit** on both renderers. I read an older 45 FPS limit as 40.
**Only on battery** stays disabled while **Frame Rate Limit** is **Off**.
When I choose a positive limit with **Only on battery**, that explicit limit
applies only on battery power; on AC power it behaves as **Off**, so DirectX 12
still caps at the main screen's display limit when **VSync** is on and runs
uncapped when **VSync** is off ([ADR 0018](adr/0018-dx12-vsync-on-ac-power.md)).

I save changes in click order. Play waits for them to finish. If a save fails,
I show the error and cancel that launch. If I quit while saving, I keep the
window open when the save fails.

### Performance Overlay in 0.3

In **Graphics > Performance Overlay**, I can show d9mt’s numbers in the
DirectX 9 game. I can use Metal HUD separately, together with the overlay,
or leave both off. I hide the section for DirectX 12 and keep my choices
for DirectX 9, including when the DirectX 12 client is missing.

| Setting | Default | What I can change |
|---|---|---|
| Show Overlay | Off | I can turn the overlay off without resetting the other controls. |
| Lines | FPS, frame time, draws, version | I can also show GPU time, Driver CPU and switches. I keep at least one line selected. |
| Position | Top Right | I choose any corner, the middle of any edge or the center. |
| Offset in Points | X 0, Y 0 | I can move the overlay by up to 4096 points on either axis. Positive X moves right and positive Y moves down. |

I save the overlay in `overlay-03.conf` so older 0.3 builds can read
`settings-03.conf`. I import the previous overlay choices on migration.
If I switch builds, I use **Repair Engine** to refresh the launch scripts.
When I enable the overlay, I record the lines, position and offsets in
the launch receipt, the `SWTOR on Mac overlay:` line in `wine.log` and the
session report’s **Overlay** row.

### Cursor Size in 0.3

In **Game & Input > Controls**, I can choose **1x (Standard)**, **1.5x** or
**2x** next to **Mouse-Look Speed**. I start at 1x. With Retina Mode on,
the game’s 32-pixel cursor takes up only 16 points. At 1.5x it takes up
24 points and at 2x it takes up 32. I keep the same multiplier with Retina
Mode off and when I switch renderers.

I use the Mac driver from Wine `2ac12aa` with the `xbr` filter to smooth
edges while keeping flat areas sharp. The click point scales with the
cursor. The macOS arrow and I-beam keep their usual size.

I close the launcher and game before changing the size. I save it in
`cursor-03.conf` and apply it on Play, Repair or Reinstall in my own
Wine prefix. I leave Broadsword’s files alone. For larger sizes I include
the saved value in Collect Logs and the size requested at launch in the
session report.

### Mouse-Look in 0.3

While I turn the camera, the game hides the pointer and puts it back after
every move. I set `RawMouseWhenCursorHidden=y` for both game clients in my own
Wine prefix, with no switch to turn it off. While the pointer is hidden, the
macOS pointer stays where it is and the Mac driver adds up the movement.
It sends the total as relative motion just before the game reads it.
Putting the pointer back only updates the position Wine keeps, so the
game doesn’t wait for macOS.

The motion includes the pointer speed from System Settings and Retina Mode, and
a trackpad works too. In **Game & Input > Controls** I set **Mouse-Look Speed**
to 0.5x, 1x, 1.5x or 2x. I start at 1x and pass the choice to the driver as
`WINE_MACDRV_MOUSE_SCALE` the next time the game starts.

Mach9 can also read the mouse through GameController's `GCMouse`, for games that
use raw input. The DirectX 9 client doesn't, so I turn that off with
`gcmouse=false` for `swtor.exe` in `WINE_COMPATDB`. The DirectX 12 client keeps
Mach9's default.

## The window in 0.1

- **SWTOR on Mac menu:** *About SWTOR on Mac*, *Check for Updates…*, *Settings…* (⌘,) and
  *Collect Logs…* (see [Getting help](../README.md#getting-help)).
- **Play SWTOR**, the big button once SWTOR on Mac is installed (and at the end of an install),
  opens the official SWTOR app; log in and press Play in its launcher as usual. If the launcher
  or the game already runs, the button says **Show SWTOR Launcher** (or *Show SWTOR*) and
  brings it to the front. It is off, with the reason under it, while the official app is
  missing, the launcher hook is not active (*Repair the Launcher Hook* comes first then) or an
  install runs. Turn on *Quit SWTOR on Mac after launching* in Settings to have the app quit
  once the official app is open.
- **The window** shows the state of this Mac (the official app, Rosetta, SWTOR on Mac, the
  launcher hook, d9mt and the engine) and offers Reinstall, Settings and Uninstall. It looks
  again whenever it becomes active and when the launcher or the game starts or quits. It has
  the look of [swonmac.com](https://swonmac.com), in light and dark: the site's colours and
  typefaces, and behind the whole window a still image of the site's jump point and warp. The
  image is drawn once, so the window costs nothing while it stays open (the warp's animation
  is built but off: [warp-video-loop.md](warp-video-loop.md)).
- **When the game never showed up:** if macOS ended the game's Wine in the last 24 hours because
  the launcher is not allowed in the background, the window says so when it opens, with the
  setting to change and **Open Login Items**; **Dismiss** hides it until it happens
  again (see [Troubleshooting](../README.md#troubleshooting)).
- SWTOR on Mac does not need to be open to play: the official app starts the game on SWTOR on
  Mac's engine by itself.

## Settings in 0.1

SWTOR on Mac > **Settings…** (⌘,), while SWTOR on Mac is installed. A sidebar of panes
(Graphics, Game, Keyboard, Mouse, Play Button, Updates, Troubleshooting; the window opens on
the one used last) and the selected pane's settings. Changes take effect the next time the game starts.

| Pane | Setting | Default | What it changes |
|---|---|---|---|
| Graphics | Retina Mode | on | Wine's Mac driver `RetinaMode` in the prefix's registry (only while the launcher and the game are closed). Off, the game's resolutions go up to the size macOS shows the display at (1920 x 1080 on a 4K display at its default scaling); a higher saved resolution starts at that size |
| Graphics | MetalFX Upscaling | Off | Keeps the interface at full resolution and upscales only the 3D scene. Quality renders at 75% of each dimension, Balanced at 67% and Performance at 50%. With DirectX 9 it needs the game's Anti-Aliasing at Medium or lower: at High or Very High the game draws into a multisampled back buffer, and the 3D scene stays at full resolution. The `metalfx` setting accepts `off`, `quality`, `balanced` and `performance`. |
| Graphics | Vsync | on | `d3d9.presentInterval = 1` in `dxvk.conf` (off: unset) |
| Graphics | Frame Rate Limit | Off | `SWTOR_FPS_LIMIT` in `env` (0, 30, 40, 45, 60): the wrapper gives the game d9mt's `D9MT_FPS_CAP`. Even frame times, for less heat and a longer battery life: with vsync, a cap that divides the refresh rate keeps every frame on screen for the same number of refreshes (30 at 60 Hz: two; 40 at 120 Hz: three); 40 and 45 at 60 Hz keep the load even but show frames for one or two refreshes; at or above the refresh rate with vsync on it does nothing. `wine.log` names it (`frame rate limit:`, then d9mt's `frame cap` line) |
| Graphics | Only on battery | off | `SWTOR_FPS_LIMIT_BATTERY=1` in `env`: the limit only if the Mac draws from its battery when the game starts (the wrapper asks `pmset -g ps` once; nothing watches it while the game runs) |
| Graphics | Video Memory Profile | Automatic | `D9MT_MEMORY_PROFILE` (auto, low, medium, high, ultra, unlimited). The video memory the game is told it has: Low 2 GB, Medium 3 GB, High and above 4 GB. Automatic picks by the Mac's memory: 8 GB Low, 16 GB Medium, 24 GB High, more Ultra |
| Game | Game Mode | on | `SWTOR_GAMEMODE_APP` in `env` |
| Game | Native fullscreen (own Space) | off | `NativeFullscreen=y` for `swtor.exe` in the prefix's registry and SWTOR on Mac's build of Wine's Mac driver in its engine, also with *Game keys by keyboard position* and *Raw mouse-look* off (the engine's own driver doesn't know the option); off, `n` (and the engine's own driver if those two are off too). Only while the launcher and the game are closed. `SWTOR_NATIVE_FULLSCREEN=1` in `env`: the wrapper turns on the driver's `nativefs` debug channel for the game, with and without Debug Logging, and `wine.log` names the setting (`native fullscreen: on` or `off`, and `native-fullscreen=` in the settings line) |
| Game | Show Metal HUD | off | `MTL_HUD_ENABLED=1` in `env`, from the next game start. In the game Shift+F9 hides and shows it; Shift+F12, or a triple-click inside the HUD's area (also while it is hidden), opens macOS's own HUD settings panel (Apple's `libMTLHud`, which has no option to turn that off) |
| Game | Metal HUD Position | Top Center | `MTL_HUD_ALIGNMENT` (top left, top center, top right, center left, centered, center right, bottom left, bottom center, bottom right) while the HUD is on. Top Center keeps the HUD's area away from buttons that get clicked quickly, such as Randomize in character creation (top right, Apple's default) |
| Keyboard | Game keys by keyboard position | off | The game sees every key by its position on a US keyboard (see below): SWTOR on Mac's build of Wine's Mac driver in its engine and `PhysicalKeyboard=y` for `swtor.exe` in the prefix's registry; off, the engine's own driver (only while the launcher and the game are closed) |
| Mouse | Raw mouse-look | on | In 0.1 only (for 0.3 see [Mouse-Look in 0.3](#mouse-look-in-03)): while the game hides the pointer to turn the camera, the mouse's own moves from GameController's `GCMouse`, sent by an input thread of the Mac driver as they come, the macOS pointer frozen (see below): SWTOR on Mac's build of Wine's Mac driver in its engine and `RawMouseWhenCursorHidden=y` for `swtor.exe`; off, `n` (and the engine's own driver if *Game keys by keyboard position* is off too). Only while the launcher and the game are closed |
| Mouse | Mouse-Look Speed | 1× | In 0.1 `RawMouseGameControllerScale` for `swtor.exe` (0.5× to 3×; 0.3 uses `WINE_MACDRV_MOUSE_SCALE`): a factor on the macOS pointer's speed, which raw mouse-look matches at 1× |
| Updates | Check for updates automatically | on | Sparkle's automatic checks and the daily check at the game's start |
| Troubleshooting | Debug Logging | off | `DXVK_LOG_LEVEL=info`, `D9MT_PROFILE=1` (with d9mt's `STATS` and `PACE` lines every second: frame times, and how evenly the game calls Present and how each frame splits into d9mt's share and the rest: d9mt's D3D9 calls on the device from any thread, counted when no other call is open, not the game thread's time), `D9MT_MEMSTATS=1`, `D9MT_DEBUG_FILE=C:\d9mt\flags.txt` (d9mt's live debug flags, see [Logs and debugging](logs-and-debugging.md#debug-logging-session-reports-and-live-d9mt-flags); else `DXVK_LOG_LEVEL=warn`), and `SWTOR_GAME_WINEDEBUG=-all,warn+rawmouse,warn+threadcpu`: the wrapper sets it as the game's `WINEDEBUG`, so the app's Mac driver logs `THREADCPU` (from `swtor.exe` only, `ThreadCpuStats=y` in the prefix) (the CPU time of the game's busiest threads and of the wineserver, once a second) and `RAWMOUSE` (raw mouse-look, once a second while it moves: the moves by source, how often the game re-centred the pointer and how long those calls took, and the motion delivered next to the summed distances from the centre, whose ratio `x` is how often a game that adds those distances up counts the same motion; and a line when it ends because the game's window isn't on the active Space) |
| Play Button | Quit SWTOR on Mac after launching | off | The app quits once **Play SWTOR** has opened the official app (the app's own preference) |

They are kept in `~/Library/Application Support/SWTOR on Mac/settings.conf`; `env` and
`dxvk.conf` are made from it (`som.sh settings`, `som.sh set <key> <value>`). *Quit SWTOR on
Mac after launching* is kept in the app's preferences instead.

*Fewer GPU Batches (Experimental)* (0.1.7 to 0.1.9) is gone. It gave the game d9mt's flush cap,
and since d9mt `b195bc2` (#222) SWTOR's app profile has that cap on, so the switch changed
nothing. SWTOR on Mac no longer sets `D9MT_FLUSH_CAP`: d9mt's profile decides. A `flushcap` line
an older version left in `settings.conf` is read nowhere and goes at the next install or settings
change. A development build's `d9mt-ab.sh flush-cap-off` still turns the cap off for an A/B
([Updates](updates.md)).

**Game keys by keyboard position** is for keyboard layouts whose keys type something else than
a US keyboard's. Wine names a key by what it types in your current layout, so with Czech the
game's key binds and action bars show the number row as *+ ě š č ř ž ý á í é* (French: *& é "
' (*…). With the setting on, the game sees every key by its position on a US keyboard: the
number row is 1–0, the key right of P is `[`, and so on, in key binds and action bars. Typing
in chat still uses your layout (ě š č, dead keys like ´ + e = é, Shift and Option). The
catch: everything follows US positions, so on QWERTZ layouts (Czech, German) the key labelled
Z is *Y* in the game and the other way round. Settings says when your current layout's number
row doesn't type 1–0. It works with the patched Mac driver, which is used only while this
setting or *Raw mouse-look* is on (see [Credits and licenses](../README.md#credits-and-licenses));
changing it needs no Reinstall.

**Native fullscreen (own Space)** lets the patched Mac driver move the game's borderless,
screen-covering window into a fullscreen Space of its own, as Mac games do: the game is its own
tile in Mission Control, and Cmd-Tab and Space swipes slide to and from it. The cost: while
another app is in front the game is hidden, so it isn't drawn, and a recording or stream of the
game from the same Mac freezes at every Cmd-Tab. Settings shows it in every build from 0.1.10 on.
It is off by default, so players opt in. It becomes the default only after testers on M1–M5
report that it's at least as good as today's fullscreen. With the setting on, the driver logs
`NATIVEFS:` lines in `wine.log` (see [Logs and debugging](logs-and-debugging.md)); a driver build
without the option ignores it, and then no `NATIVEFS: on` line comes.

What the driver does with it on (`patches/winemac-native-fullscreen.patch`): the game's window
goes into its Space when it has no title bar and covers one screen's full-screen area, for
300 ms, with SWTOR the active app; it comes out when the game goes windowed or hides the window,
and moves to another screen's Space when the game covers that one. In the Space the Dock and
menu bar are hidden; leave it with Control-Option-Command-F (the Window menu) or the game's
display setting. Leaving by hand keeps the game out until its next switch to fullscreen. With
"Displays have separate Spaces" off and more than one screen it doesn't enter (a Space would
blank the other screens), and after a display change it waits a second before it decides again.
On a notched MacBook display (where macOS always constrains a fullscreen Space below the camera
housing, e.g. 3024x1898 on a 3024x1964 panel), the driver exposes that safe full-screen area to
Wine while Native fullscreen is on so the game enters its own Space at exact 1:1 pixels with
aligned mouse coordinates (and with Native fullscreen off, the game stays borderless fullscreen
filling around the notch). Before *Play SWTOR* opens the launcher (with DirectX 12 off), it runs
`som.sh fit-window` to sync DirectX 9 Fullscreen (Windowed) resolution and origin (`Width`,
`Height`, `WindowX`, `WindowY` in `[Renderer]` of `client_settings.ini`, only when
`FullScreen = true` and `D3DFullScreen = false`) to the target screen's current Retina Mode and
Native fullscreen dimensions, keeping a one-time backup in `backup/client_settings.ini` and
leaving Windowed and Exclusive Fullscreen untouched. A lower resolution you chose in the game, for
example 2560x1440 on a 4K display, stays as it is. The sync only replaces a size that is missing,
larger than the screen, the one it set last (kept in `fit-dx9` in the app's folder, so a display you
unplugged is noticed), or a full-screen size of a connected display: with Retina Mode on or off,
with or without the notch, and the 16:10 size SWTOR switches to on notched displays (3024x1890).
1920x1080 on a 4K display is such a size (its full screen with Retina Mode off), so to play at
1920x1080 there, turn Retina Mode off. A start from Broadsword's launcher alone syncs nothing. If macOS still shrinks a Space unexpectedly
(for example with the menu bar kept visible in full screen on a non-notched display), the driver
leaves the Space (`size-mismatch`) and keeps borderless fullscreen until the next mode switch.

**Raw mouse-look in 0.1** (0.3 works differently, see [Mouse-Look in 0.3](#mouse-look-in-03)) ports [SWGL on Mac](https://github.com/jdrly/swgl-on-mac)'s two mouse
patches to SWTOR. SWTOR has no raw input: while you hold a mouse button it hides the pointer,
reads the pointer's position from its window messages and puts it back to the window's centre
after every move (`SetCursorPos`). Wine's stock Mac driver moves the real pointer for each of
those and drops the moves queued around it, and the moves themselves reach the game once per
screen refresh, about a refresh late, and only when the game's thread next looks at its
messages. With the setting on:

- while the game hides the pointer, the macOS pointer stays where it is (no warps) and the
  game gets the mouse's moves as relative motion; its re-centring only moves Wine's own pointer,
  as on Windows;
- the moves come from GameController's `GCMouse` (around 1000 a second for a typical mouse)
  and an input thread of the driver sends them to the Wine server as they arrive;
- `GCMouse` reports the mouse's own counts, not the pointer's speed, so the driver measures the
  ratio of the two while you turn and sends the counts at that ratio: at *Mouse-Look Speed* 1×
  the camera turns as fast as with the pointer's moves (SWTOR on Mac 0.0.x),
  including your pointer speed in System Settings and Retina mode. Until the first measurement,
  a second or so into the first mouse-look, the pointer's own moves are sent (also through the
  input thread). A device `GCMouse` does not report (a trackpad) keeps the pointer's moves;
- SWG-specific parts stay off for SWTOR: `SetCursorPos` to a recent position is not ignored
  (SWTOR puts the pointer back where mouse-look began), and the prefix keeps Windows mouse
  acceleration settings untouched (SWTOR does not apply them itself);
- the pointer is hidden as before, with a blank cursor image, never by turning the cursor off
  (that would drop the game out of Direct presentation, the Metal HUD's *Direct*);
- mouse-look needs the game's window on the Space you're looking at: if you change Space while
  holding the button and the game stays the active app (an empty desktop), the pointer is free
  there and the game loses the mouse capture, as when you switch to another app. Back on the
  game's Space, holding the button turns the camera again. Mission Control isn't covered: macOS
  doesn't tell apps it opened.

## Performance overlay in 0.1 (DirectX 9)

In 0.1 I use `som.sh set <key> <value>` for the overlay. Drawing the overlay requires [d9mt overlay support](https://github.com/jdrly/d9mt/issues/132).
The overlay and *Show Metal HUD* work independently. You can enable either, both or neither.

| Key | Default | Accepted values |
|---|---|---|
| `overlay` | `off` | `on` or `off`. Turning it off keeps the other three choices. |
| `overlaylines` | `fps,frametime,draws,version` | One or more of `fps`, `frametime`, `gpu`, `draws`, `cpu`, `switches`, `version`, separated by commas without spaces. Only the first occurrence of each is kept. |
| `overlaypos` | `top-right` | `top-left`, `top-center`, `top-right`, `center-left`, `center`, `center-right`, `bottom-left`, `bottom-center`, `bottom-right` |
| `overlayoffset` | `0,0` | `x,y` in points from the anchor. Each must be an integer from −4096 through 4096. |

Older settings files use the defaults for missing keys. The wrapper reads `SWTOR_OVERLAY_ENABLED`,
`SWTOR_OVERLAY_LINES`, `SWTOR_OVERLAY_POS` and `SWTOR_OVERLAY_OFFSET` from `env`. When enabled,
only the DirectX 9 game (`swtor.exe`) gets `D9MT_OVERLAY`, `D9MT_OVERLAY_POS` and
`D9MT_OVERLAY_OFFSET`, including when DirectX 12 falls back to DirectX 9.
The `SWTOR on Mac overlay:` line in `wine.log` and the session report’s *Overlay* row
show the lines, anchor and offset requested at launch.

## DirectX 12 (experimental, macOS 26.4 or later)

The Graphics pane has experimental settings at the end to try Broadsword's DirectX 12 client
(`swtor_RC2.exe`, which the patcher puts next to `swtor.exe`): three in releases (*DirectX 12
(experimental)*, *DirectX 12 Frame Rate Limit*, and *Fit game window to screen*,
always on Mullion (Metal 3)), plus *DirectX 12 Driver* in development builds. DirectX 12 is
off by default in every build and requires **macOS 26.4 or later** (Mullion's feature level `12_0`
needs tiled resources tier 2 / placement sparse resources, added in macOS 26.4; DirectX 9 stays on
macOS 26.0+). On macOS 26.0–26.3, Settings hides the controls with a note explaining why, `som.sh
set dx12*` refuses naming macOS 26.4 (release builds refuse `som.sh set dx12driver` as
development-only on any macOS version), and any carried-over `dx12=on` falls back cleanly to
DirectX 9 (`swtor.exe` and its settings set) and logs why.

DirectX 9 and DirectX 12 each keep their own settings ([ADR 0009](adr/0009-dx12-in-releases-and-bundled-mullion.md)).
Turning *DirectX 12 (experimental)* on or off switches the window to the other set at once. The
game runs with the set of the client that starts: `swtor_RC2.exe` with DirectX 12's, and
`swtor.exe` with DirectX 9's, also when DirectX 12 is on but falls back to it (no
`swtor_RC2.exe`, or its driver not ready). Each `wine.log` says which (`SWTOR on Mac settings
set:`, *fell back* for a fallback), and so do the session report's *Settings set* and Collect Logs.

| Kind | Settings | With DirectX 12 on |
|---|---|---|
| Global | Debug Logging, Check for updates, Retina Mode, MetalFX Upscaling, the DirectX 12 settings, and the window's own *Quit SWTOR on Mac after launching* | one value for both (Wine's Mac driver reads `RetinaMode` for the whole prefix, not per program) |
| Per renderer | Show Metal HUD, Metal HUD Position | DirectX 12's own values |
| DirectX 9 only | d9mt's: Vsync, Frame Rate Limit, Only on battery, Video Memory Profile | off and greyed out (d9mt doesn't run with the DirectX 12 client), the DirectX 9 values kept |
| DirectX 9 only, by Jan's test | Game Mode, Native fullscreen, Game keys by keyboard position, Raw mouse-look, Mouse-Look Speed | off and greyed out: the code would apply them to `swtor_RC2.exe` too, but they didn't work with the DirectX 12 client in Jan's tests (2026-11-26) |

`settings.conf` keeps the DirectX 9 set as before (`key=value`, which earlier releases read as
their own) and DirectX 12's as `dx12.<key>=value`. A file of one set (an earlier version's) gets
both at the hook check when the app opens or before Play: DirectX 12's starts as the settings it
finds, its DirectX 9-only ones off. That check writes `settings.conf` only. Update (or Reinstall,
over an earlier build of the same version) writes `env`, `swtor_RC2.exe`'s values and the wrapper,
and records `settings_sets` in the install manifest. Until then the earlier install runs as it
did, DirectX 12's set and the switch can't change, and while its `env` starts DirectX 12, *Play
SWTOR* asks for Update or Reinstall first (*Show* still works). The same holds when a release build
opens over an install whose `env` starts DirectX 12 with another driver than Mullion (Metal 3)
(for example after replacing a development build): *Play SWTOR* asks for Update or Reinstall first
so the game doesn't launch on the development driver. A `settings.conf` that is there
but can't be read stops every `som.sh` command with one line, before it changes anything, and the
window shows that line in place of its actions (Show still works for a launcher or game that
runs). `settings.conf` is only ever written from a read of it that succeeded.
The files made from the settings hold both sets: `swtor.exe`'s values in the prefix, Retina mode,
`env`'s game settings and `dxvk.conf` are DirectX 9's; `swtor_RC2.exe`'s values and `env`'s
`SWTOR_DX12_HUD` lines are DirectX 12's. A change that fails half way puts `settings.conf`,
`dxvk.conf` and `user.reg` back. If the change can switch the Mac driver or the DirectX 12
driver, it also restores the affected driver files, the install manifest if changed and the exact
previous `env`. For other settings it makes `env` again from the restored settings.

| Setting | Default | What it changes |
|---|---|---|
| DirectX 12 (experimental) | off | `SWTOR_DX12=1` in `env`: when the launcher starts `…\retailclient\swtor.exe`, the wrapper starts `swtor_RC2.exe` from the same folder with the same arguments. If that file isn't there, it starts `swtor.exe` as always and says so in `wine.log` and `hold.log`. Only while the launcher and the game are closed (it changes the prefix's registry) |
| DirectX 12 Driver *(development builds)* | Mullion (Metal 3) | `SWTOR_DX12_DRIVER` in `env`: `mullion-mtl3` (default), Mullion as my fork [jdrly/mullion](https://github.com/jdrly/mullion) builds it on Metal 3 (the wrapper sets `MULLION_D3D12_METAL4=0` for the game), `mullion`, Mullion on Metal 4 where the GPU has it, `gptk`, Apple's D3DMetal from the engine (Metal 4 where macOS has it), or `gptk-mtl3`, D3DMetal on Metal 3 (`D3DM_MTL4=0`). Release builds hide this selector, refuse `som.sh set dx12driver`, and always run on `mullion-mtl3` regardless of any value carried over in `settings.conf` from a development build. Only while the launcher and the game are closed (a switch to or from Mullion changes the engine's files) |
| DirectX 12 Frame Rate Limit | off | In releases (which always use Mullion (Metal 3)) and with a Mullion driver in development builds, `MULLION_CONFIG="d3d12.preferredMaxFrameRate=<n>"` in `env` (off: no line), one of the Frame Rate Limit's rates: Mullion's option for the most frames a second the DirectX 12 client presents. `env` has one `MULLION_CONFIG` line, its options separated by `;`. With a D3DMetal driver in a development build it does nothing. The Frame Rate Limit above is d9mt's and doesn't reach the DirectX 12 client |
| Fit game window to screen | on | The DirectX 12 client saves its window's place and size (`WindowX`, `WindowY`, `Width`, `Height` in `[Renderer]` of `client_settings_DX12.ini`) at every move or resize while it runs, and opens there, so a window macOS once made smaller stays small. With this on, *Play SWTOR* runs `som.sh fit-window` before it opens the launcher: the four keys get the visible area, below a title bar, of the screen that holds the window's saved centre (the main screen if none does, a display unplugged), in Wine's pixels (points × 2 with Retina mode), and `DX12_RenderWidth`/`DX12_RenderHeight` (when present) are updated to match `Width`/`Height` so switching displays does not leave stale render dimensions. A lower render size you chose stays: they change only when they had the window's old size, the last fitted one (kept in `fit-dx12` in the app's folder) or a connected display's full size, or are larger than the window. A missing window key is added at the end of `[Renderer]`; every other line stays byte for byte. The first change keeps the game's own file as `backup/client_settings_DX12.ini` in the app's folder. No file yet, no `[Renderer]` section or a file that can't be read: nothing is written. A start from Broadsword's launcher alone changes nothing. `rehook.log` has a `fit-window:` line with the screen and the numbers. Off: the window keeps the size you gave it |

With the setting on:

- `env`'s `WINE_COMPATDB` gets a second rule, `name=swtor-dx12;exe=swtor_RC2.exe;dxgi=dxmt` for
  Mullion, `dxgi=gptk` for D3DMetal: the DirectX 12 client gets that DXGI tree, every other
  process keeps wined3d. A rule that names an exe applies after the `exe=*` rules, whatever the
  line order;
- with a Mullion driver, the setting installs the bundled Mullion build from
  `Contents/Resources/mullion/` (`MULLION_*` in `som.sh`: commit `376c6da`, signed and notarized
  with the app; `VERSION` checked against `MULLION_COMMIT`) over the engine's
  `dxgi/dxmt` tree, the engine's own files kept as `<name>.stock`, and also places Mullion's
  `d3d12core.dll` in the prefix's `system32` (see [What it
  changes](how-it-works.md#what-it-changes)). A bundle or tree that isn't the expected one is
  refused with the reason, and the setting stays as it was. Another driver or turning the setting
  off puts the engine's own tree back and removes `d3d12core.dll` from `system32`. If Reinstall can't install Mullion,
  it says so and goes on: `env` then leaves DirectX 12 out, with a line saying why, and the game
  starts as `swtor.exe`. Mullion's logs (`swtor_RC2_<dll>.log`), its flight record
  (`swtor_RC2.exe.flight`, written when the GPU removes the device) and its trace log
  (`mullion.log`, with a `MULLION_TRACE_*` switch set by hand) go into SWTOR on Mac's log
  folder (`MULLION_LOG_PATH`, `MULLION_DIAG_PATH`, `MULLION_TRACE_DIR`), so Collect Logs has
  them;
- the client gets Wine's builtin `d3d9` (`WINEDLLOVERRIDES=d3d9=b` from the wrapper, and
  `DllOverrides` under `AppDefaults\swtor_RC2.exe` in the prefix), so d9mt and its Metal bridge
  stay out of the Direct3D 12 process. `swtor.exe` keeps d9mt;
- `AppDefaults\swtor_RC2.exe` gets DirectX 12's set: the mouse-look fix (`GrabPointer` n) and
  `ThreadCpuStats` y, and *Game keys by keyboard position*, *Raw mouse-look* and its speed and *Native fullscreen*
  off (DirectX 9 only), whatever `swtor.exe` has;
- with a Mullion driver and Debug Logging on, the wrapper turns on my fork's diagnostic switches
  for the client, which the fork leaves off by default: `MULLION_SESSION_HEADER=1` (a header with
  the build, the Mac, its GPU family and the switches, once per process) and `MULLION_STATS=1` (a
  `STATS` line each second, and `HITCH` and `COMPILE` lines for a frame of 50 ms or more,
  `MULLION_HITCH_MS`'s default) and `MULLION_MEMSTATS=1` (a `DIAG MEM` line every 5 s: Metal's
  allocation, the process footprint, the budget and the system's swap). With Debug Logging off
  it sets none of them (Mullion's `MULLION-MEMORY-PRESSURE` line and fork #63's
  `MULLION-LATE-FENCE:` line past `MULLION_LATE_FENCE_MS`, default 150 ms, `0` disables, are on
  either way);
- two of my fork's safety switches stay off, as its build has them, until each is measured on
  a Mac: `MULLION_D3D12_GUARD_STATIC_RANGES` (shaders keep the bounds checks of buffer views in
  static descriptor ranges) and `MULLION_D3D12_CHECK_RANGES` (a copy, view, root view, descriptor
  index or `ExecuteIndirect` that runs past its resource is dropped or clamped). To try one for
  the next game starts, without editing `env`: `"/Applications/SWTOR on
  Mac.app/Contents/Resources/d9mt-ab.sh" mullion-check-ranges` (or `mullion-guard-static`, or
  both), and `d9mt-ab.sh reset` to turn them off ([Updates](updates.md), *d9mt A/B switches*).
  `wine.log`'s `d9mt-ab:` line and the session report name them. The shader cache keys on both,
  so the first start with one of them on converts the game's shaders again;
- `MULLION_TEX_MSAA_COMPRESSION=auto` is on since fork #44, after the GPU gate on an M1 (no
  lossless compression for multisampled textures and their resolve targets on M1 to M4).
  `d9mt-ab.sh mullion-msaa-compress` (`MULLION_TEX_MSAA_COMPRESSION=1`) turns it off for the
  next starts, to compare. The session report shows the `Mullion: textures` line, which says
  what multisampled textures got;
- a command allocator's `Reset` while lists recorded from it are still on the GPU hands their
  recording to the queues, which keep it until that work is done (upstream's hand-off, since
  fork #50). It replaced fork #17's wait and its switch, `MULLION_D3D12_RESET_WAITS`, so
  `d9mt-ab.sh` has no `mullion-reset-waits-off` any more. Mullion writes one
  `MULLION-RESET-IN-FLIGHT` line per allocator, and with Debug Logging a `RESETINFLIGHT`
  section after `STATS` in a second with one; the session report counts both;
- the session report also shows the `Mullion: present pacing` line (fork #51): the interval the
  game's presents are paced by, the game's own, and whether `MULLION_SYNC_INTERVAL` forced it;
  since fork #55 also the cap (`MULLION_FPS_CAP`'s timer, which takes over from
  `d3d12.preferredMaxFrameRate`, or that one), the path (`pace`), the time between the deadlines
  the game's thread waits for (`periodMs`) and the layer's display sync. Fork #55's switches are
  for testing only, and the app sets none of them: `MULLION_FPS_CAP` (a cap by timer, `20` to
  `1000`), `MULLION_PACE` (`duration`, the default: Metal's minimum duration as before; `wait`:
  the game's thread waits and Metal presents at once) and `MULLION_DISPLAY_SYNC` (`1`: the
  layer's display sync, only with the present thread on). The app sets no
  `MULLION_SYNC_INTERVAL` either, so the game's interval stays. To try them, write them by hand
  into `d9mt-ab.env`, one `NAME=value` line each, with a `MULLION_CONFIG="…"` line if needed:
  `env` reads that file after the settings, so its values win. `d9mt-ab.sh` shows them, `reset`
  removes them, and a call with switches rewrites the file without them. Fork #53's
  `MULLION_METAL4_REUSE_PARTS` is off in the build and only applies to Metal 4, and fork #56's
  `MULLION_D3D12_NATIVE_TESSELLATION` (upstream's tessellation through Metal) is off; the app
  leaves both unset;
- my fork's present thread is on, as its build has it since fork #40
  (`MULLION_PRESENT_THREAD=1`): the DirectX 12 client's presents take their drawable on a thread
  of their own. At a switch away from the game's Space, macOS holds the drawable for about 1.2 s;
  on the commit thread that delayed every fence after the present, which the client takes for a
  hung GPU and crashes. `d9mt-ab.sh mullion-present-off` turns it off for the next starts, to
  compare. `wine.log` has `Mullion: present thread=1` (or `=0`), `Mullion: present dropped=`
  for the frames the thread didn't show, and `mullion: nextDrawable blocked <ms> ms` for each
  drawable macOS held 50 ms or more; the session report counts all three;
- the first DirectX 12 start after an update to a Mullion build with another codegen id (the
  `VERSION`'s `codegen:` line) converts the game's shaders again, once. `376c6da` keeps
  `dcaa47a`'s, `6ef43e2`'s and `f52b91e`'s `4e3ece09bd25` (airconv 123: all changes through fork #140
  leave the shader converter unchanged; fork #56 merged upstream's fourth batch, whose converter
  generated other code for the game's shaders). `376c6da`'s first start still converts them once
  more: since fork #139 their keys name the GPU by its model, not by an ID macOS gives anew at every
  restart of the Mac, so from then on they survive a restart. Since fork #50 the shader store keeps one
  converter version's conversions in a file of its own, `shaders_<metal>.v<tag>.db` in
  Mullion's cache folder, and that first start removes the other versions' files, the pipeline
  archive's too, for the Metal version it runs on (a Metal 3 start leaves Metal 4's files, and
  the other way round). Since fork #56 a pipeline the archive holds is made at its first draw; with
  Debug Logging, an `ARCHIVEDRAW` section after `STATS` counts them and the time the draws waited
  (the session report has no row for it yet). `1505f87`'s was `d30199ca92d3` (airconv 115:
  fork #50 merged upstream's third batch and made the store one file per converter version,
  removing the old `shaders_<metal>.db`; fork #53 added a parameter to the bridge's Metal 4
  command buffers), `8b3fb93`'s `ba4acd12d433`
  (fork #49 reverted #39 and #47: their row of zeros only worked around a report of Metal's
  validation, which fork #48 traced to validation itself), `e26baa3`'s `22a246eb0364`,
  `9ec669c`'s and `fbbf25e`'s `977550d594f2`, `efee691`'s `c47044c8bf4a`;
- `wine.log`'s header names it: `SWTOR on Mac DirectX 12: swtor_RC2.exe, driver mullion-mtl3
  (dxgi=dxmt), MULLION_D3D12_METAL4=0, MULLION_SESSION_HEADER=1, MULLION_STATS=1, MULLION_MEMSTATS=1, Mullion (jdrly/mullion 376c6da),
  v0.5-alpha.3-501-g376c6dae, codegen 4e3ece09bd25 airconv 123` (the Mullion switches and
  `MULLION_CONFIG` the client got, the pin, then the `git describe` line and the codegen line of
  the build's `VERSION`), or in development builds `driver mullion (dxgi=dxmt)` or `driver gptk (dxgi=gptk), D3DMetal 4.0b2 (the
  engine's)`, with `MULLION_D3D12_METAL4=0` or `D3DM_MTL4=0` for a Metal 3 driver. The D3DMetal
  comes from the framework's `Info.plist`, or from the import (see below).

Off, `env` is the same as without the setting, and the `AppDefaults\swtor_RC2.exe` keys go.
Reinstall writes or removes them by the setting too, and Uninstall removes the prefix with them.

### D3DMetal from a Game Porting Toolkit (DirectX 12, development builds)

The engine carries Apple's D3DMetal from Game Porting Toolkit 4.0 beta 2. A development build
can use a newer one, 4.0 beta 3, for the DirectX 12 client. You download the toolkit from
Apple yourself. SWTOR on Mac never downloads, bundles or uploads Apple's files. With the
launcher and the game closed, run in Terminal:

```sh
"/Applications/SWTOR on Mac.app/Contents/Resources/som.sh" dx12-gptk ~/Downloads/Game_Porting_Toolkit_4.0_beta_3.dmg
```

It opens the image read only, and the evaluation environment image inside it. If Apple's licence
agreement shows up, it asks you in Terminal. Then it checks the layout before it changes
anything: `redist/lib` with `libd3dshared.dylib` and `D3DMetal.framework`, both signed by Apple,
and exactly beta 3's shims (`d3d10`, `d3d11`, `d3d12`, `d3d12core`, `dxgi`, `nvapi64`,
`nvngx-on-metalfx`). Any other image is refused and nothing changes. The shims replace the
engine's in `lib/wine/dxgi/gptk` (the engine's stay as `.stock`, and `nvngx-on-metalfx` becomes
`nvngx`). Apple's two libraries go to `lib/external/gptk-import`, and only the DirectX 12
client loads them. `lib/external`'s own pair stays as it is, because every Wine process, the
launcher and the DirectX 9 game included, loads that `libd3dshared.dylib`. The version it
imported goes into `lib/external/gptk-import/IMPORTED`, and `wine.log` names the D3DMetal each
DirectX 12 start ran.

Reinstall (and *Update to <version>* after an app update) puts the engine's own D3DMetal back,
so run the command again after either. Uninstall removes the engine with it.
