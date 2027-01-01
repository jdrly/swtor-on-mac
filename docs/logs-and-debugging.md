# Logs and debugging

What Collect Logs puts in its zip, and the tools for a report about stutter or frame rate. How to send a report is in the [README](../README.md#getting-help).

## Session comparisons in 0.3

I compare marked starts on the same renderer using the build, driver hashes
and Native Fullscreen setting. I check the other settings separately before
drawing conclusions. On DirectX 9 I record `state_cache_seed=none` or
`state_cache_seed=bundled:<first 12 SHA-256 digits>` in the launch receipt
and `wine.log`. I use the **DX9 pipeline seed** row in the session report to
check which seed I supplied. I check d9mt's own log for what it used. With `--skip`
I leave out early samples, including hitches and memory peaks.

For both clients I record the [game-only JIT settings](adr/0010-mach9-arm64.md)
in `launch-receipt.txt`. I check for `FEX_X87REDUCEDPRECISION=1`,
`FEX_INITIALCODEBUFFERMB=128`, `FEX_FOLDCFGDISPATCH=1` and `FEX_SCALARUPPER=1`
when comparing sessions. For native leaf calls I check that
`FEX_NATIVELEAFCALLS=1`, `FEX_TRUSTREADONLYDATA=1` and `FEX_ABIFLAGS=both`
appear together. I also check that `FEX_HOSTFEATURES=enableapflg` and
`WINE_HEAT_APFLG=1` appear together. I stop the launch if any required setting
is missing or changed, or if `FEX_DISKCACHE` is set.

I use the receipt to confirm what I passed to FEX and Wine, including
`kernel32_revision` and the installed `kernel32.dll` SHA-256. I check the
component builds separately to see which options they support. My pinned
FEX build `a266c2b0` supports CFG dispatch folding, the two
switches from [FEX #65](https://github.com/jdrly/FEX/pull/65) and native
leaf calls including Group 4 (`_wcsicmp`, `_stricmp`, `sinf`, `cosf`).
My pinned Wine `kernel32.dll` (`eda3ccf`) adds the own-PID module snapshot
fast path.

## Local DirectX 9 profiling in 0.3

With compatible FEX and Wine builds, I can record a block map and raw samples
from `GameThread` in `swtor.exe` for offline analysis. I turn on **Debug Logging**
and create an empty file named `diag-blockmap` next to `env-arm64` in the app’s
Application Support folder. I remove the file to stop profiling future starts.

I keep the recordings in the private `blockmap` folder under the app’s logs.
If I can’t prepare that folder safely, I skip profiling and continue Play.
Collect Logs leaves the folder out. I delete the recordings after analysis.

## What Collect Logs collects

I open **SWTOR on Mac > Collect Logs…** or **Collect Logs** in Settings.
I leave shader recipes off by default. If I check the box and confirm collection,
I remember that choice for future exports. I show a reminder in each confirmation
sheet until I switch off **Settings → Maintenance → Diagnostics → Shader Recipes**.
When I click
**Collect Logs**, I save `SWTOR-on-Mac-logs-<date>.zip` on the Desktop or,
if I can't write there, in `~/Library/Logs/SWTOR on Mac`. I show it in Finder.

On the command line I opt in for a single zip with
`collect-logs.sh --include-recipes [folder]`. I rebuild `swtor.exe.d9mtstate`
from shader hashes and render states used in play. I exclude account data,
game code, session counts, timestamps and unused recipes. I never attach
the raw cache, `.journal`, `.shaders` or `.seedskip`. If Python 3 is unavailable
or I can't safely read and verify learned recipes, I skip them and leave a
note in `system-info.txt`. I can review the zip before sharing it.

To get help, create a
post in #swtor-on-mac-issues on the [SWTOR on Mac Discord](https://discord.gg/AnV3fZWz2b) with the
zip and tag @Pharaphobia, or attach the zip to a
[GitHub issue](https://github.com/jdrly/swtor-on-mac/issues/new/choose).

The zip holds SWTOR on Mac's logs, `env`, `settings.conf`, `dxvk.conf`,
`install-manifest.json`, the versions, system information (macOS, chip, memory with macOS's
memory pressure level, free percentage and swap in use now (`sysctl`), displays with the main
screen's display limit now (the frames per second macOS lets it show, which can be below its
refresh rate: `NSScreen`'s `maximumFramesPerSecond` and refresh interval, which the app reads and
passes; *not known* when the script runs without the app), the size of macOS's Metal caches for the engine's processes, shared with other CrossOver-based apps, the size of Metal's archive usage index and the MDB_MAP_FULL events of the last 2 hours beside it) and
macOS's crash, hang and spin reports of the last 7 days (from `~/Library/Logs/DiagnosticReports`)
for the game, Wine, the official launcher and SWTOR on Mac, so you don't have to look for them
(another app's Wine, such as another CrossOver-based app's, has the same names: a report whose
process ran from another app's folder in Application Support or another app's bundle stays out):
the newest 20, up to 10 MB together; `system-info.txt` lists which are in the zip and which were
left out, and when in the last 7 days macOS ended what the launcher left running because it is
not allowed in the background (`som.sh btm-check 7d`, the times or *none*). `gpu-errors.txt` has the GPU errors of the game and Wine from macOS's unified log
of the last 2 hours (`IOGPUMetalError` counted per process, the last fault lines, the GPU
driver's events by time and kind, Metal's other errors), since `wine.log` starts anew with every
game start; other apps' errors are only counted, never named. `wine.log.1` to `wine.log.4` are
the game starts before the last (a log cut to its last 5 MB keeps the wrapper's lines at its
start: what that start ran with), `sessions-compared.txt` puts the kept starts side by side
(below), and `system-info.txt` lists the last 10 starts from `hold.log`:
how long each ran and how it ended (exit code or signal), with the game's language. With them
come the official launcher's own logs (`launcher-logs/`, from `~/Library/Logs/Star Wars - The
Old Republic Launcher`) and, in `system-info.txt`, a check of the launcher app: its version,
bundle id, owner, signature (`codesign --verify --deep --strict`) and any `*.solidpartial`
files, which a launcher self-update that did not finish leaves behind. `game-graphics-settings.txt`
has the game's own graphics settings: the `[Renderer]` section of `client_settings.ini` in the
app's Wine prefix, as `Key = Value` lines with plain values (numbers, words; any other line is
left out and counted). Nothing else of the game's settings folder goes in: not the `[Game]`
section (folder paths), the per-account and per-character files, or their names.
`system-info.txt` names the main ones as the file has them (`GraphicsQuality`, `ShaderSet`,
`doShadows`, `EnableBloom`, `EnableSSAO`, `AntiAliasingLevel`, `Width`, `Height`, `FullScreen`,
`D3DFullScreen`; *missing* when the file doesn't have one), or says *none* and why when there is
no `client_settings.ini` or no `[Renderer]` section. The DirectX 12 client (`swtor_RC2.exe`)
keeps its own settings in `client_settings_DX12.ini` beside it, and the same goes for that file:
its `[Renderer]` section in `game-graphics-settings-dx12.txt`, by the same rules, and a
*DirectX 12* line in `system-info.txt` with its resolution (`DX12_RenderWidth`,
`DX12_RenderHeight`) first. Your home folder, user name, account
names and e-mail addresses are replaced, serial numbers and device identifiers are left out,
and the game's command line (the launcher passes the account on it) is never included. Your
Mac's name is replaced too, and in the launcher's logs its IP and MAC addresses, the launcher's
machine and session ids and session tokens. Last, a leak check: a file that still holds one of
those names, a home folder or a token is left out of the zip, and `left-out.txt` names it. Turn on
**Settings > Debug Logging** only when asked: it makes the logs much more detailed for the next
game start, at some cost in performance, so turn it off again afterwards.

**DirectX 12 on Mullion.** Mullion writes into the same folder, so its files
go into the zip, redacted and leak-checked like the others: `swtor_RC2_d3d12.log` and
`swtor_RC2_dxgi.log` (its log lines), `swtor_RC2.exe.flight` (the flight record: the last events
of every thread, written when the GPU removes the device, a command buffer doesn't complete or
the game crashes) and, only with a `MULLION_TRACE_*` switch set by hand, its trace log
`mullion.log`, with the start before it as `mullion.prev.log`. A trace's shader files go into a
`shaders/` folder there, which Collect Logs doesn't read: they are the game's own shaders.

`system-reports/` has extracts of macOS's own reports in `/Library/Logs/DiagnosticReports` of the
last 48 hours (or since the game's last start, if that is longer). They tell "the Mac froze and
logged me out" and "the Mac restarted" apart from a game crash. Only extracts, never whole files,
since these reports list every running process:

| report | what goes into the zip |
|---|---|
| `gpuEvent-swtor.exe*`, `gpuEvent-wine*` (a GPU fault in the game) | the whole file, about 1 KB: the GPU's analysis (`restart_reason_desc`, e.g. "BIF0 page fault", read or write, the address) |
| `WindowServer*.ips` (a WindowServer watchdog restart) | timestamp, termination (namespace, code, indicator, details), thermal pressure, uptime |
| `*.userspace_watchdog_timeout.spin` | the header's known lines, and the thread lines of WindowServer and the game (no stacks) |
| `panic-full-*.panic` (a kernel panic) | timestamp, the panic string up to its "Debugger message", and WindowServer's, loginwindow's and the game's uptime and thread names |
| `swtor.exe*.diag`, `wine*.diag` (resource reports, e.g. disk writes) | the event, limit and duration lines |

At most 10 of each kind, the newest. No other app's name: every line of an extract (all but the
GPU event) must have one of the forms Apple writes in these reports, with numbers only where a
number belongs; a line of any other form is replaced by *(a line of an unknown form, left out)*.
Where a form names a process, a service, a kext or a thread's or queue's name, the whole name is
kept only if it is WindowServer's, loginwindow's, the kernel's, the game's, Wine's or the app's
(exact names), or one of Apple's, Wine's and d9mt's thread names in those processes; any other
name becomes `OTHER`. A GPU event or resource report of any other process is left out, and a resource report also
when its process ran from another app's folder or bundle (another app's Wine). The Mac's
name goes from the file names (also an older one with dots in it); no form has a place for a
user's or a Mac's name, and the files go through the same redaction as the other files. `system-info.txt` and `session-report.txt` say *System reports of the last 48 h:
N GPU faults, N WindowServer watchdog restarts, N kernel panics*; `system-info.txt` lists the
extracts and any report it left out (too large, malformed JSON, not readable). The folder belongs to
root and the `_analyticsusers` group: what your account can't read is named, and when nothing is
readable `system-info.txt` says *not read (no access to /Library/Logs/DiagnosticReports)*. Collect
Logs never asks for a password.

`D9MT-GPU-HUNG` in `wine.log` means that submitted GPU work didn't complete for about 10 seconds
and d9mt ended the game (`D9MT_GPU_HUNG=continue` keeps the old behaviour, a frozen game). Collect
Logs before starting the game again, which replaces `wine.log`.

## Debug Logging, session reports and live d9mt flags

For a bug report about stutter or frame rate: turn on Settings > Troubleshooting > **Debug
Logging**, start the game, play the part that misbehaves, quit, then use **Collect Logs…** (it
includes the session report below). Turn Debug Logging off again afterwards: it costs a little
performance. A setting you choose is kept through updates and Reinstall.

**DirectX 12 on Mullion.** With Debug Logging on, the DirectX 12 client also
gets my fork's `MULLION_SESSION_HEADER=1`, `MULLION_STATS=1` and `MULLION_MEMSTATS=1`: a
`Mullion: session` header and `STATS`, `HITCH`, `COMPILE` and `DIAG MEM` lines in d9mt's form, in `wine.log` and in Mullion's own
`swtor_RC2_d3d12.log` (the fork's `docs/swtor/README.md` lists every line). The session report
below reads them as it reads d9mt's, and says which renderer a session ran on. What these
switches cost on DirectX 12 has not been measured.

**Session report.** `"/Applications/SWTOR on Mac.app/Contents/Resources/session-report.sh"`
(`scripts/session-report.sh`) sums up the last game session from
`~/Library/Logs/SWTOR on Mac/wine.log`:
- **Renderer**: `DirectX 9 on d9mt <commit>`, or for the DirectX 12 client (development
  builds; the wrapper's `SWTOR on Mac DirectX 12:` line) `DirectX 12 on Mullion <version>
  (jdrly/mullion), Apple<N>, Metal 4 on|off, feature level, macOS (build)` from Mullion's
  `Mullion: session` and `Mullion: mac` header (the wrapper's line when the header is missing),
  or `DirectX 12 on D3DMetal <version>`, which logs no numbers;
- the app version, Wine engine and d9mt the session ran on (0.1.0-dev.1 and later: the
  wrapper's first line in `wine.log`; also in `effective-env.txt`, and Collect Logs'
  `system-info.txt` names the engine in place); (0.1.7 and later) when it started, the
  SHA-256 of the d9mt files that ran (DirectX 12 on Mullion: of the `d3d12.dll` and
  `winemetal.so` in the engine's `dxmt` tree, the wrapper's `driver files:` line in place of
  `d9mt files:`), the app's settings (Debug Logging, the HUD, Game Mode,
  d9mt's and DXVK's environment, paths left out), and the power source, energy mode and
  macOS's thermal warnings at the start; (after 0.1.9) macOS's memory pressure level, free
  percentage and swap in use at the start too;
- **Attempt ID** and **Wine child** for both renderers. Each launch gets a random local ID
  that links its `wine.log` to one exit in `hold.log`, even after rotation. The report shows
  elapsed milliseconds and the exit code or signal. A literal exit code 137 is distinct from
  signal 9 (SIGKILL). With `start.exe` this describes the child the helper waited for, which
  can end before the game. The report looks beside `wine.log` and its numbered copies for
  `hold.log`. Use `--hold-log` to specify another file for a single session. Older logs without
  IDs use the start time in single-session mode only. Missing or ambiguous matches give
  `unknown`;
- **Measurement**: every frame time in the log comes from d9mt's profiling or Mullion's
  `MULLION_STATS`, which Debug Logging turns on, so it is *instrumented*, not ordinary play's;
  with Debug Logging off the log has no frame times (the Metal HUD shows them);
- **Data**: what is left out or lost (a missing start of the log, STATS windows of 2 s or
  more, lines d9mt's limiter suppressed, a second device, a short interval);
- the display limit (d9mt's `SCREEN-INFO` line; since d9mt `6f577b3` it can appear with Debug
  Logging off, before that only with it; a session that ends in its first seconds may have
  none): the frames per second macOS lets the game window's screen show, beside Wine's display
  mode (when d9mt knows it) and the energy mode at the start, so a session held at 30 fps says
  that macOS allowed no more. When one
  limit under 60 fps holds from the log's start to its end, the seconds are counted below that
  limit less 2 (*Seconds below the display limit*) instead of below 58 fps, over the seconds after
  the first recorded limit (the *Display limit* line names how many came before it). A limit that changed
  or was not known in between (`?`) lists its values and keeps the 58, and so does a log without
  its start;
- duration, median fps, the frame rate of the worst 1% of seconds, the seconds below 58 fps.
  `STATS` lines have per-second numbers only (a second's average, 99th percentile and slowest
  frame; at 100 frames a second or fewer the 99th percentile *is* the slowest frame), so the
  session's 99th percentile frame time and the true 1% low (the slowest 1% of frames) are
  reported as *missing*;
- frames over 33 ms and 50 ms;
- hitches, split into the driver's and the game's, and the driver's top causes: a hitch is
  the driver's when at least half of it was spent in the driver (d9mt's `inD9mtMs` plus its
  render thread's `renderWait`; Mullion's `inDriverMs`, which already holds its `pipelineWait`);
- the frame rate, frame times and hitches count only the seconds the game window showed the
  game (visible on the active Space and not minimized: d9mt's `MtlPresenter: ... visibility`
  and `window minimized, throttling Present` lines), leaving out
  1 s around each change: d9mt slows Present down while the window is hidden (Cmd-Tab, another
  Space, minimized). The hidden seconds get a line of their own (`window hidden or switching`),
  and `with the hidden seconds` gives the average over every second, as earlier reports did.
  Mullion writes d9mt's visibility line since my fork's window lines (fork #24, its build
  `v0.5-alpha.3-174` and later), so the same holds for it. An older Mullion build logs no
  visibility: every second counts as shown, `--mark` finds no mark, and **Data** says so;
- compile waits and the memory peak; with Mullion also the process footprint and the swap in
  use at their peaks (`DIAG MEM`);
- when the log has them, the GPU's failures: GPU errors (`D9MT-GPU-ERROR`,
  `MULLION-GPU-ERROR`: how many, and the first one's error), stuck command buffers
  (`D9MT-GPU-HUNG`: d9mt ended the game; `MULLION-GPU-HUNG`: Mullion went on waiting), d9mt's
  canary (`D9MT-GPU-LOST`: command buffers that didn't run to their end), and Mullion's removed
  device (`MULLION-DEVICE-REMOVED`: the reason and the cause), late fence waits
  (`MULLION-LATE-FENCE:`: count, longest wait in ms, and the worst and last lines), failed shaders
  (`MULLION-SHADER-TOTALS`) and pipelines made after the first Present
  (`MULLION-PIPELINE-TOTALS`);
- for DirectX 12 sessions, two crash/hang classifications (Collect Logs passes the session's
  collected `crash-reports/` and `hold.log` to `session-report.sh` via `--crash-dir` and
  `--hold-log`, single-session mode only): a breakpoint exception (`0x80000003`,
  `EXCEPTION_BREAKPOINT`, `STATUS_BREAKPOINT`, or `SIGTRAP`) in Wine/game logs or `hold.log` is
  flagged as a likely game-side GPU-hang / watchdog breakpoint, while `EXC_BREAKPOINT` seen only in
  a matching macOS `.ips`/`.crash` report is labelled as a native trap (both noting any
  `MULLION-LATE-FENCE:` waits seen in the same session); a DirectX 12 session whose last Mullion
  activity is a stuck present command buffer (`MULLION-GPU-HUNG` with `present=yes`, no subsequent
  completion, recovery, or device removal, and no clean exit) is flagged as a likely frame-latency /
  present stall (also noting any matching `.hang`/`.spin` report or `SIGKILL`/`SIGTERM`);
- with Mullion, its presents: whether its present thread took the drawables
  (`Mullion: present thread=1`, or `=0` with `MULLION_PRESENT_THREAD=0`), the frames that thread
  dropped and its longest wait for a drawable (`Mullion: present dropped=`), and how often macOS
  held a drawable 50 ms or more, with the longest logged wait (`mullion: nextDrawable blocked`,
  as at a switch away from the game's Space; the count includes the lines its limiter left out,
  which carry no time, so a longer wait among them isn't seen);
- with Mullion, the command allocator resets with lists still in flight, which hand their
  recording to the queues (fork #50: the resets and their lists from `STATS`'s `RESETINFLIGHT`
  section, and the allocators from `MULLION-RESET-IN-FLIGHT`), the interval its presents are
  paced by (the last `Mullion: present pacing` line, fork #51: the game's interval, or
  `MULLION_SYNC_INTERVAL`'s if one is set; since fork #55 also the cap, `MULLION_FPS_CAP`'s
  timer over `d3d12.preferredMaxFrameRate`, the path, `pace duration` or `pace wait`, the time
  between the deadlines the game's thread waits for, and display sync), and what multisampled textures got (the
  `Mullion: textures` line);
- render passes and the attachment traffic d9mt saved, and (0.0.6 and later) the
  render thread's CPU time in that optimization and the clears per frame, to tell its cost
  apart from compile waits (a cold shader cache);
- the attachment re-clears by cause, from the `RESTORE` lines (0.0.6 and later):
  image format and size, the aspects re-cleared, why and the D3D9 call, per frame;
- (0.1.1 and later) d9mt's GPU path (lossless texture compression, the end-of-pass barrier,
  clears that skip stores) and the A/B switches the session ran with; the pass splits per
  frame (`split=`, with a submit, `splitMiB=`) from the `STATS` lines; the pipeline state
  cache from the `STATECACHE` lines: what it loaded (and whether the last session ended
  during its prewarm, `guard`), what the prewarm built or failed, and how many pipelines the
  game then found prewarmed (`hits`), still building (`late`) or not in it (`misses`);
  StretchRect and ColorFill by path from the `XFER` lines;
- with Debug Logging, the flush cap d9mt applies (d9mt's `flush cap` line; the wrapper's
  `flush cap:` line of 0.1.7 to 0.1.9, Settings' Fewer GPU Batches, isn't shown);
- (0.1.9 and later) Native fullscreen: the setting, on or off (the wrapper's `native fullscreen:`
  line), and whether the Mac driver confirmed it read the option (`NATIVEFS: on`; without it
  the engine's own driver, or one without the option, ran). From the driver's `NATIVEFS:` lines
  (channel `nativefs`, which the wrapper turns on with the setting, Debug Logging or not): the
  entries into the game's own Space (`enter`, `entered`, with `safeTop=` and `notchTop=` on
  notched MacBook displays), any skipped reasons (`skipped`, e.g. `displays share one Space`),
  the exits by reason (`exit reason=windowed`, `hidden`, `other-screen`, `display-change`,
  `size-mismatch`, `fight`, `user`), the failures (`enter failed`, `exit failed`, `stuck`,
  `fight`) and the longest transition (`in <ms> ms`).
  A *warning* row flags an `enter` without `entered` or `enter failed`, `stuck`, a `fight`, or
  the wrapper's `on` without the driver's `NATIVEFS: on`.

`wine.log` starts afresh at every game start (the wrapper keeps the 4 before it as
`wine.log.1` to `wine.log.4`, the newest first), so `--keep` saves a copy to `sessions/`.
`--compare A.log B.log [C.log ...]` puts 2 to 5 sessions side by side, each one's build,
settings and measurement in a block of its own; with 3 or more, the last three as an A/B/A:
the drift between the two A arms and B against their mean (in percentage points for a
percentage; no relative change from a mean of 0), which is no significance test. It gives
numbers only when every arm names its build, both d9mt files' hashes and settings (0.1.7 and later; not "unknown" or "missing"), has
instrumented frame times and the whole `--mark` interval, and the first and the last ran the
same build, d9mt files, switches and settings; else it names what is missing. DirectX 12 arms
on Mullion need the wrapper's `driver files:` line in place of `d9mt files:`. A Mullion build
before my fork's window lines (fork #24) logs no visibility, so its arms have no mark, no
interval and no A/B/A numbers. Sessions on
different renderers (d9mt, Mullion, D3DMetal) still go side by side, under a first line that
says so, and never as an A/B/A.
`--skip <s>` leaves out the first seconds (loading). `--mark <s>` counts `<s>` seconds of
elapsed time (STATS `t`) from 5 s after the last return to the game window: stand at the
spot, Cmd-Tab away and back once (the mark), then wait. Lost STATS lines don't move it; they
and windows of 2 s or more are named under Data. A session without a mark counts as a whole
and says so; a second device before the interval ends leaves none. `--skip` and `--mark`
don't go together. Collect Logs
adds the report as `session-report.txt`, and with two or more kept starts
`sessions-compared.txt` (`--mark 60 --compare`, the oldest first). Logs from 0.0.5 have no
`STATS` lines: hitches, compile waits and memory still compare.

**Live d9mt flags.** With Debug Logging on, d9mt reads
`~/Library/Application Support/SWTOR on Mac/prefix/drive_c/d9mt/flags.txt` (`C:\d9mt\flags.txt`)
once a second while the game runs: one flag per line, `#` comments; the file is written with
every flag commented out, and edits are kept. `no_attach_opt` switches d9mt's attachment
load/store optimization off and back on live (A/B), `att_trace` logs up to 400 render-pass
decisions and re-clears to `wine.log` (remove and re-add the line for 400 more), `dump` dumps
the next frame's draws into that folder. For example:

```bash
F="$HOME/Library/Application Support/SWTOR on Mac/prefix/drive_c/d9mt/flags.txt"
echo att_trace >>"$F"                          # trace on
sed -i '' '/^att_trace$/d' "$F"                # trace off
echo no_attach_opt >>"$F"                      # optimization off (A/B)
sed -i '' '/^no_attach_opt$/d' "$F"            # back on
```
