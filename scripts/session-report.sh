#!/bin/bash
# Summary of one game session from d9mt's log lines in wine.log (Debug Logging on in Settings):
# frame rate, slow frames, hitches (d9mt's share vs the game's), shader/pipeline compile waits,
# memory peak, render passes and the attachment traffic d9mt's load/store optimization saved.
#
#   session-report.sh [--skip <s>] [--mark <s>] [--keep] [--crash-dir <dir>]
#                     [--crash-report <file>] [--hold-log <file>] [wine.log]
#                                       one session (default: the current
#                                       ~/Library/Logs/SWTOR on Mac/wine.log)
#   session-report.sh [--skip <s>] [--mark <s>] --compare A.log B.log [C.log...]   2 to 5
#                                       sessions side by side (before/after; A/B/A: 3 arms)
#
#   --skip <s>           leave out the first <s> seconds (loading screens, character select)
#   --mark <s>           count only <s> seconds of elapsed time (STATS t), from 5 s after the last
#                        return to the game window (the mark: Cmd-Tab away and back once, standing at
#                        the spot); a session with no return counts as a whole, and says so
#   --keep               also save the log as ~/Library/Logs/SWTOR on Mac/sessions/wine-<date>-<version>.log:
#                        wine.log starts afresh at every game start, so keep the sessions to compare
#   --crash-dir <dir>    directory of macOS crash/hang/spin reports to correlate with this session
#   --crash-report <f>   a specific macOS crash/hang/spin report to correlate (repeatable)
#   --hold-log <file>    hold-launcher's hold.log (exit code or terminating signal for this session)
#
# Sources, all optional (SWTOR on Mac 0.0.5 logs have no STATS lines; then the frame numbers
# come from what there is):
#   the first line (SWTOR on Mac 0.1.0-dev.1 and later): the app version, Wine engine and d9mt
#             the session ran on
#   STATS     once a second (d9mt 0.0.6 dev and later): fps, frame times, slow frames, passes,
#             attachment loads/stores, compiles, Metal's allocated memory; from 0.0.6-dev.3 also
#             the render thread's CPU time in the attachment optimization and the clears
#   MtlPresenter visibility  (0.1.0 and later) the game window's visibility changes (0x3:
#             visible on the active Space), and d9mt's "window minimized, throttling Present"
#             lines. The frame rate, frame times and hitches count only the seconds it showed
#             the game, 1 s around each change left out (Cmd-Tab, a Space switch, the Dock:
#             d9mt throttles Present while hidden); the hidden seconds get their own line
#   HITCH     each frame over 50 ms: d9mt's time in it and by what, or the game's
#   COMPILE   render-thread frames with compiles or over 33 ms (shader/pipeline waits)
#   DIAG MEM  every 256 frames: Metal's allocated memory
#   RESTORE   seconds with attachment re-clears (d9mt 0.0.6-dev.2 and later): what was
#             re-cleared (format, size, aspects), why, and the D3D9 call it came from;
#             RESTORE-SUMMARY when the game released its device (not every exit does)
#   PACE      once a second (d9mt 4b7ab26 and later): the interval between the game's
#             Present calls (min/avg/max, sd); d9mt's share of each frame, as per-device
#             outer-entry time (the D3D9 calls on the device, from any thread, that began while
#             no other was open: not the Present thread's time), and the rest of the frame; cpu
#             (GetThreadTimes, the whole process's CPU time on Wine for macOS) less d9mt's busy
#             time as gameCpu, which is therefore not the game thread's CPU either (d9mt #81)
#   THREADCPU once a second (the app's Mac driver, 0.1.0-dev.2 and later): CPU time of the
#             game process, its busiest threads and the session's wineserver, in ms
#   RAWMOUSE  once a second while raw mouse-look moves (0.1.0-dev.2 and later): moves by
#             source (GCMouse, AppKit), the measured pixels per mouse count, the speed setting
#   STATECACHE (d9mt 6fa5df7 and later) the pipeline state cache: loaded at the start (entries,
#             how many can be prewarmed, guard=tripped if the last session ended during
#             prewarm builds), the background prewarm (built, failed), the pipelines the game
#             needed (hits: prewarmed in time, late: still building, misses: not in the cache),
#             written at the end; "STATECACHE off" when it is off
#   XFER      seconds with StretchRect/ColorFill calls (d9mt 6fa5df7 and later), by path;
#             XFER-SUMMARY with the session's totals when the game released its device
#   split=    in STATS (d9mt 6fa5df7 and later): passes per frame that reopen the attachments
#             the previous pass closed (splitSubmit: with a command buffer submit in between),
#             splitMiB the bytes they load again
#   d9mt's startup lines: its GPU path (lossless texture compression, the end-of-pass barrier,
#             clears that skip stores; d9mt-ab.sh switches them back) and DXVK_CONFIG
#   the wrapper's "d9mt-ab:" line: development builds' A/B switches (d9mt-ab.sh)
#   the wrapper's "frame rate limit:" line (0.1.3 and later): the Frame Rate Limit setting and,
#             with "Only on battery", the power source at the start; d9mt's "frame cap" line:
#             how it caps (every Nth refresh, the timer, or off because vsync caps already)
#   d9mt's "flush cap" line (Debug Logging only): the cap d9mt applies (since d9mt #222 from
#             SWTOR's app profile; a development build's d9mt-ab.sh flush-cap-off turns it off).
#             The wrapper's "flush cap:" line of 0.1.7 to 0.1.9 (Settings' Fewer GPU Batches, gone
#             in 0.1.10) isn't shown
#   D3D9 SM3 hazard  (d9mt 6fa5df7 and later) a shader with the patterns its converter fix
#             covers, once per shader
#   the wrapper's "native fullscreen:" line (0.1.9 and later): the Native fullscreen setting, on
#             or off; NATIVEFS (the app's Mac driver, channel nativefs, on with the setting): the
#             driver read the option ("NATIVEFS: on"), its entries into, skips of, and exits from
#             the game's own Space (by reason), failures, the longest transition; a warning for an
#             "enter" without "entered", "stuck", "fight", or the wrapper's "on" without the
#             driver's
#   the wrapper's "settings:", "conditions:" and "d9mt files:" lines (0.1.7 and later): the
#             app's settings the game started with (Debug Logging, HUD, Game Mode, d9mt's and
#             DXVK's environment, paths left out), the power source, Low Power Mode,
#             macOS's thermal warning and (wrappers after 0.1.9) memory pressure and swap at
#             the start, and the d9mt files' SHA-256
#   D9MT-GPU-ERROR, D9MT-GPU-LOST, D9MT-GPU-HUNG  the GPU failed a command buffer, d9mt's
#             canary saw command buffers not run to their end, d9mt ended a game whose GPU stopped
#   DirectX 12 (development builds): the wrapper's "DirectX 12:" line (swtor_RC2.exe and its
#             driver) and "driver files:" line; with Mullion, my fork's "Mullion: session" and
#             "Mullion: mac" header (Debug Logging on), and STATS, HITCH, COMPILE and DIAG MEM in
#             d9mt's form (HITCH's driver share is inDriverMs, its categories included; DIAG MEM
#             adds the process footprint and the swap), MULLION-DEVICE-REMOVED, MULLION-GPU-ERROR,
#             MULLION-GPU-HUNG, MULLION-SHADER-TOTALS, MULLION-PIPELINE-TOTALS and
#             MULLION-LATE-FENCE: (slow fence waits: count, max wait ms, worst/last line); its present
#             thread's "Mullion: present thread=" and "present dropped=" lines (fork #40) and the
#             bridge's "mullion: nextDrawable blocked" line (fork #37: the Mac held the drawable
#             50 ms or more, as at a switch away from the game's Space); its allocator resets
#             with lists in flight (fork #50: STATS's RESETINFLIGHT section, MULLION-RESET-IN-FLIGHT),
#             its "Mullion: present pacing" line (fork #51: the interval presents are paced by,
#             MULLION_SYNC_INTERVAL's or the game's; fork #55: MULLION_FPS_CAP's timer cap,
#             MULLION_PACE's path and MULLION_DISPLAY_SYNC) and its "Mullion: textures" line
#             (MULLION_TEX_MSAA_COMPRESSION's outcome). DirectX 12 sessions also classify breakpoint
#             exceptions: 0x80000003 / EXCEPTION_BREAKPOINT / SIGTRAP in Wine logs or hold.log as a
#             likely game-side GPU-hang / watchdog breakpoint, or EXC_BREAKPOINT only in macOS
#             .ips/.crash reports as a native trap (both noting any MULLION-LATE-FENCE: waits seen);
#             and a MULLION-GPU-HUNG present=yes with no subsequent completion, recovery or device
#             removal (and no clean exit) as a likely frame-latency / present stall. My fork's builds
#             since its window lines (fork #24) write d9mt's MtlPresenter visibility line; older
#             ones log no visibility (every second counts as shown, no mark); D3DMetal logs no numbers
#   SCREEN-INFO (d9mt 9b64581 and later; Debug Logging only before 6f577b3) the game window's
#             screen: the frames per second macOS lets it show (NSScreen's maximumFramesPerSecond, the
#             display limit; "?" or 0 not known) and Wine's display mode (hz, 0.0 not known: the
#             SCREEN lines' hz is then d9mt's 60 Hz fallback, so it isn't read). The limit is
#             printed with the energy mode from the conditions line. When one limit under 60
#             fps holds from the log's start to its end (a "?" before the first value is the
#             start, before AppKit answered), the seconds after it are counted below that
#             limit less 2 instead of below 58 (the line names the ones before it)
#
# What the numbers are. Every frame time comes from d9mt's profiling (STATS, PACE, HITCH: Debug
# Logging on, D9MT_PROFILE), so it is instrumented, not ordinary play's: "Measurement" says
# which. STATS has per-second numbers only: a second's average, 99th percentile and slowest
# frame (at 100 frames a second or fewer the 99th percentile is the slowest frame), so a
# session's 99th percentile and its true 1% low (the slowest 1% of frames) are not in the log,
# and the report says "missing" for them; "worst 1% of seconds" is the frame rate of the slowest
# seconds. "Data" names what is left out or lost: seconds hidden, gaps between STATS lines,
# lines d9mt's limiter suppressed, a second device, a missing header, a short interval.
# Also in Collect Logs (session-report.txt; sessions-compared.txt: the kept game starts side by
# side, --mark 60). Runs under macOS's /bin/bash 3.2 and awk.
set -euo pipefail

usage() { sed -n '2,/^# Sources/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2; exit 2; }

SKIP=0 MARK=0 KEEP="" COMPARE="" HOLD_LOG=""
CRASH_DIRS=() CRASH_REPORTS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --skip) [ $# -ge 2 ] || usage; SKIP=$2; shift 2 ;;
    --mark) [ $# -ge 2 ] || usage; MARK=$2; shift 2 ;;
    --keep) KEEP=1; shift ;;
    --compare) COMPARE=1; shift ;;
    --crash-dir) [ $# -ge 2 ] || usage; CRASH_DIRS[${#CRASH_DIRS[@]}]=$2; shift 2 ;;
    --crash-report) [ $# -ge 2 ] || usage; CRASH_REPORTS[${#CRASH_REPORTS[@]}]=$2; shift 2 ;;
    --hold-log) [ $# -ge 2 ] || usage; HOLD_LOG=$2; shift 2 ;;
    -h|--help) usage ;;
    -*) usage ;;
    *) break ;;
  esac
done
case "$SKIP" in ''|*[!0-9]*) usage ;; esac
case "$MARK" in ''|*[!0-9]*) usage ;; esac
# (the mark sets the interval; --skip would take seconds out of it, unseen)
if [ "$SKIP" -gt 0 ] && [ "$MARK" -gt 0 ]; then
  echo "--skip and --mark don't go together: the mark sets the interval" >&2; exit 2
fi
# (external crash/hang reports and hold.log belong to one session; in --compare an earlier arm
# could pick up a later session's report)
if [ -n "$COMPARE" ] && { [ "${#CRASH_DIRS[@]}" -gt 0 ] || [ "${#CRASH_REPORTS[@]}" -gt 0 ] || [ -n "$HOLD_LOG" ]; }; then
  echo "--crash-dir, --crash-report and --hold-log don't go with --compare" >&2; exit 2
fi

LOGS="${SWTOR_ON_MAC_ROOT:+$SWTOR_ON_MAC_ROOT/home}"
LOGS="${LOGS:-$HOME}/Library/Logs/SWTOR on Mac"

# analyze <log>: key=value lines
analyze() {
  LC_ALL=C awk -v skip="$SKIP" -v marklen="$MARK" -v settle=5 '
    function mouse_events(label,    v) {
      v = $0
      if (!sub(".*" label " ", "", v) || !sub(/ events.*/, "", v) || v !~ /^[0-9]+$/) return -1
      return v + 0
    }
    function num(s) { return s + 0 }
    # value of key=... in this line ("" if none); stops at space
    function field(key) { return field_in($0, key) }
    # value of key=... in str ("" if none); stops at space
    function field_in(str, key,    p, s) {
      p = index(" " str, " " key "=")
      if (!p) return ""
      s = substr(" " str, p + length(key) + 2)
      sub(/[ |].*/, "", s)
      return s
    }
    function fmtms(v) { return v == int(v) ? sprintf("%d", v) : sprintf("%.1f", v) }
    # sort a[lo..hi] (heapsort: no recursion; the quicksort before it recursed once per equal
    # value, and a long session of steady 60 fps seconds crashed awk)
    function qs(a, lo, hi,    n, i, t) {
      n = hi - lo + 1
      if (n < 2) return
      for (i = int(n / 2); i >= 1; i--) sift(a, lo - 1, i, n)
      for (i = n; i > 1; i--) { t = a[lo]; a[lo] = a[lo + i - 1]; a[lo + i - 1] = t; sift(a, lo - 1, 1, i - 1) }
    }
    # the heap a[o+1..o+n]: moves a[o+i] down to its place
    function sift(a, o, i, n,    c, t) {
      while ((c = 2 * i) <= n) {
        if (c < n && a[o + c + 1] > a[o + c]) c++
        if (a[o + i] >= a[o + c]) return
        t = a[o + i]; a[o + i] = a[o + c]; a[o + c] = t; i = c
      }
    }
    function pct(a, n, p,    k) { if (!n) return ""; k = int((n - 1) * p + 0.5) + 1; return a[k] }
    function hex(s,    i, n) { n = 0; s = tolower(s); for (i = 1; i <= length(s); i++) n = n * 16 + index("0123456789abcdef", substr(s, i, 1)) - 1; return n }
    # the presenter shows the game: visible, on the active Space, not in the Dock (d9mt'"'"'s isVisible)
    function shown(v) { return v % 2 == 1 && int(v / 2) % 2 == 1 && int(v / 4) % 2 == 0 }
    # "[3 earlier lines suppressed]": 3
    function suppressed(    l) { l = $0; if (!sub(/.*\[/, "", l) || l !~ /^[0-9]+ earlier lines suppressed/) return 0; sub(/ .*/, "", l); return num(l) }
    # the wall-clock stamp after "<prefix>" ("20:13:05.120"), or ""
    function stamp(prefix,    l) { l = $0; if (!sub(".*" prefix, "", l)) return ""; sub(/ .*/, "", l); return l ~ /^[0-9][0-9]:[0-9][0-9]:[0-9][0-9]/ ? l : "" }
    # a Mullion build from before my fork'"'"'s window lines (fork #24, git describe
    # v0.5-alpha.3-174), which logs no visibility: the release v0.5-alpha.3, or a build
    # v0.5-alpha.3-<n>-g<hash> with n below 174. <s>: the header'"'"'s build, else the wrapper'"'"'s
    # line after "Mullion ". Another build, or none named: 0
    function mnovis(s) {
      if (!match(s " ", /v0\.5-alpha\.3(-[0-9]+-g[0-9a-f]+)?[ ,]/)) return 0
      s = substr(s " ", RSTART, RLENGTH - 1)
      if (s == "v0.5-alpha.3") return 1
      sub(/^v0\.5-alpha\.3-/, "", s); sub(/-.*/, "", s)
      return num(s) < 174
    }
    # --mark: window k (by its STATS line) is in the interval; a line with t=: in it by line
    # and second (a second device counts t afresh)
    function ink(k) { return (!skip || tof[k] > skip || (k > nw && lastT >= skip)) && (!marked || (k >= ks && k <= ke)) }
    # NATIVEFS: the longest transition, from "... in <ms> ms"
    function nfms(l, what,    v) {
      v = l; if (!sub(/.* in /, "", v)) return; sub(/ ms.*/, "", v)
      if (num(v) > nfmax) { nfmax = num(v); nfmaxw = what }
    }
    function int_t(t) { return !marked || (ks <= ke && FNR > ivlo && FNR < ivhi && t >= tof[ks] && t <= tof[ke]) }
    BEGIN { vs = -1; wstart = -1; useg = 1; lastmw = 1 }

    # Pass 1 (the log is read twice): which STATS seconds the window was hidden or switching in.
    # d9mt logs "MtlPresenter: <time> visibility 0x3 -> 0x0" from Present, where it also counts
    # the frames of STATS, so a line between "STATS t=N-1" and "STATS t=N" changed second N
    # (STATS has no wall-clock time: t is seconds since the first Present). Window k is the k-th
    # STATS line; bad[k]: the state wasn'"'"'t "shown" all through it. Minimized, Present returns
    # before it asks the presenter, so no visibility line comes: d9mt'"'"'s throttle lines tell it
    # ("window minimized, throttling Present to 10 fps", logged at every change of the throttle,
    # from Present as well).
    NR == FNR {
      if ($0 ~ / (STATS|PACE) t=| HITCH frame=| COMPILE frame=| THREADCPU [0-9.]+ s: /) prof = 1
      if ($0 ~ / STATS t=| HITCH frame=| COMPILE frame=/) dprof = 1    # the driver'"'"'s own
      if ($0 ~ / STATS t=/) {
        t1 = num(field("t")); reset = nw && t1 < p1T
        # a window of 2 s or more: a frame that long, or Present not called (no STATS between)
        if (nw && !reset && t1 - p1T >= 2) { ngap++; if (t1 - p1T > gapmax) gapmax = t1 - p1T }
        p1T = t1
        nw++
        lineof[nw] = FNR; tof[nw] = t1; if (reset) devof[nw] = 1
        bad[nw] = wbad || (wstart >= 0 && !shown(wstart)) || wmin
        if (wstart < 0) unk[nw] = 1
        wbad = 0
        # a second device: its presenter logs no first state, the next line'"'"'s "from" tells it;
        # its throttle starts off and logs its first change (none in this second: not minimized)
        if (reset) { vs = -1; unk[nw] = 1; useg = nw; if (lastmw != nw) mn = 0 }
        wstart = vs; wmin = mn
      } else if ($0 ~ /MtlPresenter: .*visibility 0x[0-9a-fA-F]+ -> 0x[0-9a-fA-F]+/) {
        l = $0; sub(/.*visibility 0x/, "", l)
        pv = l; sub(/[^0-9a-fA-F].*/, "", pv); pv = hex(pv)
        nv = l; sub(/^[^>]*> 0x/, "", nv); sub(/[^0-9a-fA-F].*/, "", nv); nv = hex(nv)
        nsupp += suppressed()
        # back to the game (the mark: the last one counts)
        if (shown(nv) && !shown(pv)) { retk = nw + 1; retat = stamp("MtlPresenter: ") }
        if (vs < 0) {
          # the state since the start (or the device'"'"'s start) was this line'"'"'s "from"
          for (vw = useg; vw <= nw; vw++) if (unk[vw] && !shown(pv)) bad[vw] = 1
          if (wstart < 0) wstart = pv
        } else if (pv != vs || index($0, "earlier lines suppressed")) {
          # d9mt'"'"'s limiter left lines out: unknown since the last line
          for (vw = lastvw; vw <= nw; vw++) bad[vw] = 1
        }
        vs = nv; wbad = 1; lastvw = nw + 1
      } else if ($0 ~ /D9MT: .*(, throttling Present to [0-9]+ fps|presenting normally again)/) {
        m1 = index($0, " window minimized, throttling Present") > 0
        nsupp += suppressed()
        if (mn && !m1) { retk = nw + 1; retat = stamp("D9MT: ") }
        if (index($0, "earlier lines suppressed")) for (vw = lastmw; vw <= nw; vw++) bad[vw] = 1
        if (m1 != mn) wbad = 1
        mn = m1; lastmw = nw + 1
      }
      next
    }
    # Pass 2: hid[k]: window k, or the one before or after it, was bad (1 s around a change)
    !p2 {
      p2 = 1
      bad[nw + 1] = wbad || (wstart >= 0 && !shown(wstart)) || wmin
      for (vw = 1; vw <= nw + 1; vw++) hid[vw] = bad[vw] || bad[vw - 1] || bad[vw + 1]
      # --mark <s>: by elapsed time, not by lines. The return fell in window retk, which ends at
      # t = tof[retk]; the interval is the seconds its0..ite (<settle> s later, <s> long) of
      # the same device (a second device counts t from 0 again). Window k covers t from
      # tof[k-1] to tof[k]: windows ks..ke are those wholly inside the interval. A window of 2 s
      # or more (a frame that long, or no Present) is one line for several seconds: counted as
      # time, and named in Data. Lines between the STATS line before ks and the one after ke
      # belong to it.
      if (marklen > 0 && retk) {
        marked = 1; ks = 0; ke = -1
        segend = nw; for (vw = retk + 1; vw <= nw; vw++) if (devof[vw]) { segend = vw - 1; break }
        if (retk <= nw) {
          its0 = tof[retk] + settle; ite = its0 + marklen - 1
          for (vw = retk + 1; vw <= segend; vw++) {
            pt = tof[vw - 1]
            if (pt >= its0 - 1 && tof[vw] <= ite) { if (!ks) ks = vw; ke = vw }
            # a gap in the seconds between the mark and the interval
            else if (tof[vw] < its0 && tof[vw] - pt >= 2) ivsettlegap = 1
          }
          if (tof[segend] < ite) { if (segend < nw) ivdev = 1; else ivshort = 1 }
        }
        if (ivdev || !ks) { ivempty = !ivdev; ks = nw + 1; ke = nw }
        else {
          for (vw = ks; vw <= ke; vw++) {
            ivcov += tof[vw] - tof[vw - 1]
            if (tof[vw] - tof[vw - 1] >= 2) { ivgap++; ivgaps += tof[vw] - tof[vw - 1]; if (tof[vw] - tof[vw - 1] > ivgapmax) ivgapmax = tof[vw] - tof[vw - 1] }
          }
        }
        ivlo = ks > 1 ? lineof[ks - 1] : 0
        ivhi = ke < nw ? lineof[ke + 1] : FNR + 1e9
      }
    }
    FNR <= 5 && /^SWTOR on Mac [^:]*: engine / {
      header = 1
      arm64 = /: engine arm64 mach9-/
      if (index($0, ", d9mt ")) { d9id = $0; sub(/.*, d9mt /, "", d9id); sub(/, started .*/, "", d9id) }
    }
    /^SWTOR on Mac attempt:/ {
      attempt = (++ids == 1 && NF == 5 && length($5) == 32 && $5 ~ /^[[:xdigit:]]+$/) ? $5 : "unknown"
    }
    /^SWTOR on Mac settings: / { settings = $0; sub(/^SWTOR on Mac settings: /, "", settings) }
    /^SWTOR on Mac settings set: / { sset = $0; sub(/^SWTOR on Mac settings set: /, "", sset) }
    /^SWTOR on Mac conditions: / { conds = $0; sub(/^SWTOR on Mac conditions: /, "", conds) }
    /^SWTOR on Mac d9mt files: / { dfiles = $0; sub(/^SWTOR on Mac d9mt files: /, "", dfiles) }
    /^SWTOR on Mac driver files: / { drfiles = $0; sub(/^SWTOR on Mac driver files: /, "", drfiles) }
    # DirectX 12 (development builds): the client and its driver ("mullion", "mullion-mtl3",
    # "gptk", ...) and the driver'"'"'s build after it. "swtor_RC2.exe not found ...: starting
    # swtor.exe" is a DirectX 9 session.
    FNR <= 12 && /^SWTOR on Mac DirectX 12: swtor_RC2\.exe, driver / {
      dx12 = $0; sub(/^SWTOR on Mac DirectX 12: swtor_RC2\.exe, driver /, "", dx12)
      drv = dx12; sub(/ .*/, "", drv)
      if (index(dx12, ", Mullion ")) { mwrap = dx12; sub(/.*, Mullion /, "", mwrap) }
      if (index(dx12, ", D3DMetal ")) { dmver = dx12; sub(/.*, D3DMetal /, "", dmver) }
    }
    # Mullion'"'"'s session header (my fork, MULLION_SESSION_HEADER: Debug Logging on)
    / Mullion: session / {
      msess = 1; l = $0; sub(/.* Mullion: session /, "", l)
      mver = l; sub(/ .*/, "", mver)
      if (index(l, " (")) { mrepo = l; sub(/^[^(]*\(/, "", mrepo); sub(/[ )].*/, "", mrepo) }
      mfl = field("fl"); mm4 = field("metal4")
    }
    / Mullion: mac / { mfam = field("family"); mmac = field("macOS"); mbuild = field("build") }
    # The GPU failed: a command buffer (each line, and those the limiter left out), d9mt'"'"'s canary
    # (the session'"'"'s count so far, or the total at the device'"'"'s release), a stuck command buffer
    # (d9mt ends the game; Mullion goes on waiting), a removed device (Mullion). d9mt writes the
    # error and the hang lines straight to stderr, with no Wine prefix.
    / MULLION-GPU-ERROR at=/ { ngerr += 1 + suppressed(); if (gerr1 == "") gerr1 = field("error"); last_mpres = 0; next }
    /(^| )D9MT-GPU-ERROR / {
      ngerr += 1 + suppressed()
      if (gerr1 == "") { gerr1 = $0; sub(/.*D9MT-GPU-ERROR [^ ]+ /, "", gerr1); sub(/:.*/, "", gerr1) }
      next
    }
    /(^| )D9MT-GPU-LOST: / {
      l = $0
      if (sub(/.*; /, "", l) && l ~ /^[0-9]+ this session/) { sub(/ .*/, "", l); if (num(l) > glost) glost = num(l) }
      l = $0
      if (sub(/.*D9MT-GPU-LOST: /, "", l) && l ~ /^[0-9]+ command buffers of this session/) { sub(/ .*/, "", l); if (num(l) > glost) glost = num(l) }
      next
    }
    /(^| )MULLION-GPU-HUNG at=/ {
      nhung++
      if (hung1 == "") hung1 = sprintf("status %s after %d ms; Mullion went on waiting", field("status"), num(field("waitedMs")))
      if (field("present") == "yes") {
        last_mpres = 1
        last_mpres_desc = sprintf("MULLION-GPU-HUNG present=yes (status %s, waited %d ms)", field("status"), num(field("waitedMs")))
      } else {
        last_mpres = 0
      }
      next
    }
    /(^| )D9MT-GPU-HUNG: / { nhung++; if (hung1 == "") hung1 = "d9mt ended the game"; next }
    / MULLION-DEVICE-REMOVED at=/ {
      ndrm++
      if (drm1 == "") drm1 = sprintf("%s, cause %s, frame %s", field("reason"), field("cause"), field("frame"))
      last_mpres = 0
      next
    }
    # Mullion'"'"'s late fence waits: count (including suppressed), max wait ms, worst and last line
    /(^| )MULLION-LATE-FENCE:/ {
      nlf += 1 + suppressed()
      l = $0; sub(/.*MULLION-LATE-FENCE:[ \t]*/, "", l)
      sub(/[ \t]*\[[0-9]+ earlier lines suppressed\][ \t]*$/, "", l)
      sub(/[ \t]+$/, "", l)
      lfw = field_in(l, "wait"); if (lfw == "") lfw = field_in(l, "waitMs")
      sub(/ms$/, "", lfw)
      if (lfw ~ /^[0-9]+(\.[0-9]+)?$/) {
        lfwv = num(lfw)
        if (!haslfmax || lfwv >= lfmax) { lfmax = lfwv; lfworst = l; haslfmax = 1 }
      }
      lflast = l
      next
    }
    # Mullion'"'"'s presents (fork #37, #40): a nextDrawable of 50 ms or more (each line, and those
    # its limiter left out; the longest of the lines written), whether the presenter'"'"'s thread
    # took the drawables, and the frames it dropped (at most one line a second)
    /(^| )mullion: nextDrawable blocked [0-9]+ ms/ {
      ndb += 1 + suppressed()
      l = $0; sub(/.*mullion: nextDrawable blocked /, "", l); sub(/ .*/, "", l)
      if (num(l) > dbmax) dbmax = num(l)
      next
    }
    # a command allocator'"'"'s Reset with lists still in flight, which hands their recording to the
    # queues (fork #50): STATS'"'"'s RESETINFLIGHT section, in a second with one (MULLION_STATS, Debug
    # Logging), and MULLION-RESET-IN-FLIGHT once per allocator (its allocator= counts the
    # process'"'"'s allocators reset in flight)
    /(^| )RESETINFLIGHT resets=[0-9]/ { rifn += num(field("resets")); riflists += num(field("lists")); next }
    / MULLION-RESET-IN-FLIGHT at=/ { if (num(field("allocator")) > rifalloc) rifalloc = num(field("allocator")); next }
    # the interval a swap chain paces its presents by (fork #51), at its first present and when
    # it changes: the last line, and how many there were. The cap: MULLION_FPS_CAP'"'"'s timer
    # (timerFps, fork #55), which takes over from d3d12.preferredMaxFrameRate (capFps), or that one.
    # Since fork #55 also where the pacing happens: pace=duration (Metal'"'"'s minimum duration) or
    # wait (the game'"'"'s thread waits), periodMs between the deadlines it waits for (0.0: none),
    # and the layer'"'"'s display sync; an older build'"'"'s line has none of them
    / Mullion: present pacing interval=[0-9]/ {
      npace++
      tfps = num(field("timerFps")); cfps = num(field("capFps"))
      if (tfps > 0) pcap = "timer cap " tfps " fps (MULLION_FPS_CAP" (cfps > 0 ? "; d3d12.preferredMaxFrameRate=" cfps " paces nothing" : "") ")"
      else pcap = (cfps > 0 ? "cap " cfps " fps" : "no cap") (field("timerFps") != "" ? ", timer off" : "")
      pace = sprintf("interval %s (the game'"'"'s %s, %s), %s Hz, %s", field("interval"), field("game"),
        (field("forced") == "no" ? "not forced" : "MULLION_SYNC_INTERVAL=" field("forced")), field("refreshHz"), pcap)
      if (field("pace") != "")
        pace = pace ", pace " field("pace") (num(field("periodMs")) > 0 ? ", deadlines " field("periodMs") " ms apart" : ", no frame deadline") \
          ", display sync " (field("displaySync") == "1" ? "on" : "off")
      next
    }
    # what multisampled textures got (compression, msaa, msaaSwitch, apple10), per device: the last
    / Mullion: textures compression=/ { mtex = $0; sub(/.* Mullion: textures /, "", mtex); next }
    / Mullion: present thread=[01]/ { pthr = index($0, "present thread=1") ? "on" : "off"; next }
    / Mullion: present dropped=[0-9]/ {
      npd += num(field("dropped"))
      if (num(field("drawableMs")) > pdmax) pdmax = num(field("drawableMs"))
      next
    }
    # Mullion'"'"'s totals: failed shaders at the end (the last line counts), and the pipelines made
    # after the first Present at each queue'"'"'s release (MULLION_D3D12_GPU_ERRORS; summed)
    / MULLION-SHADER-TOTALS / {
      shtot = sprintf("%d failed%s, %d draws skipped, %d dumped", num(field("failed")),
        (field("byStep") != "" ? " (" field("byStep") ")" : ""), num(field("skippedDraws")), num(field("dumped")))
      last_mpres = 0
      next
    }
    / MULLION-PIPELINE-TOTALS / {
      npt++; ptlate += num(field("late")); ptms += num(field("ms"))
      if (num(field("longestMs")) > ptmax) ptmax = num(field("longestMs"))
      last_mpres = 0
      next
    }
    # the display limit (each value it changed to, in order: "?" for not known, which before the
    # first value is the start) and Wine'"'"'s display mode
    / SCREEN-INFO / {
      v = field("screenMaxFps"); if (v !~ /^[1-9][0-9]*$/) v = "?"
      if (v != scr && (v != "?" || scr != "")) { scr = v; nscr++; scrs = scrs (scrs == "" ? "" : ", ") v }
      v = field("hz"); mhz = (v ~ /^[0-9.]+$/ && num(v) >= 20 && num(v) <= 1000) ? num(v) : ""
      next
    }

    /D9MT: pipeline wait budget/ { budget = $0; sub(/.*budget /, "", budget); sub(/ per frame.*/, "", budget) }
    /D9MT: attachment load\/store optimization off/ { attoff = 1 }
    /D9MT: memory profile/ { mp = $0; sub(/.*memory profile /, "", mp); sub(/:.*/, "", mp) }
    /^SWTOR on Mac d9mt-ab: / { ab = $0; sub(/^SWTOR on Mac d9mt-ab: /, "", ab) }
    /^SWTOR on Mac frame rate limit: / { fpsl = $0; sub(/^SWTOR on Mac frame rate limit: /, "", fpsl) }
    /^SWTOR on Mac overlay: / { overlay = $0; sub(/^SWTOR on Mac overlay: /, "", overlay) }
    /^SWTOR on Mac cursor size: (1[.]5|2)x$/ { cursor_size = $NF }
    /^SWTOR on Mac state_cache_seed=(none|bundled:[0-9a-f]+)$/ { seed = $NF }
    /D9MT: flush cap / { dflc = $0; sub(/.*D9MT: flush cap /, "", dflc) }
    # Native fullscreen: the wrapper names the setting; the Mac driver of the app logs its
    # NATIVEFS lines (channel nativefs, which the wrapper turns on with the setting)
    /^SWTOR on Mac native fullscreen: / { nfw = $0; sub(/^SWTOR on Mac native fullscreen: /, "", nfw) }
    /NATIVEFS: / {
      nfany = 1; l = $0; sub(/.*NATIVEFS: /, "", l)
      if (l ~ /^on( |$)/) nfon = 1
      else if (l ~ /^enter screen=/) { if (nfpend) nfnoent++; nfpend = 1; nfent++ }
      else if (l ~ /^entered /) { nfpend = 0; nfentd++; nfms(l, "entering") }
      else if (l ~ /^enter failed/) { nfpend = 0; nfefail++ }
      else if (l ~ /^exit reason=/) {
        nfr = l; sub(/^exit reason=/, "", nfr); sub(/ .*/, "", nfr); nfexit++
        if (!(nfr in nfreason)) nfrorder[++nfrn] = nfr
        nfreason[nfr]++
      }
      else if (l ~ /^exited /) nfms(l, "leaving")
      else if (l ~ /^exit failed/) nfxfail++
      else if (l ~ /^stuck/) nfstuck++
      else if (l ~ /^fight/) nffight++
      else if (l ~ /^skipped \(/) {
        nfsr = l; sub(/^skipped \(/, "", nfsr); sub(/\).*/, "", nfsr)
        if (!(nfsr in nfskip)) nfsorder[++nfsn] = nfsr
        nfskip[nfsr]++
      }
    }
    # d9mt'"'"'s plan, logged again when the refresh rate or vsync changes: the last one counts
    /D9MT: .* frame cap [0-9]+ fps: / { fcap = $0; sub(/.* frame cap /, "", fcap); sub(/ \[[0-9]+ earlier lines suppressed\]$/, "", fcap) }
    # d9mt'"'"'s GPU path (d9mt 6fa5df7 and later; d9mt-ab.sh switches it back to the old one)
    /D9MT: PixelFormatView only on block-compressed textures/ { gpfv = "lossless compression on" }
    /D9MT: PixelFormatView on every texture/ { gpfv = "lossless compression off (D9MT_TEX_PFV=1)" }
    /D9MT: end-of-pass barrier before Fragment/ { gbar = "narrow pass barrier" }
    /D9MT: end-of-pass barrier before all stages/ { gbar = "pass barrier before all stages" }
    /D9MT: a clear that ends a pass skips/ { gclr = "clears skip stores" }
    /D9MT: a clear that ends a pass keeps/ { gclr = "clears keep stores" }
    /Found config env: / { cfgenv = $0; sub(/.*Found config env: /, "", cfgenv) }
    # shaders with the patterns the converter fix of d9mt 6fa5df7 covers (once per shader):
    # "D3D9 SM3 hazard: ps_<hash> PS crs-partial-mask:r2.yz packed-io:..."
    /D3D9 SM3 hazard: / {
      nhz++; l = $0; sub(/.*D3D9 SM3 hazard: [^ ]+ [^ ]+ /, "", l)
      nk = split(l, hk, " ")
      for (i = 1; i <= nk; i++) { k = hk[i]; sub(/:.*/, "", k); if (!(k in hzk)) { hzk[k] = 1; hzl = hzl (hzl == "" ? "" : ", ") k } }
    }
    # the pipeline state cache (lines at the start, when the prewarm drains, every 60 s, at the end)
    / STATECACHE off/ { scoff = $0; sub(/.* STATECACHE /, "", scoff); next }
    / STATECACHE load / {
      scload = sprintf("%s, %d entries, %d to prewarm%s", field("status"), num(field("entries")), num(field("prewarmable")),
        num(field("invalid")) ? sprintf(", %d invalid dropped", num(field("invalid"))) : "")
      if (index($0, " guard=tripped")) scguard = "tripped"
      next
    }
    / STATECACHE the last session ended while prewarm/ || / STATECACHE [0-9]+ sessions in a row ended/ {
      scguardmsg = $0; sub(/.* STATECACHE /, "", scguardmsg); next
    }
    / STATECACHE prewarm t=/ {
      v = field("t"); sub(/s$/, "", v)
      scpw = sprintf("built %d, failed %d, skipped %d, done %.1f s after the start (%d ms of builds, paused %d ms)",
        num(field("built")), num(field("failed")), num(field("skipped")), num(v), num(field("buildMs")), num(field("pausedMs")))
      next
    }
    / STATECACHE use t=/ {
      scuse = sprintf("hits %d, late %d, misses %d (build time saved %d ms)",
        num(field("hits")), num(field("late")), num(field("misses")), num(field("hitBuildMs")))
      screc = num(field("recorded")); scboost = num(field("boosts"))
      next
    }
    / STATECACHE write entries=/ { scwr = sprintf("%d entries, %d KB", num(field("entries")), num(field("bytes")) / 1024); next }
    / STATECACHE write failed/ { scwr = "failed"; next }
    # StretchRect and ColorFill by path: " | stretch copy=2 ... skip=0 | fill rt=1 ... skip=0"
    / XFER t=/ || / XFER-SUMMARY / {
      summary = index($0, "XFER-SUMMARY") > 0
      if (!summary) { if (num(field("t")) <= skip || !int_t(num(field("t")))) next; nxs++ } else if (skip || marked) next
      nseg = split($0, seg, / \| /)
      for (i = 2; i <= nseg; i++) {
        kind = seg[i]; sub(/ .*/, "", kind)
        nt = split(seg[i], tok, /[ ()]+/)
        for (j = 2; j <= nt; j++) {
          if (tok[j] !~ /=/) continue
          k = kind "_" tok[j]; sub(/=.*/, "", k); v = tok[j]; sub(/.*=/, "", v)
          if (summary) xsum[k] = num(v); else xlin[k] += num(v)
          if (summary) hasxsum = 1
        }
      }
      next
    }

    / STATS t=/ {
      last_mpres = 0
      t = num(field("t"))
      if (t < lastT) { resets++ }        # a second device: counted on
      lastT = t
      kw++
      if (t <= skip || !ink(kw)) next
      fps = num(field("fps")); split(field("ms"), ms, "/")
      nall++; frames += fps
      # the frame rate and frame times: seconds the window showed the game only
      if (hid[kw]) { hsecs++; hframes += fps }
      else {
        ns++; f[ns] = fps
        # (a second after macOS gave the display limit: d9mt logs SCREEN-INFO again at each change)
        if (scr != "" && scr != "?") lkf[++nlk] = fps
        vframes += fps; ftime += num(ms[1]) * fps
        p99[ns] = num(ms[2]); if (num(ms[3]) > maxft) maxft = num(ms[3])
        s33 += num(field("slow33")); s50 += num(field("slow50"))
      }
      rp += num(field("rp")) * fps; skp += num(field("skip")) * fps; cb += num(field("cb")) * fps
      dr += num(field("draws")) * fps; rst += num(field("restore")) * fps
      saved += num(field("savedMiB")) * fps
      if (field("attMs") != "") {
        na++; v = num(field("attMs")); attMs += v; if (v > attMax) attMax = v
        cfold += num(field("clrFold")) * fps; cpass += num(field("clrPass")) * fps
      }
      sh += num(field("sh")); pso += num(field("pso"))
      split(field("wait"), w, "/"); waits += num(w[1]); waitMs += num(w[2])
      a = num(field("allocMiB")); if (a > memPeak) memPeak = a
      att = field("att")
      if (field("split") != "") {
        nspl++; spl += num(field("split")) * fps; splSub += num(field("splitSubmit")) * fps
        splMiB += num(field("splitMiB")) * fps
      }
      next
    }
    / HITCH frame=/ {
      last_mpres = 0
      if (hid[kw + 1] || !ink(kw + 1)) next    # in the second the next STATS line closes
      nh++
      dt = num(field("dtMs")); hitchMs += dt
      # the driver'"'"'s time on the game'"'"'s thread: d9mt'"'"'s inD9mtMs, Mullion'"'"'s inDriverMs (its
      # categories, pipelineWait among them, add up to it)
      in9 = field("inD9mtMs"); if (in9 == "") in9 = field("inDriverMs"); in9 = num(in9)
      # the frame is the driver'"'"'s when most of it was spent inside the driver, or waiting on
      # d9mt'"'"'s render thread
      line = $0; cs = line; sub(/.*\| cs: /, "", cs)
      split(cs, cw, " "); rw = 0
      for (i in cw) if (cw[i] ~ /^renderWait=/) { v = cw[i]; sub(/.*\//, "", v); rw = num(v) }
      if (in9 + rw >= dt / 2) { nd++; dMs += dt } else { ng++; gMs += dt }
      # categories: "name=count/ms[/MiB]" between the first and the second "|" (d9mt'"'"'s "| cs:",
      # Mullion'"'"'s "| queue:")
      mid = line; sub(/^[^|]*\| /, "", mid); sub(/ \| (cs|queue):.*/, "", mid)
      nc = split(mid, parts, " ")
      for (i = 1; i <= nc; i++) {
        if (parts[i] !~ /=/) continue
        name = parts[i]; sub(/=.*/, "", name)
        v = parts[i]; sub(/^[^=]*=[0-9]*\//, "", v); sub(/ms.*/, "", v)
        if (name == "present" || name == "latencyWait" || name == "bgSleep" || name == "capSleep") continue   # mostly vsync/latency waits, the background and frame cap sleeps
        cat[name] += num(v)
      }
      if (rw > 0) cat["renderWait(compiles)"] += rw
      next
    }
    / COMPILE frame=/ {
      last_mpres = 0
      if (!ink(kw + 1)) next
      nco++
      dt = num(field("dtMs")); if (dt > 33.4) c33++; if (dt > 50) c50++
      split(field("renderWait"), w, "/"); cwaits += num(w[1]); v = w[2]; sub(/ms/, "", v); cwaitMs += num(v)
      v = field("shaders"); sub(/\/.*/, "", v); csh += num(v)
      v = field("psos"); sub(/\/.*/, "", v); cpso += num(v)
      next
    }
    / RESTORE t=/ {
      if (num(field("t")) <= skip || !int_t(num(field("t")))) next
      nrl++
      # " | 120x 2048x2048 Depth32Float_Stencil8 s sample@Draw | ... | +3 other"
      rl = $0; sub(/^[^|]*\| /, "", rl)
      nr = split(rl, rparts, / \| /)
      for (i = 1; i <= nr; i++) {
        p = rparts[i]
        if (p ~ /^\+[0-9]+ other/) { v = p; sub(/^\+/, "", v); sub(/ .*/, "", v); rc["(other: below a second'"'"'s top 5)"] += num(v); continue }
        if (p !~ /^[0-9]+x /) continue
        v = p; sub(/x .*/, "", v); k = p; sub(/^[0-9]+x /, "", k)
        rc[k] += num(v)
      }
      next
    }
    / RESTORE-SUMMARY frames=/ {
      rs = $0; sub(/.*RESTORE-SUMMARY /, "", rs); sub(/ \|.*/, "", rs)
      next
    }
    / PACE t=/ {
      if (num(field("t")) <= skip || !int_t(num(field("t")))) next
      np++
      split(field("present"), pr, "/"); psd[np] = num(field("sd")); pmax[np] = num(pr[3])
      split(field("d9mt"), dm, "/"); pd9[np] = num(dm[2])
      split(field("game"), gm, "/"); pgame[np] = num(gm[2]); pgmax[np] = num(gm[3])
      pwait[np] = num(field("wait"))
      v = field("cpu"); if (v != "n/a" && v != "") { npc++; pcpu[npc] = num(v); pbusy[npc] = num(field("d9mtBusy")); pgc[npc] = num(field("gameCpu")) }
      next
    }
    / THREADCPU [0-9.]+ s: / {
      if (!ink(kw + 1)) next
      ntc++
      l = $0; sub(/.* THREADCPU /, "", l)
      v = l; sub(/.*: process /, "", v); sub(/ ms.*/, "", v); tcp[ntc] = num(v)
      v = l; sub(/.*wineserver /, "", v); sub(/ ms.*/, "", v); tcw[ntc] = num(v)
      v = l; sub(/.*busiest \(ms\): /, "", v)
      nb = split(v, bt, ", ")
      for (i = 1; i <= nb; i++) {
        id = bt[i]; sub(/ [0-9]+$/, "", id)            # "1a2b3" or "1a2b3 \"name\""
        tms = bt[i]; sub(/.* /, "", tms)
        tct[id] += num(tms)
        if (i == 1) { ntop1++; top1[ntop1] = num(tms) }
      }
      next
    }
    / RAWMOUSE [0-9.]+ s: / {
      if (!ink(kw + 1)) next
      gce = mouse_events("gcmouse")
      sent = mouse_events(": nsevent")
      omitted = mouse_events("nsevent left out")
      if (gce < 0 || sent < 0 || omitted < 0) next
      nrm++; rmg += gce; rmn += sent; rml += omitted
      if (gce > 0) { ngc++; gcs[ngc] = gce }
      v = $0; if (sub(/ GCMouse device.*/, "", v) && sub(/.* /, "", v)) rmdev = num(v)
      # the last measured ratio (0 until the first measurement)
      v = $0; if (sub(/.*pixels\/count /, "", v) && sub(/ \(.*/, "", v) && num(v) > 0) rmppc = v
      v = $0; if (sub(/.*speed /, "", v)) rmspeed = v
      next
    }
    / DIAG MEM frame=/ {
      last_mpres = 0
      if (!ink(kw + 1)) next
      a = num(field("allocatedMiB")); if (a > memPeak) memPeak = a
      fr = num(field("frame")); if (fr > lastFrame) lastFrame = fr
      # Mullion'"'"'s: the process footprint and the system'"'"'s swap at each sample
      v = field("footprintMiB"); if (v != "") { hasfp = 1; if (num(v) > fpPeak) fpPeak = num(v) }
      v = field("swapMiB"); if (v != "") { hasswap = 1; if (num(v) > swapPeak) swapPeak = num(v) }
      next
    }
    # Breakpoint exceptions and forced kills in Wine/game logs (for DirectX 12 classification)
    {
      if (!logbrk) {
        if ($0 ~ /(^|[^0-9a-fA-F])0[xX]80000003([^0-9a-fA-F]|$)/) logbrk = "0x80000003 in wine.log"
        else if ($0 ~ /(^|[^0-9A-Za-z_])EXCEPTION_BREAKPOINT([^0-9A-Za-z_]|$)/) logbrk = "EXCEPTION_BREAKPOINT in wine.log"
        else if ($0 ~ /(^|[^0-9A-Za-z_])STATUS_BREAKPOINT([^0-9A-Za-z_]|$)/) logbrk = "STATUS_BREAKPOINT in wine.log"
        else if ($0 ~ /(^|[^0-9A-Za-z_])EXC_BREAKPOINT([^0-9A-Za-z_]|$)/) logbrk = "EXC_BREAKPOINT in wine.log"
        else if (tolower($0) ~ /unhandled exception:.*breakpoint/) logbrk = "Unhandled breakpoint exception in wine.log"
        else if ($0 ~ /(^|[^0-9A-Za-z_])SIGTRAP([^0-9A-Za-z_]|$)/) logbrk = "SIGTRAP in wine.log"
      }
      if (!logkill) {
        if ($0 ~ /(^|[^0-9A-Za-z_])SIGKILL([^0-9A-Za-z_]|$)/ || $0 ~ /^Killed: 9$/) logkill = "forced kill (SIGKILL) in wine.log"
        else if ($0 ~ /(^|[^0-9A-Za-z_])SIGTERM([^0-9A-Za-z_]|$)/ || $0 ~ /^Terminated: 15$/) logkill = "forced kill (SIGTERM) in wine.log"
      }
    }
    END {
      print "stats=" nall + 0
      if (ids) print "attempt=" attempt
      # the renderer: DirectX 12 by the wrapper'"'"'s line or Mullion'"'"'s header, else DirectX 9 on d9mt
      mull = drv ~ /^mullion/ || (drv == "" && msess)
      rclass = mull ? "mullion" : drv ~ /^gptk/ ? "d3dmetal" : drv != "" ? "dx12" : "dx9"
      if (mull && msess) {
        r = "DirectX 12 on Mullion " mver (mrepo != "" ? " (" mrepo ")" : "")
        if (mfam != "") r = r ", " mfam
        if (mm4 != "") r = r ", Metal 4 " mm4
        if (mfl != "") r = r ", feature level " mfl
        if (mmac != "") r = r ", macOS " mmac (mbuild != "" ? " (" mbuild ")" : "")
      } else if (mull) r = "DirectX 12 on Mullion" (mwrap != "" ? " " mwrap : "") " (driver " drv "; no session header: Debug Logging off, or a build without it)"
      else if (rclass == "d3dmetal") r = "DirectX 12 on D3DMetal" (dmver != "" ? " " dmver : "") " (driver " drv "): the driver logs no numbers"
      else if (rclass == "dx12") r = "DirectX 12 on " drv
      else r = "DirectX 9 on d9mt" (d9id != "" ? " " d9id : "")
      print "renderer=" r
      print "rclass=" rclass
      # what the numbers are, and what is left out or lost
      # (DirectX 12: Mullion'"'"'s STATS, HITCH or COMPILE lines, else the Mac driver'"'"'s THREADCPU alone)
      if (prof) print "mode=instrumented: Debug Logging on (" (rclass == "dx9" ? "d9mt profiling" : dprof ? "Mullion'"'"'s MULLION_STATS" : "the Mac driver'"'"'s THREADCPU") "): not ordinary play'"'"'s frame times"
      else if (rclass == "d3dmetal") print "mode=ordinary play: D3DMetal logs no frame times, the Metal HUD only"
      else print "mode=ordinary play (Debug Logging off): no frame times in the log, the Metal HUD only"
      if (nw) {
        if (marklen > 0 && !marked) print "interval=the whole session" (skip ? sprintf(" after the first %d s", skip) : "") ": no mark (no return to the game window)"
        else if (ivdev) printf "interval=none: a second device started before the %d s after the mark%s ended\n", marklen, (retat != "" ? " at " retat : "")
        else if (ivempty) printf "interval=none: the session ended within %d s of the mark%s\n", settle + marklen, (retat != "" ? " at " retat : "")
        else if (ivshort) printf "interval=STATS t %d-%d, %d s of the %d asked (the session ended), from %d s after the mark%s; %d lines\n",
          its0, tof[ke], ivcov, marklen, settle, (retat != "" ? " at " retat : ""), ke - ks + 1
        else if (marked) printf "interval=STATS t %d-%d, %d s from %d s after the mark%s; %d lines\n", its0, ite, marklen, settle,
          (retat != "" ? " at " retat : ""), ke - ks + 1
        else print "interval=the whole session" (skip ? sprintf(" after the first %d s", skip) : "")
      }
      d = ""
      if (!header) d = d "; no SWTOR on Mac line at the start (the log'"'"'s start is missing, or SWTOR on Mac 0.0.x)"
      if (mull && mnovis(msess ? mver : mwrap)) d = d "; the driver doesn'"'"'t report window visibility: every second counts as shown; no mark"
      else if (marklen > 0 && nw && !marked) d = d "; no mark"
      if (ivshort || ivempty) d = d "; the interval is short"
      if (ivdev) d = d "; no interval: a second device after the mark"
      if (marked && !ivshort && !ivempty && !ivdev && ivcov < marklen) d = d sprintf("; %d s of the interval in a STATS window that began before it or ended after it (left out)", marklen - ivcov)
      if (ivsettlegap) d = d sprintf("; a STATS window of 2 s or more in the %d s after the mark", settle)
      if (marked && hsecs) d = d sprintf("; %d s of the interval hidden or switching (left out)", hsecs)
      ng2 = marked ? ivgap : ngap; gmx = marked ? ivgapmax : gapmax
      if (ng2) d = d sprintf("; %d STATS window%s of 2 s or more%s (the longest %d s: a frame that long, or no Present)", ng2, (ng2 > 1 ? "s" : ""),
        (marked ? sprintf(", %d s of the interval", ivgaps) : ""), gmx)
      if (nsupp) d = d sprintf("; %d visibility or throttle line%s suppressed by d9mt (those seconds left out)", nsupp, (nsupp > 1 ? "s" : ""))
      if (!marked && resets) d = d "; a second device (its seconds counted from 0 again)"
      # the interval is whole: every second of it in STATS windows of its own, shown, none lost
      # (and every one of its STATS lines counted: nothing else took any out)
      if (marklen > 0) print "interval_ok=" ((marked && !ivshort && !ivempty && !ivdev && ivcov == marklen && !ivgap && !ivsettlegap && !hsecs && nall == ke - ks + 1) ? "yes" : "no")
      print "data=" (d == "" ? "nothing left out or lost" : substr(d, 3))
      if (arm64 && settings == "" && nfw ~ /^(on|off)$/) settings = "native fullscreen=" nfw (overlay == "" && cursor_size == "" ? " (only recorded setting)" : "")
      if (settings != "") print "settings=" settings
      if (sset != "") print "settings_set=" sset
      if (conds != "") print "conditions=" conds
      if (dfiles != "") print "d9mt_files=" dfiles
      if (drfiles != "") print "driver_files=" drfiles
      # (one display limit under 60 from the log'"'"'s start to its end, and seconds read under it:
      # those are counted below the limit less 2, 58 fps being out of reach at 30)
      capped = nscr == 1 && header && nlk && num(scr) >= 10 && num(scr) < 60
      if (nscr) {
        em = conds; if (!sub(/.*energy mode /, "", em)) em = ""; sub(/,.*/, "", em)
        # (no "session:" in it: the Collect Logs redaction takes what follows that for a secret)
        printf "display_limit=%s (macOS%s%s%s%s)\n", (scr == "?" ? "not known at the end" : scr " fps"),
          (nscr > 1 ? "; it changed while the game ran: " scrs : ""),
          (mhz != "" ? sprintf("; Wine'"'"'s display mode %g Hz", mhz) : ""), (em != "" ? "; energy mode " em : ""),
          (capped && ns > nlk ? sprintf("; %d shown STATS seconds before the first recorded limit not counted below it", ns - nlk) : "")
      }
      if (nall) {
        printf "duration=%d\n", nall
        if (hsecs) printf "hidden=%d s, not counted below (%.1f fps)\n", hsecs, hframes / hsecs
        if (ns) {
          qs(f, 1, ns); qs(p99, 1, ns)
          printf "frames=%d\n", vframes
          printf "fps_avg=%.1f\n", vframes / ns
          if (hsecs) printf "fps_avg_all=%.1f\n", frames / nall
          printf "fps_median=%.1f\n", pct(f, ns, 0.5)
          printf "fps_p1=%.1f\n", pct(f, ns, 0.01)
          # (below 58 fps, or capped: below the limit less 2, over the seconds read under it; the
          # ones before the first recorded limit named in display_limit)
          if (capped) {
            thr = num(scr) - 2
            for (i = 1; i <= nlk; i++) if (lkf[i] < thr) below++
            printf "below_limit=%.1f (below %d fps)\n", 100 * below / nlk, thr
          } else {
            for (i = 1; i <= ns; i++) if (f[i] < 58) below++
            printf "below58=%.1f\n", 100 * below / ns
          }
          printf "ft_avg=%.2f\n", ftime / (vframes ? vframes : 1)
          printf "ft_p99_median=%.1f\n", pct(p99, ns, 0.5)
          printf "ft_max=%.1f\n", maxft
          print "ft_p99_session=missing (see below)"
          print "fps_low1=missing (see below)"
          printf "slow33=%d\nslow50=%d\n", s33, s50
        }
        # (Mullion has no no-op passes, re-clears or attachment optimization)
        if (frames && mull) printf "rp=%.1f\ncb=%.1f\ndraws=%.0f\n", rp / frames, cb / frames, dr / frames
        else if (frames) {
          printf "rp=%.1f\nskip=%.1f\ncb=%.1f\ndraws=%.0f\nrestore=%.2f\n", rp / frames, skp / frames, cb / frames, dr / frames, rst / frames
          printf "saved_mib_frame=%.1f\n", saved / frames
          printf "saved_gib=%.1f\n", saved / 1024
        }
        printf "compiles=%d shaders, %d pipelines\n", sh, pso
        printf "compile_waits=%d / %.0f ms\n", waits, waitMs
        if (na) {
          printf "att_cpu=%.2f ms/s (worst second %.2f)\n", attMs / na, attMax
          if (frames) printf "clears=%.1f folded, %.1f own pass\n", cfold / frames, cpass / frames
        }
        printf "att=%s\n", att
        if (nspl && frames) printf "split=%.1f (%.1f with a submit), %.0f MiB loaded again\n", spl / frames, splSub / frames, splMiB / frames
      } else {
        if (lastFrame) printf "frames=%d\n", lastFrame
        if (nco) {
          printf "slow33_rt=%d\nslow50_rt=%d\n", c33, c50
          printf "compiles=%d shaders, %d pipelines\n", csh, cpso
          printf "compile_waits=%d / %.0f ms\n", cwaits, cwaitMs
        }
        if (rclass == "dx9") printf "att=%s\n", attoff ? "off" : "n/a"
      }
      if (memPeak) printf "mem_peak=%d\n", memPeak
      if (hasfp) printf "footprint_peak=%d\n", fpPeak
      if (hasswap) printf "swap_peak=%d\n", swapPeak
      if (ndrm) print "device_removed=" drm1 (ndrm > 1 ? sprintf(" (%d devices)", ndrm) : "")
      print "device_removed_count=" ndrm + 0
      if (ngerr) printf "gpu_errors=%d (the first: %s)\n", ngerr, gerr1
      if (nhung) printf "gpu_hung=%d (the first: %s)\n", nhung, hung1
      if (glost) printf "gpu_lost=%d command buffers\n", glost
      if (nlf) {
        if (haslfmax) {
          lf = sprintf("%d (max %s ms; worst: %s%s)", nlf, fmtms(lfmax), lfworst,
            (lflast != "" && lflast != lfworst ? "; last: " lflast : ""))
        } else {
          lf = sprintf("%d (last: %s)", nlf, lflast)
        }
        print "late_fences=" lf
        print "late_fences_count=" nlf
        if (haslfmax) print "late_fences_max=" fmtms(lfmax)
      }
      if (logbrk != "") print "log_breakpoint=" logbrk
      if (logkill != "") print "log_forced_kill=" logkill
      if (last_mpres) {
        print "last_present_pending=1"
        print "last_present_desc=" last_mpres_desc
      }
      if (pthr == "on") print "present_thread=on: the drawables off the commit thread (MULLION_PRESENT_THREAD=1)"
      else if (pthr == "off") print "present_thread=off: the drawables on the commit thread (MULLION_PRESENT_THREAD=0)"
      if (ndb) printf "drawable_blocked=%d (the longest logged wait %d ms)\n", ndb, dbmax
      if (npd) printf "present_dropped=%d frames (the longest wait for a drawable %d ms)\n", npd, pdmax
      if (rifn) printf "resets_in_flight=%d resets, %d lists handed to the queues%s\n", rifn, riflists, (rifalloc ? sprintf(" (%d allocator%s)", rifalloc, (rifalloc > 1 ? "s" : "")) : "")
      else if (rifalloc) printf "resets_in_flight=%d allocator%s (no RESETINFLIGHT counts logged)\n", rifalloc, (rifalloc > 1 ? "s" : "")
      if (npace) printf "present_pacing=%s%s\n", pace, (npace > 1 ? sprintf(" (the last of %d lines)", npace) : "")
      if (mtex != "") print "textures=" mtex
      if (shtot != "") print "shaders_failed=" shtot
      if (npt) printf "pipelines_late=%d made after the first Present, %.0f ms in all, the longest %.1f ms\n", ptlate, ptms, ptmax
      printf "hitches=%d\n", nh
      if (nh) {
        printf "hitch_ms=%.0f\n", hitchMs
        printf "hitch_d9mt=%d (%.0f%% of hitch time)\n", nd, 100 * dMs / (hitchMs ? hitchMs : 1)
        printf "hitch_game=%d (%.0f%% of hitch time)\n", ng, 100 * gMs / (hitchMs ? hitchMs : 1)
        top = ""
        for (k = 0; k < 3; k++) {
          best = ""; bv = 0
          for (c in cat) if (!(c in used) && cat[c] > bv) { best = c; bv = cat[c] }
          if (best == "") break
          used[best] = 1
          top = top (top == "" ? "" : ", ") sprintf("%s %.0f ms", best, bv)
        }
        print "hitch_top=" (top == "" ? "-" : top)
      }
      if (nrl) {
        printf "restore_seconds=%d\n", nrl
        for (k = 1; k <= 8; k++) {
          best = ""; bv = 0
          for (c in rc) if (!(c in rused) && rc[c] > bv) { best = c; bv = rc[c] }
          if (best == "") break
          rused[best] = 1
          if (frames) printf "restore_cause_%d=%7.2f/frame %7dx  %s\n", k, bv / frames, bv, best
          else        printf "restore_cause_%d=%7dx  %s\n", k, bv, best
        }
      }
      if (rs != "") print "restore_summary=" rs
      if (mp != "") print "memory_profile=" mp
      if (budget != "") print "wait_budget=" budget
      if (ab != "") print "ab=" ab
      if (fpsl != "") print "fps_limit=" fpsl
      if (overlay != "") print "overlay=" overlay
      if (cursor_size != "") print "cursor_size=" cursor_size
      if (fcap != "") print "fps_cap=" fcap
      if (dflc != "") print "flush_cap_d9mt=" dflc
      if (gpfv != "" || gbar != "" || gclr != "") {
        g = gpfv
        if (gbar != "") g = g (g == "" ? "" : ", ") gbar
        if (gclr != "") g = g (g == "" ? "" : ", ") gclr
        print "gpu_path=" g
      }
      if (cfgenv != "") print "config_env=" cfgenv
      if (nhz) printf "sm3_hazards=%d shaders (%s)\n", nhz, hzl
      if (seed != "") print seed
      if (scoff != "") print "statecache=" scoff
      else if (scload != "") print "statecache=" scload
      if (scpw != "") print "statecache_prewarm=" scpw
      if (scuse != "") printf "statecache_use=%s, %d new recorded%s\n", scuse, screc, scboost ? sprintf(", %d prewarms sped up", scboost) : ""
      if (scguardmsg != "") print "statecache_guard=" scguardmsg
      else if (scguard != "") print "statecache_guard=" scguard
      if (scwr != "") print "statecache_write=" scwr
      if (hasxsum || nxs) {
        if (hasxsum) { for (k in xsum) xt[k] = xsum[k]; xwhen = "session total" }
        else { for (k in xlin) xt[k] = xlin[k]; xwhen = sprintf("%d seconds with any", nxs) }
        xany = 0; for (k in xt) xany += xt[k]
      }
      if (xany) {
        printf "xfer_stretch=copy %d, resolve %d, blit %d (scaled %d, linear %d, convert %d, msaa %d), left alone %d (%s)\n",
          xt["stretch_copy"], xt["stretch_resolve"], xt["stretch_blit"], xt["stretch_scaled"], xt["stretch_linear"],
          xt["stretch_convert"], xt["stretch_msaa"], xt["stretch_skip"], xwhen
        printf "xfer_fill=render target %d, part %d, block-compressed %d, left alone %d\n",
          xt["fill_rt"], xt["fill_rect"], xt["fill_bc"], xt["fill_skip"]
      }
      if (np) {
        qs(psd, 1, np); qs(pmax, 1, np); qs(pd9, 1, np); qs(pgame, 1, np); qs(pgmax, 1, np); qs(pwait, 1, np)
        printf "pace_seconds=%d\n", np
        printf "pace_present_sd=%.2f ms median, %.2f p90 (max interval: %.1f median, %.1f p90)\n", pct(psd, np, 0.5), pct(psd, np, 0.9), pct(pmax, np, 0.5), pct(pmax, np, 0.9)
        printf "pace_frame=d9mt %.1f ms, device blocked %.1f ms (any thread), game %.1f ms (worst frame of a second: %.1f median, %.1f p90)\n", pct(pd9, np, 0.5), pct(pwait, np, 0.5), pct(pgame, np, 0.5), pct(pgmax, np, 0.5), pct(pgmax, np, 0.9)
        if (npc) {
          qs(pcpu, 1, npc); qs(pbusy, 1, npc); qs(pgc, 1, npc)
          printf "pace_cpu=%d ms/s median (d9mt %d, game %d), %d p90\n", pct(pcpu, npc, 0.5), pct(pbusy, npc, 0.5), pct(pgc, npc, 0.5), pct(pcpu, npc, 0.9)
          printf "pace_cpu_med=%d\n", pct(pcpu, npc, 0.5)
        }
      }
      if (ntc) {
        qs(tcp, 1, ntc); qs(tcw, 1, ntc); qs(top1, 1, ntop1)
        printf "threadcpu_seconds=%d\n", ntc
        printf "cpu_process=%d ms/s median, %d p90, %d max\n", pct(tcp, ntc, 0.5), pct(tcp, ntc, 0.9), tcp[ntc]
        printf "cpu_process_med=%d\n", pct(tcp, ntc, 0.5)
        printf "cpu_busiest=%d ms/s median, %d p90, %d max\n", pct(top1, ntop1, 0.5), pct(top1, ntop1, 0.9), top1[ntop1]
        printf "cpu_wineserver=%d ms/s median, %d p90, %d max\n", pct(tcw, ntc, 0.5), pct(tcw, ntc, 0.9), tcw[ntc]
        top = ""
        for (k = 0; k < 4; k++) {
          best = ""; bv = -1
          for (c in tct) if (!(c in tused) && tct[c] > bv) { best = c; bv = tct[c] }
          if (best == "") break
          tused[best] = 1
          top = top (top == "" ? "" : ", ") sprintf("%s %.0f", best, bv / ntc)
        }
        print "cpu_threads=" top
      }
      if (nfw != "" || nfany) {
        if (nfw == "on") print "native_fullscreen=on, " (nfon ? "the driver confirmed it (NATIVEFS: on)" : "not confirmed by the driver (no NATIVEFS: on line)")
        else if (nfw != "") print "native_fullscreen=" nfw (nfon ? ", but the driver said NATIVEFS: on" : "")
        else print "native_fullscreen=no wrapper line" (nfon ? ", the driver said NATIVEFS: on" : "")
        if (nfpend) nfnoent++
        if (nfon || nfent || nfexit || nfsn) {
          printf "nativefs_entries=%d entered, %d started\n", nfentd, nfent
          if (nfsn) {
            nfss = ""
            for (k = 1; k <= nfsn; k++)
              nfss = nfss (k > 1 ? ", " : "") nfsorder[k] (nfskip[nfsorder[k]] > 1 ? " (" nfskip[nfsorder[k]] ")" : "")
            print "nativefs_skipped=" nfss
          }
          nfrs = ""; for (k = 1; k <= nfrn; k++) nfrs = nfrs (k > 1 ? ", " : "") nfrorder[k] " " nfreason[nfrorder[k]]
          printf "nativefs_exits=%d%s\n", nfexit, (nfrs == "" ? "" : " (" nfrs ")")
          if (nfreason["fight"] > nffight) nffight = nfreason["fight"]
          nffs = ""
          if (nfefail) nffs = nffs ", enter failed " nfefail
          if (nfxfail) nffs = nffs ", exit failed " nfxfail
          if (nfstuck) nffs = nffs ", stuck " nfstuck
          if (nffight) nffs = nffs ", fight " nffight
          print "nativefs_failures=" (nffs == "" ? "none" : substr(nffs, 3))
          if (nfmax) printf "nativefs_longest=%s ms (%s)\n", nfmax, nfmaxw
        }
        nfws = ""
        if (nfw == "on" && !nfon) nfws = nfws "; the wrapper turned it on, the driver never said NATIVEFS: on (the engine'"'"'s own Mac driver ran?)"
        if (nfnoent) nfws = nfws sprintf("; %d enter without entered or enter failed", nfnoent)
        if (nfstuck) nfws = nfws "; stuck in the Space"
        if (nffight) nfws = nfws "; a fight over the window size"
        if (nfws != "") print "nativefs_warning=" substr(nfws, 3)
      }
      if (nrm) {
        qs(gcs, 1, ngc)
        printf "rawmouse_seconds=%d\n", nrm
        printf "rawmouse_events=GCMouse %d, AppKit %d sent, %d left out\n", rmg, rmn, rml
        if (ngc) printf "rawmouse_gc_rate=%d/s median (seconds with GCMouse moves: %d)\n", pct(gcs, ngc, 0.5), ngc
        printf "rawmouse_calibration=%d GCMouse device(s), %s pixels/count, speed %s\n", rmdev, (rmppc == "" ? "not measured" : rmppc), rmspeed
      }
    }' "$1" "$1"
}

get() { LC_ALL=C sed -n -e "/^$1=/{" -e 's/^[^=]*=//p' -e q -e '}' "$2"; }

# build_of <log>: "0.1.0-dev.1 cx-26.3.0-8 d9mt 68c7190" (app, Wine engine, d9mt) from the
# wrapper's first line in wine.log (none in logs of 0.0.x); started_of <log>: its start time
build_of() {
  LC_ALL=C sed -n -e 's/^SWTOR on Mac \([^:]*\): engine [^ ]* \([^,]*\), d9mt \([^,]*\), started .*/\1 \2 d9mt \3/p' -e '5q' "$1" | LC_ALL=C sed -n 1p
}
started_of() {
  LC_ALL=C sed -nE -e 's/^SWTOR on Mac [^:]*: engine .*, started ([0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2})$/\1/p' -e '5q' "$1" | LC_ALL=C sed -n 1p
}

# The analysis files, one per session (AN[0] alone, or 2 to 5 side by side), the logs' names;
# W: the width of a column but the last
AN=() ARMS=() W=36 HEADLINE=""
LETTERS=ABCDE
# label key: one line of the report from the analysis files (left out when no log has it)
row() {
  local label=$1 key=$2 i n=${#AN[@]} v any="" line
  local vals=()
  for ((i = 0; i < n; i++)); do v=$(get "$key" "${AN[$i]}"); vals[$i]=$v; any="$any$v"; done
  [ -n "$any" ] || return 0
  if [ "$n" -eq 1 ]; then printf '  %-38s %s\n' "$label" "${vals[0]}"; return 0; fi
  line=$(printf '  %-38s' "$label")
  for ((i = 0; i < n; i++)); do
    v=${vals[$i]:-n/a}
    if [ "$i" -lt $((n - 1)) ]; then line="$line $(printf "%-${W}s" "$v")"; else line="$line $v"; fi
  done
  printf '%s\n' "$line"
}

# classes <first> <count>: the renderers of those sessions (rclass), each once
classes() {
  local i c cl=""
  for ((i = $1; i < $1 + $2; i++)); do
    c=$(get rclass "${AN[$i]}")
    case " $cl " in *" $c "*) ;; *) cl="${cl:+$cl }$c" ;; esac
  done
  echo "$cl"
}

report() {
  local i n=${#AN[@]} per="" drv="the driver's" drvn=driver
  # the hitch rows name the driver when every session ran on the same one
  case "$(classes 0 "$n")" in dx9) drv="d9mt's" drvn=d9mt ;; mullion) drv="Mullion's" drvn=Mullion ;; esac
  [ "$SKIP" -gt 0 ] && echo "  (first $SKIP s left out)"
  # what each session ran on and how it was measured: in a block of its own per session when
  # there are more (too long for columns)
  if [ "$n" -eq 1 ]; then ident "${AN[0]}" "  %-38s %s\n"
  else
    for ((i = 0; i < n; i++)); do
      echo "  ${LETTERS:$i:1}: ${ARMS[$i]}"
      ident "${AN[$i]}" "    %-36s %s\n"
    done
    printf '%s\n' "$HEADLINE"
  fi
  row "Seconds with STATS lines" duration
  row "  window hidden or switching" hidden
  row "Frames" frames
  row "FPS: average" fps_avg
  row "  with the hidden seconds" fps_avg_all
  row "FPS: median second" fps_median
  row "FPS: worst 1% of seconds" fps_p1
  row "FPS: 1% low (slowest 1% of frames)" fps_low1
  row "Seconds below 58 fps (%)" below58
  row "Seconds below the display limit (%)" below_limit
  row "Frame time: average (ms)" ft_avg
  row "Frame time: median second's p99 (ms)" ft_p99_median
  row "Frame time: the session's p99" ft_p99_session
  row "Frame time: worst (ms)" ft_max
  row "Frames over 33 ms" slow33
  row "Frames over 50 ms" slow50
  row "Render-thread frames > 33 ms" slow33_rt
  row "Render-thread frames > 50 ms" slow50_rt
  row "Hitches (frames over 50 ms)" hitches
  row "  total hitch time (ms)" hitch_ms
  row "  $drv" hitch_d9mt
  row "  the game's" hitch_game
  row "  top $drvn causes" hitch_top
  row "Compiles" compiles
  row "Render-thread compile waits" compile_waits
  row "Memory peak (Metal, MiB)" mem_peak
  row "Process footprint peak (MiB)" footprint_peak
  row "Swap used, peak (MiB)" swap_peak
  row "Device removed" device_removed
  row "GPU errors (command buffers)" gpu_errors
  row "Stuck command buffers (GPU hung)" gpu_hung
  row "GPU work lost (d9mt's canary)" gpu_lost
  row "Late fence waits (Mullion)" late_fences
  row "DirectX 12 breakpoint crash" dx12_breakpoint
  row "DirectX 12 present stall" dx12_present_stall
  row "Present thread (Mullion)" present_thread
  row "nextDrawable waits of 50 ms or more" drawable_blocked
  row "Frames the present thread dropped" present_dropped
  row "Allocator resets in flight" resets_in_flight
  row "Present pacing (Mullion)" present_pacing
  row "Textures (Mullion)" textures
  row "Failed shaders" shaders_failed
  row "Late pipelines" pipelines_late
  row "Render passes per frame" rp
  row "  skipped (no-op) per frame" skip
  row "Command buffers per frame" cb
  row "Draws per frame" draws
  row "Attachment traffic saved (MiB/frame)" saved_mib_frame
  row "  over the session (GiB)" saved_gib
  row "  re-clears per frame" restore
  row "  its render-thread CPU time" att_cpu
  row "Clears per frame" clears
  row "Attachment optimization" att
  row "Memory profile" memory_profile
  row "Pipeline wait budget" wait_budget
  row "A/B switches (d9mt-ab.sh)" ab
  row "Overlay" overlay
  row "Cursor Size" cursor_size
  row "Frame Rate Limit" fps_limit
  row "  d9mt's frame cap" fps_cap
  row "d9mt's flush cap" flush_cap_d9mt
  row "GPU path" gpu_path
  row "DXVK_CONFIG" config_env
  row "Pass splits per frame" split
  row "Pipeline state cache" statecache
  row "  DX9 pipeline seed" state_cache_seed
  row "  prewarm" statecache_prewarm
  row "  pipelines the game needed" statecache_use
  row "  guard (ended during a prewarm)" statecache_guard
  row "  written at the end" statecache_write
  row "StretchRect (XFER)" xfer_stretch
  row "ColorFill (XFER)" xfer_fill
  row "SM3 shaders the converter fix covers" sm3_hazards
  row "PACE seconds" pace_seconds
  row "  Present interval sd" pace_present_sd
  row "  per frame (medians)" pace_frame
  row "  process CPU (PACE)" pace_cpu
  row "THREADCPU seconds" threadcpu_seconds
  row "  game process CPU" cpu_process
  row "  its busiest thread" cpu_busiest
  row "  wineserver CPU" cpu_wineserver
  row "  busiest threads (avg ms/s)" cpu_threads
  row "Raw mouse-look: seconds with moves" rawmouse_seconds
  row "  moves" rawmouse_events
  row "  GCMouse moves" rawmouse_gc_rate
  row "  speed" rawmouse_calibration
  row "Native fullscreen" native_fullscreen
  row "  entries" nativefs_entries
  row "  skipped" nativefs_skipped
  row "  exits (by reason)" nativefs_exits
  row "  failures" nativefs_failures
  row "  longest transition" nativefs_longest
  row "  warning" nativefs_warning
  if [ "$n" -eq 1 ]; then causes "${AN[0]}" ""
  else for ((i = 0; i < n; i++)); do causes "${AN[$i]}" "${LETTERS:$i:1}: "; done; fi
  for ((i = 0; i < n; i++)); do per="$per$(get ft_p99_session "${AN[$i]}")"; done
  if [ -n "$per" ]; then
    echo "  (STATS lines have per-second numbers: a second's 99th percentile is its slowest frame at"
    echo "   100 frames a second or fewer, and the session's p99 and true 1% low are not in the log)"
  fi
}

# ident <analysis> <format>: the session's build, start, settings, measurement and data
ident() {
  local label key v
  while IFS='|' read -r label key; do
    v=$(get "$key" "$1")
    [ -z "$v" ] || printf "$2" "$label" "$v"
  done <<'ROWS'
Renderer|renderer
SWTOR on Mac, Wine engine, d9mt|build
Game start|started
Attempt ID|attempt
Wine child|outcome
d9mt files (SHA-256)|d9mt_files
Driver files (SHA-256)|driver_files
Settings at the start|settings
Settings set|settings_set
Power, thermal, memory at the start|conditions
Display limit|display_limit
Measurement|mode
Interval|interval
Data|data
ROWS
}

# causes <analysis> <prefix>: the re-clears by cause, from the RESTORE lines
causes() {
  local k line n
  n=$(get restore_seconds "$1")
  [ -n "$n" ] || [ -n "$(get restore_summary "$1")" ] || return 0
  echo "  ${2}Re-clears by cause (RESTORE lines, ${n:-0} seconds with any):"
  for k in 1 2 3 4 5 6 7 8; do
    line=$(get "restore_cause_$k" "$1")
    [ -n "$line" ] && echo "    $line"
  done
  line=$(get restore_summary "$1")
  [ -z "$line" ] || echo "    session total at device release: $line"
}

# aba <first>: the three sessions from column <first> on as A/B/A arms (with more than three,
# the last three). Numbers only when every arm qualifies, else the reasons (the columns above
# stay): each arm names its build, d9mt files and settings (the wrapper's lines, 0.1.7 and
# later; without them nothing tells the arms apart), has instrumented frame times, and has the
# whole --mark interval (all <s> seconds in STATS windows of their own, shown, nothing short:
# every arm the same length, no tolerance); the first and the last ran the same build, d9mt
# files, A/B switches and settings. Then, per number, the drift between the two A arms and B
# against their mean. Arms of one sitting share the Mac's state and the scene: their frames
# are no independent samples, and this is no test. Arms on different renderers are no A/B/A;
# DirectX 12 arms are told apart by the wrapper's "driver files:" line in place of d9mt's.
aba() {
  local o=$1 j f k ok=1 why miss label key unit x y z fk=d9mt_files fl="d9mt files" fre
  local a=${AN[$1]} b=${AN[$1 + 1]} c=${AN[$1 + 2]}
  fre='^d3d9\.dll [0-9a-f]{12}, (d9mtmetal|winemetal)\.so [0-9a-f]{12}$'
  echo "The last three as A/B/A (${LETTERS:$o:1}, ${LETTERS:$o + 1:1}, ${LETTERS:$o + 2:1}: ${ARMS[$o]}, ${ARMS[$o + 1]}, ${ARMS[$o + 2]}):"
  case "$(classes "$o" 3)" in
    dx9) ;;
    *" "*) echo "  the arms ran on different renderers (their Renderer above): no A/B/A numbers"; return 0 ;;
    *) fk=driver_files fl="driver files" fre='^d3d12\.dll [0-9a-f]{12}, winemetal\.so [0-9a-f]{12}$' ;;
  esac
  for ((j = o; j < o + 3; j++)); do
    f=${AN[$j]} why="" miss=""
    for k in build settings "$fk"; do [ -n "$(get "$k" "$f")" ] || miss="$miss, $k"; done
    [ -z "$miss" ] || why="; no ${miss#, } line (a log before 0.1.7, or its start is missing)"
    # known, not just there: both files hashed (not the wrapper's "unknown" after its
    # deadline, nor "missing"), and the build's version and d9mt named (not the wrapper's "?")
    k=$(get "$fk" "$f")
    [ -z "$k" ] || printf '%s\n' "$k" | grep -qE "$fre" ||
      why="$why; the $fl not verified ($k)"
    k=$(get build "$f")
    case "$k" in "" ) ;; *"?"*) why="$why; the build not known ($k)" ;; esac
    case "$(get mode "$f")" in instrumented*) ;; *) why="$why; no frame times (Debug Logging off)" ;; esac
    case "$(get interval_ok "$f")" in
      yes) ;;
      no) why="$why; the interval is not whole (Interval: $(get interval "$f" | grep . || echo "no STATS lines"); Data: $(get data "$f"))" ;;
      *) why="$why; no --mark interval" ;;
    esac
    [ -z "$why" ] || { ok=0; echo "  ${LETTERS:$j:1} (${ARMS[$j]}): ${why#; }"; }
  done
  # the A/B switches: none when the log has the settings line but no d9mt-ab line
  for k in build "$fk" switches settings; do
    [ "$(sw "$k" "$a")" = "$(sw "$k" "$c")" ] || { ok=0; echo "  the first and the last differ in $k: not an A/B/A"; }
  done
  if [ "$ok" != 1 ]; then
    echo "  no A/B/A numbers: each arm needs its build, both $fl' hashes and settings, instrumented frame"
    echo "  times and the whole interval (all $MARK s), and the first and the last the same build"
    return 0
  fi
  [ "$(sw build "$a")|$(sw "$fk" "$a")|$(sw switches "$a")|$(sw settings "$a")" != \
    "$(sw build "$b")|$(sw "$fk" "$b")|$(sw switches "$b")|$(sw settings "$b")" ] ||
    echo "  B ran the same build, $fl, switches and settings as A: an A/A"
  while IFS='|' read -r label key unit; do
    x=$(get "$key" "$a"); y=$(get "$key" "$b"); z=$(get "$key" "$c")
    [ -n "$x" ] && [ -n "$y" ] && [ -n "$z" ] || continue
    awk -v l="$label" -v a="$x" -v b="$y" -v c="$z" -v u="$unit" 'BEGIN {
      m = (a + c) / 2
      printf "  %-36s A %s, A again %s (drift %+.2f%s); B %s: %+.2f%s against the A mean (%s)\n",
        l, a, c, c - a, u, b, b - m, u, (m != 0 ? sprintf("%+.1f%%", 100 * (b - m) / m) : "relative: n/a, the A mean is 0") }'
  done <<'ROWS'
FPS: average|fps_avg|
Frame time: average (ms)|ft_avg|
Seconds below 58 fps (%)|below58| pp
Game process CPU (ms/s, median)|cpu_process_med|
Process CPU (PACE, ms/s, median)|pace_cpu_med|
ROWS
  echo "  (one sitting: no significance test. A difference no larger than the drift shows nothing;"
  echo "   a speed claim needs the same A/B/A again on another day)"
}

# sw <key> <analysis>: get, and for "switches" the A/B switches, "none" when the log has the
# wrapper's settings line but no d9mt-ab line (unknown, empty, without the settings line)
sw() {
  if [ "$1" = switches ]; then
    if [ -n "$(get ab "$2")" ]; then get ab "$2"; elif [ -n "$(get settings "$2")" ]; then echo none; fi
  else get "$1" "$2"; fi
}

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

# is_game_crash_name <basename>: true for macOS crash/hang/spin reports of the game or Wine
# (swtor_RC2.exe, swtor.exe, wine*), never this app, wineserver or Broadsword's mac_wine
is_game_crash_name() {
  local lc
  lc=$(printf '%s\n' "$1" | LC_ALL=C tr 'A-Z' 'a-z')
  case "$lc" in
    *.ips|*.crash|*.hang|*.spin) ;;
    *) return 1 ;;
  esac
  case "$lc" in
    "swtor on mac"*|swtoronmac*|wineserver*|mac_wine*) return 1 ;;
    swtor_rc2*|swtor.exe*|swtor-*|swtor_*|wine*) return 0 ;;
    *) return 1 ;;
  esac
}

# report_timestamp <file>: "YYYY-MM-DD HH:MM:SS" from the report's header or filename, or ""
report_timestamp() {
  local f=$1 ts
  ts=$(LC_ALL=C awk '
    NR > 40 { exit }
    /"(timestamp|captureTime)"[ \t]*:[ \t]*"[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]/ {
      if (match($0, /[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]/)) {
        print substr($0, RSTART, RLENGTH); exit
      }
    }
    /^Date\/Time:[ \t]*[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]/ {
      if (match($0, /[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]/)) {
        print substr($0, RSTART, RLENGTH); exit
      }
    }' "$f" 2>/dev/null)
  if [ -n "$ts" ]; then printf '%s\n' "$ts"; return 0; fi
  printf '%s\n' "${f##*/}" | LC_ALL=C awk '
    match($0, /[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9]/) {
      s = substr($0, RSTART, RLENGTH)
      printf "%s %s:%s:%s\n", substr(s, 1, 10), substr(s, 12, 2), substr(s, 14, 2), substr(s, 16, 2)
    }'
}

# inspect_crash_report <file>: emits "brk=<token>" and/or "hang=<kind>" lines
inspect_crash_report() {
  local f=$1 lc
  lc=$(printf '%s\n' "${f##*/}" | LC_ALL=C tr 'A-Z' 'a-z')
  case "$lc" in
    *.hang) echo "hang=hang report" ;;
    *.spin) echo "hang=spin report" ;;
  esac
  LC_ALL=C awk '
    /"type"[ \t]*:[ \t]*"EXC_BREAKPOINT"/ || /^Exception Type:[ \t]*EXC_BREAKPOINT/ {
      if (!brk) brk = "EXC_BREAKPOINT"
    }
    /(^|[^0-9A-Za-z_])EXCEPTION_BREAKPOINT([^0-9A-Za-z_]|$)/ {
      if (!brk) brk = "EXCEPTION_BREAKPOINT"
    }
    /(^|[^0-9A-Za-z_])STATUS_BREAKPOINT([^0-9A-Za-z_]|$)/ {
      if (!brk) brk = "STATUS_BREAKPOINT"
    }
    /(^|[^0-9a-fA-F])0[xX]80000003([^0-9a-fA-F]|$)/ {
      if (!brk) brk = "0x80000003"
    }
    END {
      if (brk) print "brk=" brk
    }' "$f" 2>/dev/null
}

inspect_hold_log() {
  LC_ALL=C awk -v started="$2" -v id="$3" '
    /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9] \[[0-9]+\] game ended after / {
      if (id != "") {
        if (id == "unknown" || $8 != "attempt=" id) next
        if ($9 ~ /^elapsed_ms=[0-9]+$/ && length($9) <= 29) elapsed = ", " substr($9, 12) " ms"
      } else if (started == "" || ($1 " " $2) < started || $8 !~ /^\(/) next
      matches++
      how = $0; sub(/.*\): /, "", how)
    }
    END {
      if (matches != 1 || (id != "" && elapsed == "") ||
          !(how ~ /^exit code [0-9]+$/ || how ~ /^signal [0-9]+ \(SIG[A-Z0-9]+\)(, core dumped)?$/)) print "unknown"
      else print how elapsed
    }' "$1" 2>/dev/null || echo unknown
}

# classify_dx12 <analysis>: correlates DirectX 12 breakpoint crashes and present stalls with
# hold.log and macOS crash/hang/spin reports (DirectX 12 sessions only)
classify_dx12() {
  local an=$1 rclass started lf_count lf_max log_brk log_kill dev_removed pres_pending pres_desc
  local hold_brk="" hold_kill="" hold_clean="" rep_brk="" rep_hang=""
  local brk_src="" brk_label="" lf_note="" stall_why="" i d f base rts tok kind line
  rclass=$(get rclass "$an")
  [ -n "$rclass" ] && [ "$rclass" != dx9 ] || return 0

  started=$(get started "$an")
  lf_count=$(get late_fences_count "$an")
  lf_max=$(get late_fences_max "$an")
  log_brk=$(get log_breakpoint "$an")
  log_kill=$(get log_forced_kill "$an")
  dev_removed=$(get device_removed_count "$an")
  pres_pending=$(get last_present_pending "$an")
  pres_desc=$(get last_present_desc "$an")

  case "$(get outcome "$an")" in
    "signal 5 (SIGTRAP)"*) hold_brk="SIGTRAP in hold.log" ;;
    "signal 9 (SIGKILL)"*) hold_kill="forced kill (SIGKILL) in hold.log" ;;
    "signal 15 (SIGTERM)"*) hold_kill="forced kill (SIGTERM) in hold.log" ;;
    "exit code 0"|"exit code 0,"*) hold_clean=1 ;;
  esac

  : >"$tmp/crashes"
  for ((i = 0; i < ${#CRASH_REPORTS[@]}; i++)); do
    f=${CRASH_REPORTS[$i]}
    [ -r "$f" ] && printf '%s\n' "$f" >>"$tmp/crashes"
  done
  for ((i = 0; i < ${#CRASH_DIRS[@]}; i++)); do
    d=${CRASH_DIRS[$i]}
    [ -d "$d" ] || continue
    for f in "$d"/*; do
      [ -f "$f" ] && [ -r "$f" ] || continue
      is_game_crash_name "${f##*/}" || continue
      printf '%s\n' "$f" >>"$tmp/crashes"
    done
  done

  if [ -s "$tmp/crashes" ]; then
    LC_ALL=C sort -u "$tmp/crashes" >"$tmp/crashes.sorted"
    while IFS= read -r f; do
      [ -r "$f" ] || continue
      rts=$(report_timestamp "$f")
      if [ -n "$started" ]; then
        [ -n "$rts" ] || continue
        if [[ "$rts" < "$started" ]]; then continue; fi
      fi
      base=${f##*/}
      tok="" kind=""
      while IFS= read -r line; do
        case "$line" in
          brk=*) [ -n "$tok" ] || tok=${line#brk=} ;;
          hang=*) [ -n "$kind" ] || kind=${line#hang=} ;;
        esac
      done <<EOF
$(inspect_crash_report "$f")
EOF
      if [ -n "$tok" ] && [ -z "$rep_brk" ]; then rep_brk="$tok in $base"; fi
      if [ -n "$kind" ] && [ -z "$rep_hang" ]; then rep_hang="$kind $base"; fi
    done <"$tmp/crashes.sorted"
  fi

  for line in "$log_brk" "$rep_brk" "$hold_brk"; do
    [ -n "$line" ] && brk_src="${brk_src:+$brk_src, }$line"
  done
  if [ -n "$brk_src" ]; then
    if [ -n "$lf_count" ] && [ "$lf_count" -gt 0 ]; then
      if [ "$lf_count" = 1 ]; then lf_note="1 late fence wait seen"; else lf_note="$lf_count late fence waits seen"; fi
      [ -z "$lf_max" ] || lf_note="$lf_note, max $lf_max ms"
    else
      lf_note="no MULLION-LATE-FENCE lines logged"
    fi
    # A breakpoint only in macOS .ips/.crash reports is a native trap (Mullion, Metal, Rosetta or
    # Wine Unix side), whereas wine.log / hold.log evidence points to a Windows-side breakpoint.
    if [ -n "$log_brk" ] || [ -n "$hold_brk" ]; then
      brk_label="likely game-side GPU-hang / watchdog breakpoint"
    else
      brk_label="native trap"
    fi
    printf 'dx12_breakpoint=%s (%s; %s)\n' "$brk_label" "$brk_src" "$lf_note" >>"$an"
    return 0
  fi

  if [ "$pres_pending" = 1 ] && [ "${dev_removed:-0}" = 0 ] && [ "$hold_clean" != 1 ]; then
    stall_why="stuck present command buffer (MULLION-GPU-HUNG)"
    [ -z "$rep_hang" ] || stall_why="$stall_why, $rep_hang"
    [ -z "$hold_kill" ] || stall_why="$stall_why, $hold_kill"
    [ -z "$log_kill" ] || stall_why="$stall_why, $log_kill"
    printf 'dx12_present_stall=likely frame-latency / present stall (%s; last Mullion activity: %s with no completion)\n' \
      "$stall_why" "$pres_desc" >>"$an"
  fi
}

# analysis <log> <file>: the analysis and the wrapper's first line
analysis() {
  analyze "$1" >"$2"
  { echo "build=$(build_of "$1")"; echo "started=$(started_of "$1")"; } >>"$2"
  local id hold="$HOLD_LOG" started sibling dir=""
  id=$(get attempt "$2")
  case "${1##*/}" in wine.log|wine.log.[1-4]) dir=$(dirname "$1") ;; esac
  if [ -n "$dir" ] && { [ -n "$id" ] || [ -z "$COMPARE" ]; }; then
    hold=${hold:-$dir/hold.log}
  fi
  if [ -f "$hold" ]; then
    started=$(get started "$2")
    if [ -n "$dir" ] && [ -z "$id" ] && [ -n "$started" ]; then
      for sibling in "$dir"/wine.log{,.1,.2,.3,.4}; do
        [ -f "$sibling" ] && ! [ "$sibling" -ef "$1" ] || continue
        head -n 12 "$sibling" | LC_ALL=C grep -a '^SWTOR on Mac attempt:' >/dev/null && continue
        if [ "$(started_of "$sibling")" = "$started" ]; then started=""; break; fi
      done
    fi
    echo "outcome=$(inspect_hold_log "$hold" "$started" "$id")" >>"$2"
  elif [ -n "$id" ] || [ -n "$HOLD_LOG" ]; then
    echo "outcome=unknown" >>"$2"
  fi
  classify_dx12 "$2"
}

if [ -n "$COMPARE" ]; then
  [ $# -ge 2 ] && [ $# -le 5 ] || usage
  for f in "$@"; do [ -r "$f" ] || { echo "Cannot read $f" >&2; exit 1; }; done
  i=0 ns0=""
  for f in "$@"; do
    analysis "$f" "$tmp/$i"; AN[$i]="$tmp/$i"; ARMS[$i]=${f##*/}
    [ "$(get stats "$tmp/$i")" != 0 ] || ns0=1
    i=$((i + 1))
  done
  [ $# -eq 2 ] || W=28
  echo "SWTOR on Mac session report: comparison"
  case "$(classes 0 $#)" in
    *" "*) echo "  These sessions ran on different renderers (each one's Renderer below): their numbers side by side, no A/B/A" ;;
  esac
  # the columns' heading, above the numbers (report)
  HEADLINE=$(printf '  %-38s' "")
  for ((i = 0; i < $#; i++)); do
    if [ "$i" -lt $(($# - 1)) ]; then HEADLINE="$HEADLINE $(printf "%-${W}s" "${LETTERS:$i:1}: ${ARMS[$i]}")"
    else HEADLINE="$HEADLINE ${LETTERS:$i:1}: ${ARMS[$i]}"; fi
  done
  report
  if [ -n "$ns0" ]; then
    echo "  (n/a: no STATS lines in that log: Debug Logging was off, or the session ran a build"
    echo "   before 0.0.6-dev. Hitches and compile waits still compare.)"
  fi
  [ $# -lt 3 ] || { echo; aba $(($# - 3)); }
  exit 0
fi

wake_report() {
  local log=$1 dir suffix game f pid found=""
  case "${log##*/}" in wine.log|wine.log.[1-4]) ;; *) return ;; esac
  game=$(LC_ALL=C sed -nE 's/^SWTOR on Mac heat: (swtor(_RC2)?\.exe) WINE_HEAT_WAKE=eventcount$/\1/p; 7q' "$log")
  [ -n "$game" ] || return 0
  dir=$(dirname "$log")
  suffix=${log##*wine.log}
  # I match the client because start.exe can give it a different PID from the receipt.
  for f in "$dir"/heat-[0-9]*.log"$suffix"; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue
    pid=${f##*/heat-}
    pid=${pid%.log*}
    case "$pid" in *[!0-9]*) continue ;; esac
    if ! LC_ALL=C awk -v pid="$pid" -v game="$game" '
      NR == 1 && $1 == "heat" && $2 == "pid" && $3 == pid && $4 == "exe" && $5 == game && $6 == "mode" {
        for (i = 7; i <= NF && $i != "seconds"; i++) if ($i == "eventcount") seen = 1
        valid = seen && $i == "seconds"
      }
      { exit }
      END { exit !valid }
    ' "$f"; then
      echo "WARNING: WINE_HEAT_WAKE=eventcount requested but unconfirmed in the heat mode header"
      return 0
    fi
    found=1
  done
  if [ -n "$found" ]; then echo "Wake mode: eventcount"
  else echo "WARNING: WINE_HEAT_WAKE=eventcount requested but no heat log found"; fi
}

[ $# -le 1 ] || usage
LOG="${1:-$LOGS/wine.log}"
[ -r "$LOG" ] || { echo "Cannot read $LOG" >&2; exit 1; }
analysis "$LOG" "$tmp/a"
AN=("$tmp/a")
echo "SWTOR on Mac session report: $LOG"
wake_report "$LOG"
report
if [ "$(get stats "${AN[0]}")" = 0 ]; then
  case "$(get rclass "${AN[0]}")" in
    d3dmetal) echo "  (no STATS lines: D3DMetal logs no frame numbers; the Metal HUD shows them)" ;;
    mullion)
      echo "  (no STATS lines: Debug Logging was off (Mullion's MULLION_STATS), or a Mullion build without"
      echo "   them; frame numbers from HITCH/COMPILE/DIAG MEM lines only)" ;;
    *)
      echo "  (no STATS lines: Debug Logging was off, or the session ran a build before 0.0.6-dev;"
      echo "   frame numbers from HITCH/COMPILE/DIAG MEM lines only)" ;;
  esac
fi
if [ -n "$KEEP" ]; then
  som="$LOGS/../../Application Support/SWTOR on Mac"
  if [ -f "$som/env-arm64" ] && [ "$(cat "$som/generation" 2>/dev/null)" != legacy ]; then
    version=$(get SWTOR_APP_VERSION "$som/env-arm64")
  else
    version=$(LC_ALL=C sed -n '1s/^# SWTOR on Mac \([^:]*\):.*/\1/p; 1q' "$som/env" 2>/dev/null || true)
  fi
  case "$version" in *[!0-9A-Za-z.+-]*) version="" ;; esac
  mkdir -p "$LOGS/sessions"
  dest="$LOGS/sessions/wine-$(date -r "$LOG" +%Y%m%d-%H%M)${version:+-$version}.log"
  cp "$LOG" "$dest"
  echo "Saved a copy: $dest"
fi
