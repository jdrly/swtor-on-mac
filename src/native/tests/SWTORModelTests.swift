import AVFoundation
import Combine
import SwiftUI

@MainActor
enum SWTORModelTests {
  private static func withWatchdog(
    _ label: String,
    limit: Duration = .seconds(3),
    _ body: @escaping @MainActor @Sendable () async throws -> Void
  ) async throws {
    let deadline = ContinuousClock.now + limit
    let work = Task { @MainActor in
      try await body()
    }
    let timer = Task {
      try await Task.sleep(for: limit)
      work.cancel()
    }
    defer {
      timer.cancel()
      work.cancel()
    }
    do {
      try await work.value
    } catch is CancellationError {
      throw SWTORFailure("Watchdog timeout (\(limit)) in \(label)")
    }
    if ContinuousClock.now >= deadline {
      throw SWTORFailure("Watchdog exceeded \(limit) in \(label)")
    }
  }

  @MainActor
  private final class QuitProbe {
    var terminated = 0
    var revealed = 0
    var alerts = [LauncherOperation.QuitAlert]()
  }

  static func run() async throws {
    func check(_ passed: Bool, _ name: String) throws {
      if !passed { throw SWTORFailure("Failed: " + name) }
    }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let script = directory.appendingPathComponent("backend/main.sh")
    try FileManager.default.createDirectory(at: script.deletingLastPathComponent(), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let backend = SWTORBackendClient(resources: directory)

    try """
    set -eu
    echo '@protocol 1'
    [ -n "$HOME" ]
    echo "@kv home $HOME"
    echo '@done'
    """.write(to: script, atomically: true, encoding: .utf8)
    let status = try await backend.run("status")
    try check(status["home"] == ProcessInfo.processInfo.environment["HOME"], "status inherits HOME")

    var frames = SWTORFrames()
    for line in ["diagnostic", "@protocol 1", "@kv broken", "@kv name The Old Republic", "@step incomplete",
                 "@step engine active Checking components", "@step engine done Components verified",
                 "@progress 0.5 Preparing settings", "@progress inf Invalid", "@notice test", "@done"] {
      frames.receive(line)
    }
    try frames.validate()
    try check(frames.values == ["name": "The Old Republic"] &&
              frames.progress == .init(fraction: 0.5, detail: "Preparing settings", steps: [
                .init(id: "engine", title: "Components verified", state: .done),
              ]), "protocol fields")

    var preparation = SWTORFrames()
    preparation.receive("@protocol 1")
    preparation.receive("@progress 1 Installation verified")
    preparation.receive("@step shaders active Optimizing shaders...")
    try check(preparation.progress.fraction == 0 && preparation.progress.detail == nil, "immediate zero shader bar")
    preparation.receive("@progress 0.5 Optimizing shaders (50/100)")
    preparation.receive("@step shaders active Optimizing shaders...")
    try check(preparation.progress.fraction == 0.5, "repeat active step keeps progress")

    try check(preparation.progress.distinctDetail == "Optimizing shaders (50/100)", "keep distinct counts")
    for detail in ["Optimizing shaders...", "Optimizing shaders …  ", "Optimizing shaders"] {
      preparation.receive("@progress 0.6 " + detail)
      try check(preparation.progress.distinctDetail == nil, "suppress duplicate detail")
    }

    let header = "@protocol 1\n"
    let ready = "@ready broadsword-mac /tmp/App.app"
    let complete = ready + "\n@done"
    func play(_ output: String, exit: Int = 0) async throws -> SWTORBackendClient.Play {
      try "test \"$1\" = prepare-play || exit 2\nprintf '%s' '\(output)'\nexit \(exit)\n"
        .write(to: script, atomically: true, encoding: .utf8)
      return await backend.preparePlay()
    }
    try check(try await play(header + complete) == .ready("broadsword-mac", URL(fileURLWithPath: "/tmp/App.app")),
              "clean play and final unterminated line")
    try check(try await play(header + ready + "\n@error Refresh failed\n@done") == .blocked("Refresh failed"),
              "error before done")
    try check(try await play(header + "@notice changing\n@error The launcher is updating", exit: 1) ==
              .blocked("The launcher is updating. Try again shortly."), "friendly notice survives the error")
    try check(try await play(header + "@error Primary failure\n@notice busy\n@done", exit: 1) ==
              .blocked("Primary failure"), "first error survives later notice")
    try check(SWTORBackendClient.sanitizeErrorContext("fail at /Users/alice/dir test@example.com\nline2", home: "/Users/alice") ==
              "fail at ~/dir EMAIL line2", "error context sanitization")
    try """
    echo '/tmp/SWTOR-on-Mac-logs-2027-01-01-1200.zip'
    echo ''
    echo '   '
    """.write(to: directory.appendingPathComponent("collect-logs.sh"), atomically: true, encoding: .utf8)
    let logArchive = try await backend.collectLogs(screenLimit: nil, includeRecipes: false)
    try check(logArchive.path == "/tmp/SWTOR-on-Mac-logs-2027-01-01-1200.zip", "collect-logs ignores trailing blank lines")
    try "sleep 2\n".write(to: script, atomically: true, encoding: .utf8)
    do {
      _ = try await backend.run("status", timeout: .milliseconds(50))
      throw SWTORFailure("Expected timeout error")
    } catch {
      try check(error.localizedDescription == "The operation timed out.", "run timeout message")
    }
    try "sleep 2\n".write(to: directory.appendingPathComponent("collect-logs.sh"), atomically: true, encoding: .utf8)
    do {
      _ = try await backend.collectLogs(screenLimit: nil, includeRecipes: false, timeout: .milliseconds(50))
      throw SWTORFailure("Expected collect-logs timeout error")
    } catch {
      try check(error.localizedDescription == "The operation timed out.", "collect-logs timeout message")
    }
    for (output, code) in [
      ("", 1), (header + complete, 1), (complete, 0), ("@protocol 2\n" + complete, 0),
      ("@kv a b\n" + header + complete, 0), (header + "@notice busy\n" + complete, 0),
      (header + "@notice changing\n" + complete, 0), (header + "@done", 0), (header + ready, 0),
      (header + "@ready broadsword-mac \n@done", 0), (header + complete + "\n@error", 0),
    ] {
      guard case .blocked(let reason) = try await play(output, exit: code), !reason.isEmpty else {
        throw SWTORFailure("Accepted unsafe stream: \(output), exit \(code)")
      }
    }

    func title(_ model: SWTORLauncherModel) -> String {
      if case .button(let label, _, _, _, _) = model.snapshot.actions.primary.kind { return label }
      return ""
    }
    var isolatedSuites = [String]()
    defer {
      for name in isolatedSuites {
        UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
      }
    }
    func makeIsolatedDefaults() -> UserDefaults {
      let name = "swtor-model-tests.\(UUID().uuidString)"
      isolatedSuites.append(name)
      let defaults = UserDefaults(suiteName: name)!
      defaults.removePersistentDomain(forName: name)
      return defaults
    }
    let standardAnimInitial = UserDefaults.standard.object(forKey: "LauncherAnimations") as? Bool
    let standardRecipeInitial = UserDefaults.standard.object(forKey: "IncludeSanitizedDX9Recipes") as? Bool
    let preferences = makeIsolatedDefaults()
    let old = SWTORLauncherModel(resources: directory, version: "26.7.3", preferences: makeIsolatedDefaults())
    try check(title(old) == "Get v0.1.19" && old.snapshot.stage.header == .heading("macOS 27 required") &&
              !old.isSupportedMacOS, "floor")
    old.updater.offer("0.4.0")
    try check(old.snapshot.releases.offeredVersion == nil && old.snapshot.actions.secondary == nil,
              "unsupported macOS suppresses update offers")
    let oldUpdateRows = old.snapshot.settings.tabs.flatMap(\.sections).first { $0.id == "updates" }?.rows ?? []
    guard let oldCheckNow = oldUpdateRows.first(where: { $0.id == "Check Now" }),
          case .action(_, .disabled, _) = oldCheckNow.kind,
          let oldAutoUpdate = oldUpdateRows.first(where: { $0.id == "updates" }),
          case .toggle(_, false, _) = oldAutoUpdate.kind else {
      throw SWTORFailure("Unsupported macOS did not disable Maintenance update controls")
    }
    let model = SWTORLauncherModel(resources: directory, version: "27.0", preferences: preferences)
    try check(model.isSupportedMacOS, "supported macOS reports isSupportedMacOS")
    let supportedUpdateRows = model.snapshot.settings.tabs.flatMap(\.sections).first { $0.id == "updates" }?.rows ?? []
    guard let supportedCheckNow = supportedUpdateRows.first(where: { $0.id == "Check Now" }),
          case .action(_, .idle, _) = supportedCheckNow.kind else {
      throw SWTORFailure("Supported macOS did not enable Check Now")
    }
    for (generation, app, button) in [("none", "missing", "Get SWTOR"), ("none", "/Applications/App.app", "Install"),
                                      ("legacy", "/Applications/App.app", "Upgrade to " + SWTORApp.version),
                                      ("arm64", "/Applications/App.app", "Play")] {
      try """
      echo '@protocol 1'
      case "$1" in
        status) echo '@kv generation \(generation)'; echo '@kv official_app \(app)' ;;
        settings-get) echo '@kv renderer dx9'; echo '@kv vsync 1'; echo '@kv fps_limit 0' ;;
        *) exit 1 ;;
      esac
      echo '@done'
      """.write(to: script, atomically: true, encoding: .utf8)
      model.refresh()
      await model.job?.value
      await model.refreshTask?.value
      try check(title(model) == button && model.snapshot.modal == nil, generation + " stage")
    }
    try check(model.snapshot.stage.pinnedContent != nil && model.canConfigure && model.values["renderer"] == "dx9",
              "renderer ready")
    try check(model.snapshot.settings.tabs[0].sections[0].rows.contains { $0.id == "native_fullscreen" },
              "native fullscreen in Graphics")
    let now = Date()
    let receiptFile = directory.appendingPathComponent("launch-receipt.txt")
    try "wine_pid=91\nexe=swtor.exe\ngeneration=arm64\nverification=passed\n"
      .write(to: receiptFile, atomically: true, encoding: .utf8)
    typealias Handoff = SWTORHandoff
    let passed = Handoff.Receipt.read(receiptFile, since: now.addingTimeInterval(-1))
    try check(passed == .passed(91) && Handoff.Receipt.read(receiptFile, since: now.addingTimeInterval(10)) == nil,
              "only the current launch receipt counts")
    let failedReceiptFile = directory.appendingPathComponent("launch-receipt-failed.txt")
    try "wine_pid=91\nexe=swtor.exe\nverification=failed: components\n"
      .write(to: failedReceiptFile, atomically: true, encoding: .utf8)
    try check(Handoff.Receipt.read(failedReceiptFile, since: now.addingTimeInterval(-1)) == .failed("components"),
              "preserve failure reason from launch receipt")
    try "wine_pid=91\nexe=swtor.exe\nverification=failed\n"
      .write(to: failedReceiptFile, atomically: true, encoding: .utf8)
    try check(Handoff.Receipt.read(failedReceiptFile, since: now.addingTimeInterval(-1)) == .failed(nil),
              "handle bare verification=failed receipt")
    var launch = Handoff(now: now)
    func waiting(_ offset: Double, official: Bool = false, receipt: Handoff.Receipt? = nil, live: Bool = false) -> Bool {
      launch.waiting(now: now.addingTimeInterval(offset), official: official, receipt: receipt, live: live)
    }
    model.sessionChanged(.init(elapsedText: "", active: false))
    try check(waiting(45, official: true) && waiting(2400, official: true) && waiting(2405) &&
              waiting(2410, receipt: passed, live: true),
              "active official launcher survives >30-min patching into bootstrap and live Wine PID")
    model.play()
    try check(model.job == nil && model.snapshot.stage.status.label == "Starting" && !model.canConfigure &&
              model.shouldPostponeRelaunch && title(model).isEmpty, "no Play during startup")
    let sessionOrigin = now.addingTimeInterval(-12)
    model.handleSessionEvent(.running(start: sessionOrigin, targetTitle: "Star Wars: The Old Republic"))
    try check(title(model) == "Show Game" && model.sessionStart == sessionOrigin &&
              model.sessionTargetTitle == "Star Wars: The Old Republic", "running after discovery")
    var steadyTicks = 0
    let tickWatch = model.objectWillChange.sink { _ in steadyTicks += 1 }
    model.handleSessionEvent(.running(start: sessionOrigin, targetTitle: "Star Wars: The Old Republic"))
    if let currentSession = model.snapshot.stage.session {
      model.sessionChanged(currentSession, start: sessionOrigin, targetTitle: "Star Wars: The Old Republic")
    }
    try await Task.sleep(for: .milliseconds(120))
    tickWatch.cancel()
    try check(steadyTicks == 0, "zero objectWillChange ticks during steady-state running session")
    model.sessionChanged(nil)
    await model.refreshTask?.value
    try check(title(model) == "Play" && !waiting(2411, receipt: passed) &&
              !waiting(2412, official: true, receipt: .failed("components")) && waiting(2413) && !waiting(2434),
              "release on exit, failed receipt and post-official 20s bootstrap timeout")
    var tracker = SWTORSessionTracker()
    let officialStart = now
    let gameStart = now.addingTimeInterval(1500)
    try check(tracker.apply(action: .official, pid: 400, kind: .official, launchDate: officialStart,
                            title: "Official Launcher", now: now) ==
              .running(start: officialStart, targetTitle: "Official Launcher"), "track external official launcher")
    tracker.clearDeadTargetIfNeeded(alive: false)
    try check(tracker.active == nil, "clear dead official target during handoff")
    try check(tracker.apply(action: .game, pid: 500, kind: .game, launchDate: gameStart,
                            title: "Star Wars: The Old Republic", now: gameStart) ==
              .running(start: gameStart, targetTitle: "Star Wars: The Old Republic"),
              "external official->game promotion resets start to game launchDate")
    try check(tracker.apply(action: .game, pid: 500, kind: .game, launchDate: gameStart,
                            title: "Star Wars: The Old Republic", now: gameStart.addingTimeInterval(5)) == nil,
              "steady-state game refresh emits zero events")
    var closedTracker = SWTORSessionTracker()
    try check(closedTracker.apply(action: .official, pid: 401, kind: .official, launchDate: officialStart,
                                  title: "Official Launcher", now: officialStart) ==
              .running(start: officialStart, targetTitle: "Official Launcher"),
              "track external official launcher before close")
    closedTracker.clearDeadTargetIfNeeded(alive: false)
    try check(closedTracker.apply(action: .keep, pid: nil, kind: nil, launchDate: nil,
                                  title: nil, now: officialStart.addingTimeInterval(1)) == nil &&
              closedTracker.apply(action: nil, pid: nil, kind: nil, launchDate: nil,
                                  title: nil, now: officialStart.addingTimeInterval(22)) == .ended &&
              closedTracker.apply(action: nil, pid: nil, kind: nil, launchDate: nil,
                                  title: nil, now: officialStart.addingTimeInterval(25)) == nil,
              "closing external official launcher emits ended once after bootstrap timeout")
    model.handleSessionEvent(.failed(Handoff.failureMessage(for: "components")))
    try check(model.snapshot.stage.status.label == "Launch failed" && title(model) == "Repair Engine" &&
              (model.snapshot.stage.bodyText?.contains("components") == true),
              "handoff failure surfaces launch verification reason")
    model.refresh(interactive: true)
    await model.job?.value
    func makeProcArgs2(execPath: String, args: [String], env: [String]) -> [UInt8] {
      var buf = [UInt8]()
      var argcVal = Int32(args.count)
      withUnsafeBytes(of: &argcVal) { buf.append(contentsOf: $0) }
      buf.append(contentsOf: execPath.utf8)
      buf.append(contentsOf: [0, 0, 0])
      for arg in args {
        buf.append(contentsOf: arg.utf8)
        buf.append(0)
      }
      for entry in env {
        buf.append(contentsOf: entry.utf8)
        buf.append(0)
      }
      return buf
    }
    let procBuf = makeProcArgs2(
      execPath: "/engine-arm64/bin/wine64-preloader",
      args: ["wine64-preloader", "C:\\game\\swtor.exe", "-set", "username"],
      env: ["OTHER=1", "WINEPREFIX=/Users/test/prefix-arm64"]
    )
    let parsedProc = SWTORSessionMonitor.parseProcArgs2(procBuf)
    try check(parsedProc?.name == "C:\\game\\swtor.exe" && parsedProc?.prefix == "/Users/test/prefix-arm64",
              "KERN_PROCARGS2 extracts guest executable and preserves WINEPREFIX")
    var session = SWTORSessionState(handoff: Handoff(now: now))
    func step(_ offset: Double, official: Bool = false, receipt: Handoff.Receipt? = nil,
              live: Bool = false, game: SWTORSessionState.Game? = nil) -> SWTORSessionState.Action? {
      session.refresh(now: now.addingTimeInterval(offset), official: official ? now : nil,
                      receipt: receipt, live: live, game: game)
    }
    try check(step(1, official: true) == .keep && step(2) == .keep &&
              step(7, receipt: passed, live: true) == .keep && step(35, receipt: passed, live: true) == .keep &&
              step(36, receipt: passed, game: .accessory) == .keep && step(40, receipt: passed, game: .regular) == .game &&
              session.finishOnShow,
              "keep Starting through slow Wine startup and accessory promotion")
    session = SWTORSessionState()
    try check(step(1, official: true) == .official && step(2) == .keep && session.receiptSince == now &&
              step(7) == .keep && step(8, receipt: passed, live: true) == .keep &&
              session.handoff?.focusPending == false && step(36, receipt: passed, game: .regular) == .game,
              "keep an external session running without claiming focus")
    session = SWTORSessionState()
    try check(step(1, official: true) == .official && step(2) == .keep && step(3, official: true) == .official &&
              session.handoff != nil && !session.finishOnShow && step(4) == .keep,
              "showing the official launcher preserves the handoff")
    for failure in [nil, passed] as [Handoff.Receipt?] {
      session = SWTORSessionState()
      try check(step(1, official: true) == .official && step(2) == .keep &&
                step(failure == nil ? 22 : 3, receipt: failure) == nil && session.handoff == nil,
                "release an external session on close or dead Wine")
    }
    session = SWTORSessionState()
    try check(step(1, official: true) == .official && step(2) == .keep &&
              step(3, receipt: .failed("DXVK_CONFIG")) == .failed("DXVK_CONFIG") && session.handoff == nil,
              "preserve failure reason on failed verification")
    session = SWTORSessionState(handoff: Handoff(now: now))
    try check(step(1, official: true) == .keep &&
              step(2, official: true, receipt: .failed("components")) == .failed("components") && session.handoff == nil,
              "failed receipt stays distinct from lingering official launcher")
    session = SWTORSessionState(handoff: Handoff(now: now))
    try check(step(1) == .keep && step(21, game: .accessory) == .game && session.handoff == nil,
              "hand an accessory game directly to Running when the grace period expires")
    let engine = "/engine-arm64/bin/wine"
    for name in ["swtor.exe", "C:\\game\\swtor_RC2.exe"] {
      try check(SWTORSessionMonitor.isGame(bundleID: nil, executable: engine, argument: name),
                "identify the game before Wine sets its bundle ID")
    }
    try check(!SWTORSessionMonitor.isGame(bundleID: nil, executable: engine, argument: "other.exe") &&
              !SWTORSessionMonitor.isGame(bundleID: nil, executable: engine + "server", argument: "swtor.exe") &&
              !SWTORSessionMonitor.isGame(bundleID: nil, executable: "/bin/other", argument: "swtor.exe"),
              "ignore other Wine clients and unrelated executables")
    let prefix = directory.appendingPathComponent("prefix-arm64")
    let prewarmPrefix = directory.appendingPathComponent("prefix-prewarm-arm64")
    let alias = directory.appendingPathComponent("alias")
    try FileManager.default.createDirectory(at: prefix, withIntermediateDirectories: false)
    try FileManager.default.createDirectory(at: prewarmPrefix, withIntermediateDirectories: false)
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: prefix)

    let engineWine = "/Users/test/Library/Application Support/SWTOR on Mac/engine-arm64/wine.app/Contents/SharedSupport/wine/bin/wine"
    let prewarmBuf = makeProcArgs2(
      execPath: engineWine,
      args: [
        engineWine,
        "/Users/test/Library/Application Support/SWTOR on Mac/engine-arm64/d9mt/d9mt-prewarm.exe",
        "--progress",
        "--input", "/Users/test/swtor/retailclient/shaders/shaders.bin",
        "--input", "/Users/test/swtor/retailclient/swtor.exe",
      ],
      env: ["HOME=/Users/test", "WINEPREFIX=\(prewarmPrefix.path)"]
    )
    let prewarmProc = SWTORSessionMonitor.parseProcArgs2(prewarmBuf)
    try check(prewarmProc?.name?.hasSuffix("/d9mt-prewarm.exe") == true &&
              prewarmProc?.prefix == prewarmPrefix.path &&
              !SWTORSessionMonitor.isSwtorExe(prewarmProc?.name ?? "") &&
              !SWTORSessionMonitor.isGame(bundleID: nil, executable: engineWine, argument: prewarmProc?.name),
              "d9mt-prewarm.exe with --input swtor.exe is never parsed as the game")

    let rewrittenPrewarmBuf = makeProcArgs2(
      execPath: engineWine,
      args: [
        "Z:\\Users\\test\\engine-arm64\\d9mt\\d9mt-prewarm.exe",
        "--progress",
        "--input", "/Users/test/swtor/retailclient/shaders/shaders.bin",
        "--input", "/Users/test/swtor/retailclient/swtor.exe",
      ],
      env: ["WINEPREFIX=\(prewarmPrefix.path)"]
    )
    let rewrittenPrewarm = SWTORSessionMonitor.parseProcArgs2(rewrittenPrewarmBuf)
    try check(rewrittenPrewarm?.name == "Z:\\Users\\test\\engine-arm64\\d9mt\\d9mt-prewarm.exe" &&
              !SWTORSessionMonitor.isGame(bundleID: nil, executable: engineWine, argument: rewrittenPrewarm?.name),
              "rewritten argv[0] d9mt-prewarm.exe ignores trailing --input swtor.exe")

    let flagArgBuf = makeProcArgs2(
      execPath: engineWine,
      args: [engineWine, "--input", "/Users/test/swtor/retailclient/swtor.exe"],
      env: ["WINEPREFIX=\(prefix.path)"]
    )
    try check(SWTORSessionMonitor.parseProcArgs2(flagArgBuf)?.name == nil,
              "wine option flag before swtor.exe does not match as guest executable")

    let startDirTrapBuf = makeProcArgs2(
      execPath: engineWine,
      args: [engineWine, "start", "/d", "/Users/test/swtor.exe", "/unix", "/Users/test/d9mt-prewarm.exe"],
      env: ["WINEPREFIX=\(prefix.path)"]
    )
    try check(SWTORSessionMonitor.parseProcArgs2(startDirTrapBuf)?.name == "/Users/test/d9mt-prewarm.exe",
              "start /d directory value does not match as guest executable")

    let realSwtorBuf = makeProcArgs2(
      execPath: engineWine,
      args: [engineWine, "/Users/test/swtor/retailclient/swtor.exe", "-set", "username"],
      env: ["WINEPREFIX=\(prefix.path)"]
    )
    let startUnixSwtorBuf = makeProcArgs2(
      execPath: engineWine,
      args: [engineWine, "start", "/unix", "/Users/test/swtor/retailclient/swtor.exe"],
      env: ["WINEPREFIX=\(alias.path)"]
    )
    let startExecRC2Buf = makeProcArgs2(
      execPath: engineWine,
      args: [engineWine, "start.exe", "/wait", "/exec", "C:\\game\\swtor_RC2.exe"],
      env: ["WINEPREFIX=\(prefix.path)"]
    )
    let wrongPrefixSwtorBuf = makeProcArgs2(
      execPath: engineWine,
      args: [engineWine, "/Users/test/swtor/retailclient/swtor.exe"],
      env: ["WINEPREFIX=\(prewarmPrefix.path)"]
    )
    let noPrefixSwtorBuf = makeProcArgs2(
      execPath: engineWine,
      args: [engineWine, "/Users/test/swtor/retailclient/swtor.exe"],
      env: ["HOME=/Users/test"]
    )
    try check(SWTORSessionMonitor.parseProcArgs2(startUnixSwtorBuf)?.name == "/Users/test/swtor/retailclient/swtor.exe" &&
              SWTORSessionMonitor.parseProcArgs2(startExecRC2Buf)?.name == "C:\\game\\swtor_RC2.exe",
              "wine start /unix and start.exe /exec resolve swtor.exe and swtor_RC2.exe")

    let missingReceipt = directory.appendingPathComponent("missing-receipt.txt")
    func scan(
      _ candidates: [SWTORSessionMonitor.AppCandidate],
      procByPID: [pid_t: SWTORSessionMonitor.ProcInfo]
    ) -> SWTORSessionMonitor.ScanResult {
      SWTORSessionMonitor.inspectProcesses(
        candidates: candidates,
        expectedPrefix: prefix,
        receiptURL: missingReceipt,
        receiptSince: nil,
        minFailureDate: nil,
        isAlive: { _ in true },
        readProcInfo: { procByPID[$0] }
      )
    }
    let prewarmCandidate = SWTORSessionMonitor.AppCandidate(
      pid: 310, bundleID: nil, executablePath: engineWine, bundleName: nil, isRegular: true, isKnownOfficial: false
    )
    let officialCandidate = SWTORSessionMonitor.AppCandidate(
      pid: 311, bundleID: "com.bioware.starwars-theoldrepubliclauncher", executablePath: "/Applications/Star Wars - The Old Republic.app/Contents/MacOS/Star Wars - The Old Republic Launcher",
      bundleName: "Star Wars - The Old Republic.app", isRegular: true, isKnownOfficial: true
    )
    let prewarmOnlyScan = scan([prewarmCandidate, officialCandidate], procByPID: [310: prewarmProc!])
    try check(prewarmOnlyScan.gamePID == nil && prewarmOnlyScan.gamePrefix == nil && prewarmOnlyScan.officialPID == 311,
              "inspectProcesses rejects d9mt-prewarm.exe without hiding the official launcher")

    let wrongPrefixCandidate = SWTORSessionMonitor.AppCandidate(
      pid: 312, bundleID: nil, executablePath: engineWine, bundleName: nil, isRegular: true, isKnownOfficial: false
    )
    try check(scan([wrongPrefixCandidate], procByPID: [312: SWTORSessionMonitor.parseProcArgs2(wrongPrefixSwtorBuf)!]).gamePID == nil &&
              scan([wrongPrefixCandidate], procByPID: [312: SWTORSessionMonitor.parseProcArgs2(noPrefixSwtorBuf)!]).gamePID == nil,
              "inspectProcesses rejects swtor.exe on non-matching or missing WINEPREFIX")

    let preloaderPrewarmBuf = makeProcArgs2(
      execPath: "/Users/test/Library/Application Support/SWTOR on Mac/engine-arm64/wine.app/Contents/SharedSupport/wine/bin/wine64-preloader",
      args: [
        "wine64-preloader",
        engineWine,
        "/Users/test/Library/Application Support/SWTOR on Mac/engine-arm64/d9mt/d9mt-prewarm.exe",
        "--progress",
        "--input", "/Users/test/swtor/retailclient/shaders/shaders.bin",
        "--input", "/Users/test/swtor/retailclient/swtor.exe",
      ],
      env: ["HOME=/Users/test", "WINEPREFIX=\(prewarmPrefix.path)"]
    )
    let preloaderPrewarmProc = SWTORSessionMonitor.parseProcArgs2(preloaderPrewarmBuf)
    try check(preloaderPrewarmProc?.name?.hasSuffix("/d9mt-prewarm.exe") == true &&
              preloaderPrewarmProc?.prefix == prewarmPrefix.path &&
              !SWTORSessionMonitor.isGame(bundleID: nil, executable: engineWine + "64-preloader", argument: preloaderPrewarmProc?.name),
              "wine64-preloader running d9mt-prewarm.exe --input swtor.exe is rejected")

    let startDirSlashRC2Buf = makeProcArgs2(
      execPath: engineWine,
      args: [engineWine, "start", "/d", "/Users/test/workdir", "/unix", "/Users/test/swtor/retailclient/swtor_RC2.exe"],
      env: ["WINEPREFIX=\(prefix.path)"]
    )
    let startDirWrongPrefixRC2Buf = makeProcArgs2(
      execPath: engineWine,
      args: [engineWine, "start", "/d", "/Users/test/workdir", "/unix", "/Users/test/swtor/retailclient/swtor_RC2.exe"],
      env: ["WINEPREFIX=\(prewarmPrefix.path)"]
    )
    let startBackgroundTrapBuf = makeProcArgs2(
      execPath: engineWine,
      args: [engineWine, "start", "/b", "/d", "C:\\Program Files\\swtor.exe", "C:\\game\\d9mt-prewarm.exe", "--input", "swtor.exe"],
      env: ["WINEPREFIX=\(prefix.path)"]
    )
    try check(SWTORSessionMonitor.parseProcArgs2(startDirSlashRC2Buf)?.name == "/Users/test/swtor/retailclient/swtor_RC2.exe" &&
              SWTORSessionMonitor.parseProcArgs2(startBackgroundTrapBuf)?.name == "C:\\game\\d9mt-prewarm.exe" &&
              !SWTORSessionMonitor.isGame(bundleID: nil, executable: engineWine,
                                          argument: SWTORSessionMonitor.parseProcArgs2(startBackgroundTrapBuf)?.name),
              "start /d + /unix resolves swtor_RC2.exe while rejecting /d trap directory named swtor.exe")

    for malformed in [[UInt8](), [1, 0, 0, 0], [0xff, 0xff, 0xff, 0xff, 0x2f, 0, 0x61, 0], [99, 0, 0, 0, 0x2f, 0, 0x61, 0]] {
      try check(SWTORSessionMonitor.parseProcArgs2(malformed) == nil, "malformed KERN_PROCARGS2 buffer returns nil")
    }

    let realGameCandidate = SWTORSessionMonitor.AppCandidate(
      pid: 313, bundleID: nil, executablePath: engineWine, bundleName: nil, isRegular: true, isKnownOfficial: false
    )
    for buf in [realSwtorBuf, startUnixSwtorBuf, startExecRC2Buf, startDirSlashRC2Buf] {
      let info = SWTORSessionMonitor.parseProcArgs2(buf)!
      let result = scan([prewarmCandidate, realGameCandidate], procByPID: [310: prewarmProc!, 313: info])
      try check(result.gamePID == 313 && result.gamePrefix == info.prefix,
                "inspectProcesses matches real swtor.exe and swtor_RC2.exe in prefix-arm64")
    }
    try check(scan([realGameCandidate], procByPID: [313: SWTORSessionMonitor.parseProcArgs2(startDirWrongPrefixRC2Buf)!]).gamePID == nil &&
              scan([realGameCandidate], procByPID: [313: preloaderPrewarmProc!]).gamePID == nil,
              "inspectProcesses rejects start /d /unix swtor_RC2.exe in wrong prefix and preloader prewarm")

    let knownBundleCandidate = SWTORSessionMonitor.AppCandidate(
      pid: 314, bundleID: "cz.jandrly.swtoronmac.swtor", executablePath: engineWine, bundleName: nil,
      isRegular: true, isKnownOfficial: false
    )
    let directExeCandidate = SWTORSessionMonitor.AppCandidate(
      pid: 315, bundleID: nil, executablePath: "/Users/test/swtor/retailclient/swtor_RC2.exe", bundleName: nil,
      isRegular: true, isKnownOfficial: false
    )
    try check(scan([knownBundleCandidate], procByPID: [:]).gamePID == 314 &&
              scan([knownBundleCandidate], procByPID: [314: SWTORSessionMonitor.parseProcArgs2(realSwtorBuf)!]).gamePID == 314 &&
              scan([knownBundleCandidate], procByPID: [314: prewarmProc!]).gamePID == nil &&
              scan([directExeCandidate], procByPID: [:]).gamePID == 315 &&
              scan([directExeCandidate], procByPID: [315: SWTORSessionMonitor.parseProcArgs2(wrongPrefixSwtorBuf)!]).gamePID == nil,
              "known-game bundles and direct swtor exe keep working while still rejecting foreign prefixes")
    func yieldFocus(_ owner: Handoff.Owner, active: Bool = true, regular: Bool = true, path: String? = nil) -> Bool {
      launch.takeFocus(pid: 91, regularGame: regular, prefix: path, expected: prefix, owner: owner, active: active)
    }
    launch = Handoff(now: now)
    launch.requested(pid: 91, prefix: alias.path, expected: prefix)
    try check(!yieldFocus(.official) && !yieldFocus(.launcher, active: false) && !yieldFocus(.launcher, regular: false) &&
              yieldFocus(.launcher) && !yieldFocus(.launcher), "wait for active launcher and regular game, yield once")
    launch = Handoff(now: now)
    try check(!yieldFocus(.launcher) && !yieldFocus(.launcher, path: directory.path), "no missing or foreign prefix")
    launch.requested(pid: 90, prefix: prefix.path, expected: prefix)
    try check(!yieldFocus(.launcher), "do not borrow a different PID's prefix")
    launch.requested(pid: 91, prefix: directory.path, expected: prefix)
    try check(!yieldFocus(.launcher, path: prefix.path), "reject conflicting notification")
    launch.requested(pid: 91, prefix: prefix.path, expected: prefix)
    try check(yieldFocus(.launcher), "workspace discovery before Wine notification")
    launch = Handoff(now: now)
    try check(yieldFocus(.launcher, path: prefix.path), "prefix from process without notification")
    for owner in [Handoff.Owner.game, .other] {
      launch = Handoff(now: now)
      launch.activated(owner)
      launch.requested(pid: 91, prefix: prefix.path, expected: prefix)
      try check(!yieldFocus(.launcher), "no focus bounce after game activation or switching away")
    }

    let shaderModel = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
    shaderModel.refresh()
    await shaderModel.job?.value
    try """
    echo '@protocol 1'
    echo '@step shaders active Optimizing shaders...'
    echo '@progress 0.5 Optimizing shaders (1/2)'
    for ((i=0; i<250; i++)); do
      if [ -f "$SWTOR_PREWARM_SKIP" ]; then
        echo '@step shaders done Continuing to Play'
        echo '@ready broadsword-mac /tmp/App.app'
        echo '@done'
        exit 0
      fi
      sleep 0.02
    done
    exit 1
    """.write(to: script, atomically: true, encoding: .utf8)
    shaderModel.play()
    for _ in 0..<200 where shaderModel.snapshot.stage.progress?.fraction != 0.5 {
      try await Task.sleep(for: .milliseconds(20))
    }
    guard shaderModel.snapshot.stage.progress?.detail == "Optimizing shaders (1/2)",
          case .button("Skip", _, _, true, let skip) = shaderModel.snapshot.actions.primary.kind else {
      throw SWTORFailure("Missing shader progress or Skip")
    }
    skip()
    try check(title(shaderModel).isEmpty && shaderModel.snapshot.stage.progress?.fraction == 0.5,
              "Skip disappears while shader preparation drains")
    await shaderModel.job?.value
    try check(shaderModel.snapshot.stage.bodyText == "Cannot launch outside the official app." &&
              shaderModel.snapshot.stage.progress == nil && title(shaderModel) == "Try Again",
              "Skip reaches the normal launch guard and leaves shader progress")
    let log = directory.appendingPathComponent("backend/calls")
    func calls() throws -> [String] {
      try String(contentsOf: log, encoding: .utf8).components(separatedBy: .newlines).filter { !$0.isEmpty }
    }
    try """
    cd "${0%/*}" || exit 1
    echo '@protocol 1'
    echo "$*" >>calls
    case "$1" in
      status) echo '@kv generation arm64'; echo '@kv official_app /Applications/App.app' ;;
      settings-get)
        [ ! -f unreadable ] || exit 1
        echo '@kv renderer dx9'
        echo '@kv vsync 0'
        echo '@kv fps_limit 0' ;;
      settings-set)
        case "$2 $3" in
          'fps_limit 120') echo '@error Write failed' ;;
          'fps_limit 60') touch unreadable; echo '@error Save failed' ;;
        esac ;;
      prepare-play) echo '@error Target exited' ;;
      *) exit 1 ;;
    esac
    echo '@done'
    """.write(to: script, atomically: true, encoding: .utf8)

    func hasVSync() -> Bool {
      model.snapshot.settings.tabs[0].sections[0].rows.contains { $0.id == "vsync" }
    }
    func vsyncRow() -> LauncherSettingsRow? {
      model.snapshot.settings.tabs[0].sections[0].rows.first { $0.id == "vsync" }
    }
    func metalFX() -> LauncherSettingsRow? {
      model.snapshot.settings.tabs[0].sections[0].rows.first { $0.id == "metalfx" }
    }
    guard case .menu(let modes, "off", true, let chooseMode) = metalFX()?.kind else {
      throw SWTORFailure("Missing MetalFX menu")
    }
    try check(hasVSync() && vsyncRow()?.subtitle == "Reduces screen tearing and overrides the in-game setting." &&
              modes.map { $0.id } == ["off", "quality", "balanced", "performance"],
              "DX9 offers VSync with DX9 subtitle and all MetalFX modes")
    chooseMode("performance")
    model.set("renderer", "dx12")
    guard let dx12VSync = vsyncRow(),
          case .toggle(true, true, let toggleDX12VSync) = dx12VSync.kind else {
      throw SWTORFailure("Missing enabled VSync toggle under DX12")
    }
    try check(hasVSync() &&
              dx12VSync.subtitle == "Caps the game at your display’s limit when Frame Rate Limit is Off." &&
              metalFX() == nil && model.values["vsync"] == "1" && model.values["metalfx"] == "performance",
              "DX12 shows VSync with DX12 subtitle while hiding and preserving MetalFX")
    toggleDX12VSync(false)
    try check(model.values["vsync"] == "0", "DX12 VSync toggle updates value")
    toggleDX12VSync(true)
    model.set("renderer", "dx9")
    guard case .menu(_, "performance", true, _) = metalFX()?.kind else {
      throw SWTORFailure("DX9 lost the MetalFX selection")
    }
    model.set("vsync", "0")
    model.refresh()
    try check(model.canConfigure && model.job == nil && model.refreshTask == nil && hasVSync() &&
              model.values["vsync"] == "0" && title(model) == "Play", "optimistic edits stay interactive")
    var resumed = 0
    try check(model.updater.postpone { resumed += 1 }, "Sparkle deferred")
    model.play()
    await model.job?.value
    try check(try calls() == ["settings-set metalfx performance", "settings-set vsync 0", "prepare-play"],
              "Play follows coalesced ordered saves")
    try check(model.values["renderer"] == "dx9" && model.values["vsync"] == "0" && resumed == 1 &&
              !model.shouldPostponeRelaunch, "latest edits and one idle resume")
    model.snapshot.modal?.onDismiss()

    model.set("fps_limit", "120")
    guard let save = model.saveTask else { throw SWTORFailure("Missing pending save") }
    try check(!(await model.canTerminate(after: save)) && model.snapshot.modal?.body == .message("Write failed"),
              "a failed save cancels Quit and keeps the error visible")
    model.snapshot.modal?.onDismiss()

    model.set("fps_limit", "120")
    model.set("retina", "1")
    model.play()
    await model.job?.value
    try check(try calls().suffix(3) == ["settings-set fps_limit 120", "settings-get", "settings-set retina 1"],
              "failed save rereads once, drains remaining edits and cancels Play")
    try check(model.snapshot.modal?.body == .message("Write failed") && model.values["fps_limit"] == "0" &&
              model.values["retina"] == "1" && model.values["vsync"] == "0", "save recovery")
    model.snapshot.modal?.onDismiss()

    model.set("vsync", "1")
    model.set("fps_limit", "60")
    model.change("reset-prefix", label: "Reset", confirmation: "Reset?")
    model.snapshot.modal?.primaryAction.action()
    await model.job?.value
    try check(try calls().suffix(3) == ["settings-set vsync 1", "settings-set fps_limit 60", "settings-get"],
              "failed save cancels confirmed change")
    try check(model.values["vsync"] == "1" && model.values["fps_limit"] == "0" &&
              model.snapshot.modal?.body == .message("Save failed"), "failed reread keeps acknowledged edit")
    model.snapshot.modal?.onDismiss()
    try FileManager.default.removeItem(at: directory.appendingPathComponent("backend/unreadable"))

    model.refresh()
    try check(model.refreshTask != nil && model.job == nil && model.canConfigure && title(model) == "Play" &&
              model.shouldPostponeRelaunch && model.updater.shouldPostponeRelaunch,
              "quiet reactivation postpones relaunch while refresh is active")
    model.set("renderer", "dx12")
    resumed = 0
    try check(model.updater.postpone(version: "0.4.0") { resumed += 1 }, "session handoff deferred")
    try check(model.waitingVersion == "0.4.0", "waitingVersion publishes immediately without clock ticks")
    model.sessionChanged(.init(elapsedText: "00:00:01"))
    _ = await model.saveTask?.value
    await model.refreshTask?.value
    model.set("renderer", "dx9")
    try check(model.job == nil && model.values["renderer"] == "dx12" && !model.canConfigure &&
              model.snapshot.stage.status.label == "Restart pending" && title(model) == "Show Game" &&
              model.updater.shouldPostponeRelaunch && resumed == 0, "active session")
    let callsBeforeShowGame = try calls()
    model.play()
    try check(model.job == nil, "Play is ignored during an active session")
    model.showGame()
    try check(model.job == nil && model.snapshot.modal?.title == "Game closed" &&
              model.snapshot.stage.session == nil, "Show Game on stale target never starts a launch job")
    model.snapshot.modal?.onDismiss()
    await model.refreshTask?.value
    let callsAfterShowGame = try calls()
    let addedCalls = Array(callsAfterShowGame.dropFirst(callsBeforeShowGame.count))
    try check(!addedCalls.contains("prepare-play"), "Show Game stale target calls prepare-play 0 times")
    try check(title(model) == "Play" && !model.updater.shouldPostponeRelaunch && model.waitingVersion == nil && resumed == 1,
              "idle resumes once after Show Game rescan")

    func logPhase() -> LauncherRowActionPhase? {
      let rows = model.snapshot.settings.tabs.flatMap { $0.sections }.flatMap { $0.rows }
      guard let row = rows.first(where: { $0.id == "Collect Logs" }),
            case .action(_, let phase, _) = row.kind else { return nil }
      return phase
    }
    try "echo called \"$@\" >>\"${0%/*}/backend/calls\"; exit 1"
      .write(to: directory.appendingPathComponent("collect-logs.sh"), atomically: true, encoding: .utf8)
    model.collectLogs()
    model.collectLogs()
    try check(logPhase() == .busy && model.activeOperation == .collectingLogs &&
              model.snapshot.stage.status == .init(indicator: .spinner, label: "Collecting logs…", tone: .accent),
              "log collection starts in the drawer and surfaces a stage notice")
    await model.job?.value
    try check(logPhase() == .idle && model.activeOperation == nil &&
              model.snapshot.stage.status.label == "Ready" &&
              (try calls()).filter { $0 == "called" }.count == 1,
              "log collection runs once and resets stage notice after failure")
    try check(!model.includeRecipes, "recipe export starts off")
    model.collectLogs(optIn: true)
    await model.job?.value
    model.collectLogs()
    await model.job?.value
    let restored = SWTORLauncherModel(resources: directory, version: "27", preferences: preferences)
    try check(restored.includeRecipes && (try calls()).suffix(2) == Array(repeating: "called --include-recipes", count: 2),
              "remember recipe consent for later exports")
    func recipeToggle(_ launcher: SWTORLauncherModel) throws -> @MainActor (Bool) -> Void {
      let sections = launcher.snapshot.settings.tabs.flatMap { $0.sections }
      guard let rows = sections.first(where: { $0.id == "diagnostics" })?.rows,
            rows.prefix(2).map({ $0.id }) == ["debug_logging", "recipes"],
            case .toggle(_, true, let change) = rows[1].kind else { throw SWTORFailure("Missing recipe toggle") }
      return change
    }
    try check(!SWTORLauncherModel(resources: directory, debugFlows: true, preferences: preferences).includeRecipes,
              "debug does not load saved consent")
    try recipeToggle(model)(false)
    model.collectLogs()
    await model.job?.value
    try check(try calls().last == "called", "revoking consent excludes recipes")

    let beforeDebug = try calls()
    let debugPrefs = makeIsolatedDefaults()
    let demo = SWTORLauncherModel(resources: directory, debugFlows: true, preferences: debugPrefs)
    try recipeToggle(demo)(true)
    try check(demo.includeRecipes && !SWTORLauncherModel(resources: directory, preferences: debugPrefs).includeRecipes,
              "debug consent never saves")
    try recipeToggle(demo)(false)
    guard let flows = demo.debug else { throw SWTORFailure("Missing Debug Flows") }
    demo.start()
    demo.refresh()
    func press(_ expected: String) throws {
      guard case .button(let label, _, _, true, let action) = demo.snapshot.actions.primary.kind,
            label == expected else { throw SWTORFailure("Expected " + expected + " in " + flows.screen.rawValue) }
      action()
    }
    func advance(to screen: SWTORPreview) throws {
      for _ in 0..<120 {
        if flows.screen == screen { return }
        flows.advance(on: demo)
      }
      throw SWTORFailure("Debug flow stopped at " + flows.screen.rawValue + " before " + screen.rawValue)
    }

    for screen in SWTORPreview.allCases {
      flows.show(screen, animated: false, on: demo)
      let snapshot = demo.snapshot
      try check(!flows.active && !snapshot.stage.status.label.isEmpty && snapshot.releases.state != .idle,
                "offline jump to " + screen.entry.title)
    }
    demo.runDebugFlow(.install)
    flows.advance(on: demo)
    try check((demo.snapshot.stage.progress?.fraction ?? 0) > 0, "install progress")
    try press("Cancel")
    flows.advance(on: demo)
    try check(flows.screen == .install && !flows.active, "cancel stops the installer")
    flows.failNext = true
    try press("Install")
    try advance(to: .installError)
    try check(!flows.failNext, "one-shot failure")
    try press("Try Again")
    try advance(to: .ready)
    demo.set("renderer", "dx12")
    demo.set("cursor_size", "2")
    demo.setDebugRenderer("dx9")
    try press("Play")
    try advance(to: .shaders)
    try check(demo.snapshot.stage.progress?.detail == "Optimizing shaders (0/1155)", "shader count starts at zero")
    flows.advance(on: demo)
    try press("Skip")
    try check(flows.screen == .running && demo.snapshot.stage.session != nil, "Skip starts simulated session")
    try press("Exit Game")
    try check(demo.canConfigure && demo.values["cursor_size"] == "2", "settings survive simulated play")
    demo.runDebugFlow(.play)
    try advance(to: .shaders)
    for _ in 0..<100 where demo.snapshot.stage.progress?.fraction != 1 { flows.advance(on: demo) }
    try check(demo.snapshot.stage.progress?.detail == "Optimizing shaders (1155/1155)", "last shader")
    try advance(to: .running)
    demo.runDebugFlow(.repair)
    try advance(to: .repair)
    try advance(to: .fixed)
    try advance(to: .ready)

    demo.checkForUpdates()
    try check(flows.screen == .check, "fake update check")
    try advance(to: .offer)
    demo.snapshot.actions.secondary?.action()
    flows.advance(on: demo)
    try check(flows.screen == .update && (demo.snapshot.stage.progress?.fraction ?? 0) > 0, "download update")
    try advance(to: .restart)
    try press("Restart Now")
    try check(flows.screen == .updated, "restart completes in memory")
    demo.runDebugFlow(.offline)
    try press("Try Again")
    try press("Cancel")
    demo.runDebugFlow(.current)
    try press("Done")

    demo.runDebugFlow(.logs)
    try check(demo.showLogOptions, "real options sheet")
    demo.collectLogs(optIn: true)
    try check(demo.collectingLogs && flows.recipes && !demo.showLogOptions, "simulated recipe consent")
    try advance(to: .maintenance)
    try check(demo.snapshot.modal?.title == "Logs collected", "log completion")
    for (flow, stage, end) in [(SWTORDebugFlow.reset, SWTORPreview.reset, SWTORPreview.ready),
                               (.uninstall, .remove, .install), (.rollback, .rollback, .legacy)] {
      demo.runDebugFlow(flow)
      try check(demo.snapshot.modal?.secondaryAction?.title == "Cancel", "debug confirmation")
      demo.snapshot.modal?.primaryAction.action()
      try check(flows.screen == stage, "confirmed debug action")
      try advance(to: end)
    }
    let desktop = CGRect(x: -1440, y: 30, width: 1440, height: 800)
    for left in [-1440, -1100] {
      let canvas = CGRect(x: left, y: 30, width: 1100, height: 700)
      guard let panel = SWTORDebugLayout.panelFrame(beside: canvas, in: desktop) else {
        throw SWTORFailure("Missing debug panel beside the launcher")
      }
      try check(desktop.contains(panel) && !canvas.intersects(panel), "debug panel stays beside the window")
    }
    try check(SWTORDebugLayout.panelFrame(beside: desktop, in: desktop) == nil, "menu fallback at full width")

    demo.runDebugFlow(.install)
    for _ in 0..<100 where demo.snapshot.stage.progress?.fraction == 0 {
      try await Task.sleep(for: .milliseconds(10))
    }
    try check((demo.snapshot.stage.progress?.fraction ?? 0) > 0, "automatic debug timer")
    flows.show(.minimumShaders, animated: false, on: demo)
    try await Task.sleep(for: .milliseconds(150))
    try check(demo.snapshot.stage.progress?.fraction == 0.5 && !flows.active, "instant jump stops the timer")
    try press("Skip")
    try press("Exit Game")
    try check(demo.job == nil && demo.refreshTask == nil && demo.saveTask == nil && (try calls()) == beforeDebug,
              "no real backend, settings or archive jobs in Debug Flows")

    model.set("renderer", "dx12")
    _ = await model.saveTask?.value
    func overlayRows() -> [String]? {
      model.snapshot.settings.tabs[0].sections.first { $0.id == "overlay" }?.rows.map { $0.id }
    }
    try check(overlayRows() == nil, "DX12 hides the overlay")
    let input = model.snapshot.settings.tabs[1].sections.flatMap { $0.rows }
    guard let cursor = input.first(where: { $0.id == "cursor_size" }),
          case .menu(let sizes, "1", true, let select) = cursor.kind else {
      throw SWTORFailure("Missing standard cursor size")
    }
    try check(sizes.map { $0.id } == ["1", "1.5", "2"], "cursor sizes")
    select("1.5")
    model.set("renderer", "dx9")
    _ = await model.saveTask?.value
    try check(model.values["cursor_size"] == "1.5" &&
              (try calls()).suffix(2) == ["settings-set cursor_size 1.5", "settings-set renderer dx9"],
              "switching renderers keeps the cursor size")
    try check(overlayRows() == ["overlay"], "DX9 starts with overlay controls collapsed")
    model.set("overlay", "1")
    model.setOverlayLine("fps", enabled: true)
    model.setOverlayLine("gpu", enabled: true)
    model.setOverlayLine("fps", enabled: false)
    model.setOverlayLine("gpu", enabled: false)
    try check(overlayRows()?.count == 4 && model.overlayLines == ["gpu"], "keep at least one overlay line")
    _ = await model.saveTask?.value
    try check(try calls().suffix(2) == ["settings-set overlay 1", "settings-set overlay_lines gpu"],
              "coalesced overlay edits")

    try """
    cd "${0%/*}" || exit 1
    echo '@protocol 1'
    case "$1" in
      settings-set) echo "@kv $2 $3" >>settings ;;
      settings-get) cat settings ;;
      status) echo '@kv generation arm64'; echo '@kv official_app /Applications/App.app' ;;
      repair) echo '@step hook done Restored' ;;
      *) exit 1 ;;
    esac
    echo '@done'
    """.write(to: script, atomically: true, encoding: .utf8)
    let saved = ["renderer": "dx12", "vsync": "0", "retina": "0", "metalfx": "quality",
                 "native_fullscreen": "0", "fps_limit": "120", "fps_limit_battery": "1",
                 "game_mode": "0", "metal_hud": "1", "physical_keyboard": "0", "mouse_look_speed": "2",
                 "cursor_size": "2", "debug_logging": "1", "overlay": "0", "overlay_lines": "fps,draws",
                 "overlay_position": "bottom-center", "overlay_x": "-4096", "overlay_y": "4096"]
    let writer = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
    try "@kv renderer dx9\n".write(to: directory.appendingPathComponent("backend/settings"), atomically: true, encoding: .utf8)
    writer.refresh()
    await writer.job?.value
    for (key, value) in saved { writer.set(key, value) }
    writer.change("repair", label: "Repairing")
    await writer.job?.value
    try check(writer.values == saved && writer.snapshot.stage.status.label == "Repair complete",
              "all settings survive repair and reload")

    let reloadCases: [(command: String, label: String, generation: String, legacy: String)] = [
      ("install", "Installing", "none", "0"),
      ("migrate", "Upgrading", "legacy", "1"),
      ("repair", "Repairing", "arm64", "0"),
      ("reset-prefix", "Reset Prefix", "arm64", "0"),
      ("rollback", "Roll back to 0.1.x", "arm64", "1"),
      ("uninstall", "Uninstall", "arm64", "0"),
    ]
    for item in reloadCases {
      let opLog = directory.appendingPathComponent("backend/op-\(item.command).log")
      try? FileManager.default.removeItem(at: opLog)
      try """
      echo '@protocol 1'
      case "$1" in
        status) echo '@kv generation \(item.generation)'; echo '@kv official_app /Applications/App.app'; echo '@kv legacy \(item.legacy)' ;;
        settings-get) echo '@kv renderer dx9'; echo '@kv vsync 1'; echo '@kv fps_limit 0' ;;
        *) exit 1 ;;
      esac
      echo '@done'
      """.write(to: script, atomically: true, encoding: .utf8)
      let opModel = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
      opModel.refresh()
      await opModel.job?.value
      try """
      echo '@protocol 1'
      echo "$1" >>"\(opLog.path)"
      test "$1" = "\(item.command)" || exit 1
      echo '@done'
      """.write(to: script, atomically: true, encoding: .utf8)
      opModel.change(item.command, label: item.label)
      await opModel.job?.value
      guard opModel.snapshot.stage.status.label == "Setup",
            opModel.snapshot.stage.header == .heading("Check installation"),
            opModel.snapshot.modal == nil,
            case .button("Check Again", _, _, true, let retry) = opModel.snapshot.actions.primary.kind else {
        throw SWTORFailure("Post-command reload failure did not route to Check Again for \(item.command)")
      }
      retry()
      try check(opModel.job != nil && opModel.snapshot.stage.status.label == "Checking installation",
                "Check Again gives immediate checking feedback for \(item.command)")
      await opModel.job?.value
      let recorded = try String(contentsOf: opLog, encoding: .utf8).split(whereSeparator: \.isNewline).map(String.init)
      try check(recorded.filter { $0 == item.command }.count == 1,
                "Check Again never re-runs \(item.command)")
    }

    try """
    echo '@protocol 1'
    case "$1" in
      status) echo '@kv generation arm64'; echo '@kv official_app /Applications/App.app'; echo '@kv legacy 1' ;;
      settings-get) echo '@error Invalid settings'; exit 1 ;;
      *) exit 1 ;;
    esac
    echo '@done'
    """.write(to: script, atomically: true, encoding: .utf8)
    let brokenSettingsModel = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
    brokenSettingsModel.refresh()
    await brokenSettingsModel.job?.value
    try check(brokenSettingsModel.canConfigure && brokenSettingsModel.snapshot.stage.status.label == "Settings unreadable" &&
              title(brokenSettingsModel) == "Check Again" &&
              brokenSettingsModel.snapshot.actions.secondary?.title == "Maintenance",
              "settings-get failure keeps arm64 status intact and Maintenance accessible")

    try """
    echo '@protocol 1'
    case "$1" in
      status) echo '@kv generation arm64'; echo '@kv official_app missing' ;;
      settings-get) echo '@kv renderer dx9' ;;
      *) exit 1 ;;
    esac
    echo '@done'
    """.write(to: script, atomically: true, encoding: .utf8)
    brokenSettingsModel.refresh(interactive: true)
    await brokenSettingsModel.job?.value
    try check(brokenSettingsModel.snapshot.stage.status.label == "Setup required" &&
              title(brokenSettingsModel) == "Get SWTOR" &&
              brokenSettingsModel.snapshot.actions.secondary?.title == "Check Again",
              "missing official app surfaces even when generation is arm64")
    brokenSettingsModel.snapshot.actions.secondary?.action()
    try check(brokenSettingsModel.job != nil && brokenSettingsModel.snapshot.stage.status.label == "Checking installation",
              "explicit Check Again on missing app shows immediate Checking installation")
    await brokenSettingsModel.job?.value

    for (extraKV, expectedStatus, expectedButton) in [
      ("echo '@kv engine_sync needs_repair'", "Engine update required", "Repair Engine"),
      ("echo '@kv engine_sync needs_sync'", "Ready", "Play"),
      ("echo '@kv hook_state missing'", "Hook missing", "Repair Engine"),
    ] {
      try """
      echo '@protocol 1'
      case "$1" in
        status) echo '@kv generation arm64'; echo '@kv official_app /Applications/App.app'; \(extraKV) ;;
        settings-get) echo '@kv renderer dx9' ;;
        *) exit 1 ;;
      esac
      echo '@done'
      """.write(to: script, atomically: true, encoding: .utf8)
      brokenSettingsModel.refresh(interactive: true)
      await brokenSettingsModel.job?.value
      try check(brokenSettingsModel.snapshot.stage.status.label == expectedStatus &&
                title(brokenSettingsModel) == expectedButton, "status key \(expectedStatus)")
    }

    try """
    echo '@protocol 1'
    case "$1" in
      status) echo '@kv generation arm64'; echo '@kv official_app /Applications/App.app' ;;
      settings-get) echo '@kv renderer dx9'; echo '@kv vsync 1' ;;
      *) exit 1 ;;
    esac
    echo '@done'
    """.write(to: script, atomically: true, encoding: .utf8)
    let quietModel = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
    quietModel.refresh()
    await quietModel.job?.value
    var quietTicks = 0
    let quietWatch = quietModel.objectWillChange.sink { _ in quietTicks += 1 }
    quietModel.refresh()
    await quietModel.refreshTask?.value
    quietWatch.cancel()
    try check(quietTicks == 0, "unchanged quiet refresh emits 0 objectWillChange notifications")

    try "echo '@protocol 1'; echo '@error Transient glitch'; exit 1\n".write(to: script, atomically: true, encoding: .utf8)
    quietModel.refresh()
    await quietModel.refreshTask?.value
    try check(title(quietModel) == "Play" && quietModel.canConfigure,
              "transient background refresh failure keeps last-known status intact")

    try """
    echo '@protocol 1'
    case "$1" in
      status) echo '@kv generation arm64'; echo '@kv official_app /Applications/App.app' ;;
      settings-get) echo '@error Transient settings timeout'; exit 1 ;;
      *) exit 1 ;;
    esac
    echo '@done'
    """.write(to: script, atomically: true, encoding: .utf8)
    quietModel.refresh()
    await quietModel.refreshTask?.value
    try check(title(quietModel) == "Play" && quietModel.canConfigure && quietModel.values["renderer"] == "dx9",
              "transient background settings-get failure keeps Ready and loaded values intact")

    try """
    echo '@protocol 1'
    sleep 0.12
    case "$1" in
      status) echo '@kv generation arm64'; echo '@kv official_app /Applications/App.app' ;;
      settings-get) echo '@kv renderer dx9'; echo '@kv vsync 1' ;;
      settings-set|repair) ;;
      *) exit 1 ;;
    esac
    echo '@done'
    """.write(to: script, atomically: true, encoding: .utf8)
    var refreshResumed = 0
    quietModel.refresh()
    try check(quietModel.updater.postpone(version: "0.4.1") { refreshResumed += 1 },
              "postpone relaunch during active quiet refresh")
    quietModel.set("vsync", "0")
    try check(refreshResumed == 0 && quietModel.updater.shouldPostponeRelaunch,
              "cancelling refresh for set does not release postponed relaunch early")
    _ = await quietModel.saveTask?.value
    try check(refreshResumed == 1, "postponed relaunch runs once after save finishes")

    refreshResumed = 0
    quietModel.refresh()
    try check(quietModel.updater.postpone(version: "0.4.1") { refreshResumed += 1 },
              "postpone relaunch during refresh before change")
    quietModel.change("repair", label: "Repairing")
    try check(refreshResumed == 0 && quietModel.updater.shouldPostponeRelaunch,
              "cancelling refresh for change does not release postponed relaunch early")
    await quietModel.job?.value
    try check(refreshResumed == 1, "postponed relaunch runs once after change finishes")

    refreshResumed = 0
    quietModel.refresh()
    try check(quietModel.updater.postpone(version: "0.4.1") { refreshResumed += 1 },
              "postpone relaunch during refresh before session")
    quietModel.sessionChanged(.init(elapsedText: "00:00:01"))
    try check(refreshResumed == 0 && quietModel.updater.shouldPostponeRelaunch,
              "cancelling refresh for sessionChanged does not release postponed relaunch early")
    quietModel.sessionChanged(nil)
    await quietModel.refreshTask?.value
    try check(refreshResumed == 1, "postponed relaunch runs once after session and rescan finish")

    try """
    echo '@protocol 1'
    sleep 0.15
    case "$1" in
      status) echo '@kv generation arm64'; echo '@kv official_app /Applications/App.app'; echo '@kv hook_state missing' ;;
      settings-get) echo '@kv renderer dx9' ;;
      *) exit 1 ;;
    esac
    echo '@done'
    """.write(to: script, atomically: true, encoding: .utf8)
    quietModel.refresh()
    let firstRefresh = quietModel.refreshTask
    firstRefresh?.cancel()
    quietModel.refresh()
    let secondRefresh = quietModel.refreshTask
    try check(secondRefresh != nil, "follow-up refresh is not dropped after cancelling an older refresh")
    await firstRefresh?.value
    await secondRefresh?.value
    try check(quietModel.snapshot.stage.status.label == "Hook missing" && quietModel.refreshTask == nil,
              "follow-up refresh completes and clears refreshTask cleanly")

    quietModel.terminating = true
    var terminatingResumed = 0
    try check(quietModel.shouldPostponeRelaunch && quietModel.updater.shouldPostponeRelaunch &&
              quietModel.updater.postpone(version: "0.4.2") { terminatingResumed += 1 } && terminatingResumed == 0,
              "terminating postpones Sparkle relaunch")
    quietModel.terminating = false
    try check(!quietModel.shouldPostponeRelaunch && !quietModel.updater.shouldPostponeRelaunch &&
              terminatingResumed == 1,
              "clearing terminating releases postponed Sparkle relaunch once")

    let allOps: [LauncherOperation] = [
      .checking, .starting, .installing, .upgrading, .repairing,
      .resettingPrefix, .rollingBack, .uninstalling, .collectingLogs,
    ]
    let cancellableOps = allOps.filter(\.canCancelOnQuit)
    try check(cancellableOps == [.checking, .collectingLogs],
              "only non-mutating checking and collectingLogs operations allow Cancel & Quit")
    try check(Set(allOps.map { $0.quitAlert.messageText }).count == allOps.count &&
              allOps.allSatisfy { !$0.quitAlert.messageText.isEmpty && !$0.quitAlert.informativeText.isEmpty &&
                $0.quitAlert.canCancel == $0.canCancelOnQuit },
              "every LauncherOperation defines distinct quit alert copy matching canCancelOnQuit")

    try "sleep 2\n".write(to: script, atomically: true, encoding: .utf8)
    quietModel.refresh(interactive: true)
    try check(quietModel.activeOperation == .checking, "interactive check exposes activeOperation")
    quietModel.job?.cancel()
    await quietModel.job?.value
    try check(quietModel.activeOperation == nil && quietModel.snapshot.modal == nil &&
              quietModel.snapshot.stage.status.label == "Hook missing",
              "cancelling a checking job leaves prior status intact without error modal")

    try """
    echo '@protocol 1'
    case "$1" in
      status) echo '@kv generation arm64'; echo '@kv official_app /Applications/App.app' ;;
      settings-get) echo '@kv renderer dx9'; echo '@kv fps_limit 0' ;;
      settings-set)
        if [ "$2" = fps_limit ] && [ "$3" = 120 ]; then
          sleep 0.2
          echo '@error Superseded write failed'
        fi ;;
      *) exit 1 ;;
    esac
    echo '@done'
    """.write(to: script, atomically: true, encoding: .utf8)
    let editModel = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
    editModel.refresh()
    await editModel.job?.value
    editModel.set("fps_limit", "120")
    try await Task.sleep(for: .milliseconds(25))
    editModel.set("fps_limit", "60")
    guard let editSave = editModel.saveTask else { throw SWTORFailure("Missing superseded save task") }
    try check(await editModel.canTerminate(after: editSave) && editModel.snapshot.modal == nil &&
              editModel.values["fps_limit"] == "60", "superseded edit error does not fail Quit")

    let animPrefs = makeIsolatedDefaults()
    let standardAnimBefore = UserDefaults.standard.object(forKey: "LauncherAnimations") as? Bool
    let animModel = SWTORLauncherModel(resources: directory, version: "27", preferences: animPrefs)
    try check(animModel.animations == true, "animations default on in clean preferences")
    func animationsToggle(_ launcher: SWTORLauncherModel) throws -> @MainActor (Bool) -> Void {
      let rows = launcher.snapshot.settings.tabs.flatMap(\.sections).flatMap(\.rows)
      guard let row = rows.first(where: { $0.id == "animations" }),
            case .toggle(_, true, let set) = row.kind else { throw SWTORFailure("Missing animations toggle") }
      return set
    }
    try animationsToggle(animModel)(false)
    try animationsToggle(animModel)(true)
    try animationsToggle(animModel)(false)
    let standardAnimAfter = UserDefaults.standard.object(forKey: "LauncherAnimations") as? Bool
    let animRestored = SWTORLauncherModel(resources: directory, version: "27", preferences: animPrefs)
    let animOther = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
    try check(!animRestored.animations && animOther.animations && standardAnimBefore == standardAnimAfter,
              "animations Settings toggle persists solely via injected preferences with zero UserDefaults.standard writes")

    let rcUpdater = SWTORUpdater(version: "1.0.0-rc.1", channel: "dev", defaults: makeIsolatedDefaults())
    let devUpdater = SWTORUpdater(version: "0.3.0-dev.1", channel: "dev", defaults: makeIsolatedDefaults())
    let relUpdater = SWTORUpdater(version: "1.0.0", channel: "release", defaults: makeIsolatedDefaults())
    try check(!rcUpdater.development && rcUpdater.releaseCandidate &&
              devUpdater.development && !devUpdater.releaseCandidate &&
              !relUpdater.development && !relUpdater.releaseCandidate,
              "RC builds participate in automatic checks while dev builds stay isolated")
    var offeredVersions = [String?]()
    rcUpdater.offer = { offeredVersions.append($0) }
    rcUpdater.handleShowingUpdate(true, version: "1.0.0")
    rcUpdater.handleShowingUpdate(false, version: "1.0.0")
    try check(offeredVersions == ["1.0.0"],
              "manual update check does not mutate stage behind Sparkle dialog")

    let pending = SWTORLauncherModel.preview(.later)
    try check(pending.snapshot.stage.status.label == "Restart pending" && title(pending) == "Show Game" &&
              pending.snapshot.actions.secondary == nil, "no second update offer while waiting")

    try check(SWTORMotion.elapsed(-1) == "00:00:00" && SWTORMotion.elapsed(5076) == "01:24:36" &&
              SWTORMotion.bars.count == 46, "session clock and waveform")
    for visible in [false, true] {
      for enabled in [false, true] {
        for reduced in [false, true] {
          try check(SWTORMotion.active(visible: visible, enabled: enabled, reduceMotion: reduced) ==
                    (visible && enabled && !reduced), "motion preferences and occlusion")
          for focused in [false, true] {
            try check(SWTORMotion.videoActive(visible: visible, focused: focused, enabled: enabled, reduceMotion: reduced) ==
                      (visible && focused && enabled && !reduced), "wallpaper playback requires focus and motion")
          }
        }
      }
    }
    let tabs = model.snapshot.settings.tabs.map(\.id)
    func offset(_ from: String, _ to: String, reduced: Bool = false) -> CGFloat {
      SWTORMotion.tabOffset(from: from, to: to, in: tabs,
                            moving: SWTORMotion.active(visible: true, enabled: true, reduceMotion: reduced))
    }
    let graphicsID = "settings-graphics", inputID = "settings-input", launcherID = "settings-launcher"
    try check(offset(graphicsID, inputID) == 1 && offset(inputID, graphicsID) == -1, "adjacent panes switch edges")
    try check(offset(launcherID, inputID) == -1 && offset(inputID, launcherID) == 1, "tab jumps travel one pane width")
    try check(offset(inputID, inputID) == 0 && offset("unknown", inputID) == 0 && offset(inputID, "unknown") == 0,
              "no slide for the same or unknown tab")
    try check(offset(graphicsID, launcherID, reduced: true) == 0, "Reduce Motion prevents tab travel")
    let maintenanceID = "settings-maintenance"
    try check(SWTORDrawer.tabStripOffset(selection: graphicsID, in: tabs, width: 512) == 0 &&
              SWTORDrawer.tabStripOffset(selection: inputID, in: tabs, width: 512) == -512 &&
              SWTORDrawer.tabStripOffset(selection: maintenanceID, in: tabs, width: 512) == -1024 &&
              SWTORDrawer.tabStripOffset(selection: launcherID, in: tabs, width: 512) == -1536 &&
              SWTORDrawer.tabStripOffset(selection: "unknown", in: tabs, width: 512) == 0 &&
              SWTORDrawer.tabStripOffset(selection: maintenanceID, in: tabs, width: 0) == 0,
              "tab strip offset places every Settings tab at its contiguous viewport slot")
    try check(SWTORDrawer.spinnerAnimating(active: true, moving: true, blocked: false, reducedMotion: false) &&
              !SWTORDrawer.spinnerAnimating(active: false, moving: true, blocked: false, reducedMotion: false) &&
              !SWTORDrawer.spinnerAnimating(active: true, moving: false, blocked: false, reducedMotion: false) &&
              !SWTORDrawer.spinnerAnimating(active: true, moving: true, blocked: true, reducedMotion: false) &&
              !SWTORDrawer.spinnerAnimating(active: true, moving: true, blocked: false, reducedMotion: true),
              "inactive, blocked, occluded, or reduced-motion tabs run zero spinner ticks")

    for preview in [SWTORPreview.resetAsk, .uninstallAsk, .rollbackAsk] {
      let dialog = SWTORLauncherModel.preview(preview)
      try check(dialog.snapshot.modal?.secondaryAction?.title == "Cancel", "destructive action requires confirmation")
      dialog.openSettings()
      _ = dialog.dismiss()
      try check(dialog.snapshot.modal == nil && dialog.job == nil && dialog.navigation.activeDrawer == .settings &&
                dialog.navigation.selectedSettingsTabID == SWTORPreview.maintenance.rawValue, "Escape cancels first")
      dialog.openSettings()
      try check(dialog.navigation.selectedSettingsTabID == SWTORPreview.graphics.rawValue, "Settings opens Graphics")
      try check(dialog.dismiss() == .topSettings && dialog.navigation.activeDrawer == nil, "restore Settings focus")
    }
    let dropdown = SWTORLauncherModel.preview(.input)
    dropdown.navigation.settingsMenuID = "cursor_size"
    try check(dropdown.dismiss() == nil && dropdown.navigation.settingsMenuID == nil &&
              dropdown.navigation.activeDrawer == .settings, "Escape closes only the open dropdown")
    try check(SWTORScrollThumb(viewport: 100, content: 100, offset: 0) == nil, "no thumb for fitting content")
    let middle = SWTORScrollThumb(viewport: 100, content: 200, offset: 50)
    try check(middle?.height == 50 && middle?.top == 25, "thumb tracks scroll fraction")
    let end = SWTORScrollThumb(viewport: 100, content: 1000, offset: 910)
    try check(end?.height == 24 && end?.top == 76, "minimum thumb stays inside the track on bounce")
    let legal = SWTORLauncherModel.preview(.license)
    try check(legal.dismiss() == .licenseRow("swtor") && legal.navigation.activeDrawer == .legal &&
              legal.dismiss() == .footerLegal, "return to notice, then footer")
    let resetDialog = SWTORLauncherModel.preview(.resetAsk)
    try check(resetDialog.snapshot.modal?.title == "Reset Game Environment?" &&
              resetDialog.snapshot.modal?.primaryAction.title == "Reset",
              "Reset confirmation dialog uses single-line Reset primary action")
    let resetStage = SWTORLauncherModel.preview(.reset)
    try check(resetStage.snapshot.stage.status.label == "Resetting game environment" &&
              resetStage.snapshot.stage.header == .heading("Resetting the game environment"),
              "Reset progress stage aligns with Reset Game Environment copy")
    let rollbackDialog = SWTORLauncherModel.preview(.rollbackAsk)
    try check(rollbackDialog.snapshot.modal?.body == .message("Restore the previous launcher hook and settings?"),
              "Rollback confirmation uses launcher hook terminology")
    let collectingPreview = SWTORLauncherModel.preview(.collecting)
    try check(collectingPreview.snapshot.stage.status == .init(indicator: .spinner, label: "Collecting logs…", tone: .accent),
              "collecting preview renders Collecting logs stage status")
    let runningPreview = SWTORLauncherModel.preview(.running)
    let running = SWTORLauncherModel.preview(.runningSettings)
    try check(runningPreview.sessionStart == nil && running.sessionStart == nil &&
              running.dismiss() == .topSettings && running.dismiss() == nil && title(running) == "Show Game" &&
              running.snapshot.stage.session?.elapsedText == "01:24:36", "Escape never ends a session")
    let clockBase = Date(timeIntervalSinceReferenceDate: 800_000_000.3)
    try check(SWTORStage.sessionElapsedText(fallback: "01:24:36", start: nil, at: clockBase) == "01:24:36" &&
              SWTORStage.sessionElapsedText(fallback: "00:00:00", start: clockBase, at: clockBase.addingTimeInterval(-2)) == "00:00:00" &&
              SWTORStage.sessionElapsedText(fallback: "00:00:00", start: clockBase, at: clockBase.addingTimeInterval(0.999)) == "00:00:00" &&
              SWTORStage.sessionElapsedText(fallback: "00:00:00", start: clockBase, at: clockBase.addingTimeInterval(0.9999999)) == "00:00:01" &&
              SWTORStage.sessionElapsedText(fallback: "00:00:00", start: clockBase, at: clockBase.addingTimeInterval(5076)) == "01:24:36",
              "leaf session clock falls back when sessionStart is nil and formats live intervals")
    try check(title(.preview(.blocked)) == "Repair Engine" && title(.preview(.broken)) == "Try Again" &&
              title(.preview(.installError)) == "Try Again", "stage recovery actions")

    for selector in ["standardUserDriverShouldHandleShowingScheduledUpdate:andInImmediateFocus:",
                     "standardUserDriverWillHandleShowingUpdate:forUpdate:state:",
                     "updater:shouldPostponeRelaunchForUpdate:untilInvokingBlock:"] {
      try check(model.updater.responds(to: NSSelectorFromString(selector)), selector)
    }
    let notices = LauncherLegalModel.swtor.notices
    try check(notices.count == 8 && notices.allSatisfy { $0.body.count > 200 }, "bundled license texts")

    let wallpapers = SWTORWallpaper.allCases
    try check(wallpapers.count == 8 && Set(wallpapers.map(\.rawValue)).count == 8 &&
              Set(wallpapers.map(\.resourceName)).count == 8, "eight distinct wallpapers")
    try check(SWTORWallpaper.resolved(nil) == .revan && SWTORWallpaper.resolved("invalid") == .revan &&
              SWTORWallpaper.revan.resourceName == LauncherProfile.swtor.artwork.backgroundResource, "default wallpaper")
    try check(SWTORWallpaper.heroCacheCountLimit == SWTORWallpaper.heroCacheLimit && SWTORWallpaper.heroCacheLimit == 2,
              "hero wallpaper cache limit stays bounded")

    let savedResources = Kit.resources
    let emptyResources = directory.appendingPathComponent("empty-resources")
    try FileManager.default.createDirectory(at: emptyResources, withIntermediateDirectories: true)
    defer { Kit.resources = savedResources }

    for wallpaper in wallpapers {
      try check(wallpaper.videoResourceName == "wallpaper-\(wallpaper.rawValue).mp4",
                "video for " + wallpaper.title)
      let focus = wallpaper.previewFocus
      try check(SWTORWallpaper.resolved(wallpaper.rawValue) == wallpaper &&
                (0...1).contains(focus.x) && (0...1).contains(focus.y), "wallpaper selection and crop: " + wallpaper.title)
      guard let hero = wallpaper.image, hero.isValid,
            let thumb = wallpaper.thumbnailImage, thumb.isValid else {
        throw SWTORFailure("Missing wallpaper image or thumbnail: " + wallpaper.title)
      }
      let thumbMax = max(thumb.size.width, thumb.size.height)
      let heroAspect = hero.size.width / hero.size.height
      let thumbAspect = thumb.size.width / thumb.size.height
      try check(thumbMax > 0 && thumbMax <= CGFloat(SWTORWallpaper.thumbnailMaxPixelSize) &&
                abs(heroAspect - thumbAspect) < 0.02,
                "downsampled thumbnail bounds and aspect ratio: " + wallpaper.title)
    }
    let retainedHeroes = wallpapers.filter { SWTORWallpaper.hasCachedHero(for: $0) }.count
    try check(retainedHeroes <= SWTORWallpaper.heroCacheLimit, "hero wallpaper cache evicts beyond limit")
    let revanFirst = SWTORWallpaper.revan.image
    let revanSecond = SWTORWallpaper.revan.image
    try check(revanFirst != nil && revanFirst === revanSecond, "hero wallpaper cache reuses hot entry")

    Kit.resources = emptyResources
    try check(SWTORWallpaper.nihilus.image == nil && SWTORWallpaper.nihilus.thumbnailImage == nil,
              "wallpaper caches are scoped by resources path")
    try check(Kit.art(SWTORWallpaper.nihilus.resourceName) == nil,
              "wallpaper loaders do not populate Kit.artCache")
    Kit.resources = savedResources

    for wallpaper in wallpapers {
      try check(Kit.art(wallpaper.resourceName)?.isValid == true, "bundled wallpaper: " + wallpaper.title)
    }

    let backdrop = SWTORWallpaperVideoView.VideoView()
    backdrop.start(url: SWTORWallpaper.revan.videoURL, model: demo, reduceMotion: false)
    guard let video = backdrop.layer?.sublayers?.compactMap({ $0 as? AVPlayerLayer }).first else {
      throw SWTORFailure("Missing wallpaper layer")
    }
    guard let player = video.player as? AVQueuePlayer else {
      throw SWTORFailure("Wallpaper player did not pre-warm while hidden")
    }
    try check(backdrop.hasActivePlayer && (video.isReadyForDisplay || video.opacity == 0) && player.rate == 0,
              "hidden window pre-warms wallpaper paused")
    backdrop.frame = NSRect(x: 0, y: 0, width: 800, height: 500)
    backdrop.layout()
    try check(video.frame == backdrop.bounds, "layout updates wallpaper layer frame")
    demo.windowVisible = true
    demo.windowFocused = false
    try check(video.player === player && backdrop.hasActivePlayer && player.rate == 0,
              "focus loss pauses the same player while visible")
    demo.windowFocused = true
    demo.windowVisible = false
    try check(video.player == nil && !backdrop.hasActivePlayer && player.items().isEmpty && video.opacity == 0,
              "occlusion tears down wallpaper player after presentation")
    demo.windowVisible = true
    guard let resumedPlayer = video.player as? AVQueuePlayer, resumedPlayer !== player else {
      throw SWTORFailure("Wallpaper player did not lazily re-prepare on reveal")
    }
    try check(backdrop.hasActivePlayer, "revealed window restores active wallpaper player")
    demo.sessionChanged(.init(elapsedText: "00:00:01"))
    try check(video.player == nil && !backdrop.hasActivePlayer && resumedPlayer.items().isEmpty && video.opacity == 0,
              "active session tears down wallpaper player")
    demo.sessionChanged(nil)
    guard let afterSessionPlayer = video.player as? AVQueuePlayer else {
      throw SWTORFailure("Wallpaper player did not re-prepare after session ended")
    }
    demo.animations = false
    try check(video.player == nil && !backdrop.hasActivePlayer && afterSessionPlayer.items().isEmpty && video.opacity == 0,
              "disabling animations tears down wallpaper player")
    demo.animations = true
    guard let afterAnimPlayer = video.player as? AVQueuePlayer else {
      throw SWTORFailure("Wallpaper player did not re-prepare when animations re-enabled")
    }
    SWTORWallpaperVideoView.dismantleNSView(backdrop, coordinator: ())
    demo.windowVisible = false
    demo.windowVisible = true
    try check(video.player == nil && !backdrop.hasActivePlayer && afterAnimPlayer.items().isEmpty,
              "removed wallpaper stays detached")

    let presentationModel = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
    presentationModel.animations = true
    presentationModel.windowVisible = false
    presentationModel.windowFocused = false
    let presentationBackdrop = SWTORWallpaperVideoView.VideoView()
    presentationBackdrop.start(url: SWTORWallpaper.revan.videoURL, model: presentationModel, reduceMotion: false)
    guard let presentationLayer = presentationBackdrop.layer?.sublayers?.compactMap({ $0 as? AVPlayerLayer }).first,
          let prewarmedPlayer = presentationLayer.player as? AVQueuePlayer else {
      throw SWTORFailure("Startup pre-warm player missing before presentation")
    }
    presentationModel.noteWindowPresented()
    presentationModel.windowFocused = true
    try check(presentationLayer.player === prewarmedPlayer,
              "focus callbacks during presentation keep pre-warmed player intact")
    presentationModel.windowVisible = true
    try check(presentationLayer.player === prewarmedPlayer && presentationBackdrop.hasActivePlayer,
              "first reveal keeps pre-warmed player without recreating it")
    presentationModel.windowVisible = false
    try check(presentationLayer.player == nil && !presentationBackdrop.hasActivePlayer && prewarmedPlayer.items().isEmpty,
              "hiding after presentation tears down pre-warmed player")
    SWTORWallpaperVideoView.dismantleNSView(presentationBackdrop, coordinator: ())

    presentationModel.windowVisible = true
    let deinitLayer: AVPlayerLayer
    let deinitPlayer: AVQueuePlayer
    (deinitLayer, deinitPlayer) = try autoreleasepool {
      let tempView = SWTORWallpaperVideoView.VideoView()
      tempView.start(url: SWTORWallpaper.revan.videoURL, model: presentationModel, reduceMotion: false)
      guard let layer = tempView.layer?.sublayers?.compactMap({ $0 as? AVPlayerLayer }).first,
            let player = layer.player as? AVQueuePlayer else {
        throw SWTORFailure("Missing deinit test player")
      }
      return (layer, player)
    }
    try check(deinitLayer.player == nil && deinitPlayer.items().isEmpty,
              "deinit tears down wallpaper player")

    let startupLog = directory.appendingPathComponent("backend/startup-calls")
    func startupCalls() throws -> [String] {
      guard FileManager.default.fileExists(atPath: startupLog.path) else { return [] }
      return try String(contentsOf: startupLog, encoding: .utf8).components(separatedBy: .newlines).filter { !$0.isEmpty }
    }
    try """
    cd "${0%/*}" || exit 1
    echo '@protocol 1'
    echo "$1" >>startup-calls
    case "$1" in
      status) echo '@kv generation arm64'; echo '@kv official_app /Applications/App.app' ;;
      settings-get) echo '@kv renderer dx9'; echo '@kv vsync 1'; echo '@kv fps_limit 0' ;;
      *) exit 1 ;;
    esac
    echo '@done'
    """.write(to: script, atomically: true, encoding: .utf8)

    try check(SWTORLauncherModel.startupPresentationCap <= .milliseconds(500), "startup cap stays at or below 500 ms")

    let activationModel = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
    activationModel.animations = true
    activationModel.refresh()
    activationModel.handleApplicationDidBecomeActive()
    await activationModel.waitForStartupReady(reduceMotion: true, timeout: .seconds(5))
    try check(activationModel.hasCompletedInitialLoad && title(activationModel) == "Play",
              "reduced motion startup waits for initial load without wallpaper")
    activationModel.noteWindowPresented()
    activationModel.handleApplicationDidBecomeActive()
    try check(activationModel.refreshTask == nil && (try startupCalls()).filter { $0 == "status" }.count == 1,
              "initial activation does not double-refresh")
    activationModel.handleApplicationDidResignActive()
    activationModel.handleApplicationDidBecomeActive()
    try check(activationModel.refreshTask != nil, "reactivation after resign triggers quiet refresh")
    await activationModel.refreshTask?.value
    try check((try startupCalls()).filter { $0 == "status" }.count == 2,
              "subsequent activation refreshes status once")

    let bothModel = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
    bothModel.animations = true
    bothModel.refresh()
    await bothModel.job?.value
    let bothStart = ContinuousClock.now
    var notified = false
    let wakeTask = Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(30))
      notified = true
      bothModel.noteWallpaperReady()
    }
    await bothModel.waitForStartupReady(reduceMotion: false, timeout: .seconds(5))
    await wakeTask.value
    try check(notified && ContinuousClock.now - bothStart < .seconds(1),
              "startup waits for and wakes when wallpaper reports ready")

    let stillModel = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
    stillModel.animations = false
    stillModel.refresh()
    let stillStart = ContinuousClock.now
    await stillModel.waitForStartupReady(reduceMotion: false, timeout: .seconds(5))
    try check(stillModel.hasCompletedInitialLoad && ContinuousClock.now - stillStart < .seconds(1),
              "animations-off startup skips waiting for wallpaper")

    let cappedModel = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
    try check(cappedModel.animations == true, "isolated UserDefaults prevents cross-test contamination")
    cappedModel.refresh()
    let capStart = ContinuousClock.now
    await cappedModel.waitForStartupReady(reduceMotion: false, timeout: .milliseconds(60))
    try check(ContinuousClock.now - capStart < .seconds(1), "startup presentation cap bounds missing wallpaper readiness")
    await cappedModel.job?.value

    let missingBackdrop = SWTORWallpaperVideoView.VideoView()
    let missingModel = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
    missingModel.animations = true
    missingModel.refresh()
    missingBackdrop.start(url: directory.appendingPathComponent("missing.mp4"), model: missingModel, reduceMotion: false)
    let missingStart = ContinuousClock.now
    await missingModel.waitForStartupReady(reduceMotion: false, timeout: .seconds(5))
    try check(ContinuousClock.now - missingStart < .seconds(1), "missing wallpaper asset does not stall startup")
    SWTORWallpaperVideoView.dismantleNSView(missingBackdrop, coordinator: ())

    try """
    echo '@protocol 1'
    sleep 0.35
    case "$1" in
      status) echo '@kv generation arm64'; echo '@kv official_app /Applications/App.app' ;;
      settings-get) echo '@kv renderer dx9'; echo '@kv vsync 1'; echo '@kv fps_limit 0' ;;
      *) exit 1 ;;
    esac
    echo '@done'
    """.write(to: script, atomically: true, encoding: .utf8)
    let slowModel = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
    slowModel.refresh()
    let slowStart = ContinuousClock.now
    await slowModel.waitForStartupReady(reduceMotion: true, timeout: .milliseconds(50))
    try check(ContinuousClock.now - slowStart < .milliseconds(250) && !slowModel.hasCompletedInitialLoad,
              "startup cap does not hang on a slow backend")
    await slowModel.job?.value
    try check(slowModel.hasCompletedInitialLoad && title(slowModel) == "Play",
              "slow backend completes cleanly after capped presentation")

    try check(Kit.registerFonts(), "bundled fonts register before offscreen window check")
    let chromeModel = SWTORLauncherModel(resources: directory, debugFlows: true, preferences: makeIsolatedDefaults())
    let chromeApp = SWTORApp(model: chromeModel, onTerminate: {}, onRevealWindow: {}, onRunningJobAlert: { _ in })
    let savedMainMenu = NSApp.mainMenu
    let savedWindowsMenu = NSApp.windowsMenu
    defer {
      NSApp.mainMenu = savedMainMenu
      NSApp.windowsMenu = savedWindowsMenu
    }
    let menus = chromeApp.makeMainMenu()
    NSApp.mainMenu = menus.main
    NSApp.windowsMenu = menus.windows
    guard let appSubmenu = NSApp.mainMenu?.items.first?.submenu,
          let editSubmenu = NSApp.mainMenu?.items.first(where: { $0.title == "Edit" })?.submenu,
          let windowSubmenu = NSApp.mainMenu?.items.first(where: { $0.title == "Window" })?.submenu else {
      throw SWTORFailure("Missing App, Edit, or Window menu in NSApp.mainMenu")
    }
    func hasMenuItem(_ menu: NSMenu, action: Selector, key: String,
                     modifiers: NSEvent.ModifierFlags? = nil) -> Bool {
      menu.items.contains { item in
        item.action == action && item.keyEquivalent == key &&
          (modifiers == nil || item.keyEquivalentModifierMask == modifiers)
      }
    }
    try check(hasMenuItem(appSubmenu, action: #selector(NSApplication.hide(_:)), key: "h", modifiers: [.command]) &&
              hasMenuItem(appSubmenu, action: #selector(NSApplication.hideOtherApplications(_:)), key: "h", modifiers: [.command, .option]) &&
              hasMenuItem(appSubmenu, action: #selector(NSApplication.unhideAllApplications(_:)), key: "") &&
              hasMenuItem(appSubmenu, action: #selector(NSApplication.terminate(_:)), key: "q", modifiers: [.command]),
              "App menu provides Hide, Hide Others, Show All, and Quit")
    try check(hasMenuItem(editSubmenu, action: Selector(("undo:")), key: "z") &&
              hasMenuItem(editSubmenu, action: #selector(NSText.cut(_:)), key: "x") &&
              hasMenuItem(editSubmenu, action: #selector(NSText.copy(_:)), key: "c") &&
              hasMenuItem(editSubmenu, action: #selector(NSText.paste(_:)), key: "v") &&
              hasMenuItem(editSubmenu, action: #selector(NSText.selectAll(_:)), key: "a"),
              "Edit menu provides Undo, Cut, Copy, Paste, and Select All")
    try check(hasMenuItem(windowSubmenu, action: #selector(NSWindow.performMiniaturize(_:)), key: "m", modifiers: [.command]) &&
              hasMenuItem(windowSubmenu, action: #selector(NSWindow.performZoom(_:)), key: "") &&
              NSApp.windowsMenu === windowSubmenu,
              "Window menu provides Minimize, Zoom, and binds NSApp.windowsMenu")

    // Offscreen NSWindow only: never call orderFront or makeKeyAndOrderFront.
    let offscreenWindow = chromeApp.makeWindow()
    defer { offscreenWindow.close() }
    offscreenWindow.layoutIfNeeded()
    try check(!offscreenWindow.isVisible, "offscreen probe window never becomes visible")
    try check(offscreenWindow.toolbar != nil && offscreenWindow.toolbarStyle == .unified,
              "launcher window attaches a unified toolbar")
    try check(offscreenWindow.titlebarSeparatorStyle == .none,
              "launcher window suppresses the titlebar separator")
    try check(offscreenWindow.collectionBehavior.contains(.fullScreenNone),
              "launcher window disables macOS fullscreen")
    guard let closeButton = offscreenWindow.standardWindowButton(.closeButton) else {
      throw SWTORFailure("Missing standard close button on offscreen launcher window")
    }
    let closeRect = closeButton.convert(closeButton.bounds, to: nil)
    let closeInsetX = closeRect.minX
    let closeInsetY = offscreenWindow.frame.height - closeRect.maxY
    try check(abs(closeInsetX - 19) <= 1.5 && abs(closeInsetY - 19) <= 1.5,
              "closeButton inset (\(closeInsetX), \(closeInsetY)) within 19 +/- 1.5 pt")

    try """
    echo '@protocol 1'
    case "$1" in
      status) echo '@kv generation arm64'; echo '@kv official_app /Applications/App.app' ;;
      settings-get) echo '@kv renderer dx9'; echo '@kv vsync 1'; echo '@kv fps_limit 0' ;;
      settings-set)
        sleep 0.08
        if [ "$2" = fps_limit ] && [ "$3" = 120 ]; then echo '@error Write failed'; fi ;;
      repair) sleep 0.25 ;;
      *) exit 1 ;;
    esac
    echo '@done'
    """.write(to: script, atomically: true, encoding: .utf8)

    let quitModel = SWTORLauncherModel(resources: directory, version: "27", preferences: makeIsolatedDefaults())
    quitModel.refresh()
    await quitModel.job?.value
    try check(title(quitModel) == "Play", "quit watchdog model loaded")

    let probe = QuitProbe()
    let quitApp = SWTORApp(
      model: quitModel,
      onTerminate: { probe.terminated += 1 },
      onRevealWindow: { probe.revealed += 1 },
      onRunningJobAlert: { probe.alerts.append($0) }
    )

    try await withWatchdog("Cmd+Q idle") {
      let reply = quitApp.applicationShouldTerminate(NSApp)
      try check(reply == .terminateNow && quitModel.terminating && !quitApp.pendingQuit,
                "idle Cmd+Q terminates immediately")
      quitModel.terminating = false
    }

    try """
    echo '@protocol 1'
    case "$1" in
      status) sleep 0.15; echo '@kv generation arm64'; echo '@kv official_app /Applications/App.app' ;;
      settings-get) echo '@kv renderer dx9'; echo '@kv vsync 1'; echo '@kv fps_limit 0' ;;
      settings-set)
        sleep 0.08
        if [ "$2" = fps_limit ] && [ "$3" = 120 ]; then echo '@error Write failed'; fi ;;
      repair) sleep 0.25 ;;
      *) exit 1 ;;
    esac
    echo '@done'
    """.write(to: script, atomically: true, encoding: .utf8)

    try await withWatchdog("Cmd+Q active refreshTask") {
      probe.terminated = 0
      probe.revealed = 0
      quitModel.refresh()
      try check(quitModel.refreshTask != nil && quitModel.job == nil, "quiet refresh started")
      let reply = quitApp.applicationShouldTerminate(NSApp)
      try check(reply == .terminateCancel && quitApp.pendingQuit && quitModel.terminating,
                "Cmd+Q cancels instead of returning .terminateLater while draining refreshTask")
      while probe.terminated == 0 {
        try await Task.sleep(for: .milliseconds(10))
      }
      try check(probe.terminated == 1 && quitModel.refreshTask == nil && !quitApp.pendingQuit && probe.revealed == 0,
                "Cmd+Q drains cancelled refreshTask and terminates within 3s")
      quitModel.terminating = false
    }

    try await withWatchdog("Cmd+Q active saveTask") {
      probe.terminated = 0
      probe.revealed = 0
      quitModel.set("vsync", "0")
      try check(quitModel.saveTask != nil, "saveTask started")
      let reply = quitApp.applicationShouldTerminate(NSApp)
      try check(reply == .terminateCancel && quitApp.pendingQuit,
                "Cmd+Q drains active saveTask via terminateCancel")
      while probe.terminated == 0 {
        try await Task.sleep(for: .milliseconds(10))
      }
      try check(probe.terminated == 1 && quitModel.saveTask == nil && !quitApp.pendingQuit &&
                probe.revealed == 0 && quitModel.snapshot.modal == nil,
                "Cmd+Q waits for saveTask and terminates cleanly within 3s")
      quitModel.terminating = false
    }

    try await withWatchdog("Cmd+Q failing saveTask") {
      probe.terminated = 0
      probe.revealed = 0
      quitModel.set("fps_limit", "120")
      try check(quitModel.saveTask != nil, "failing saveTask started")
      let reply = quitApp.applicationShouldTerminate(NSApp)
      try check(reply == .terminateCancel && quitApp.pendingQuit,
                "Cmd+Q enters drain for failing saveTask")
      while quitApp.pendingQuit {
        try await Task.sleep(for: .milliseconds(10))
      }
      try check(probe.terminated == 0 && probe.revealed > 0 && !quitModel.terminating &&
                quitModel.snapshot.modal?.body == .message("Write failed"),
                "failing saveTask aborts quit, reveals window, and keeps error modal visible")
      quitModel.snapshot.modal?.onDismiss()
    }

    try await withWatchdog("Cmd+Q active non-cancellable job") {
      probe.terminated = 0
      probe.revealed = 0
      probe.alerts = []
      quitModel.change("repair", label: "Repairing")
      try check(quitModel.job != nil && quitModel.activeOperation == .repairing, "repair job started")
      let reply = quitApp.applicationShouldTerminate(NSApp)
      try check(reply == .terminateCancel && probe.revealed > 0 && probe.alerts.count == 1 &&
                probe.alerts[0].canCancel == false && quitApp.quitAlertOpen && probe.terminated == 0,
                "Cmd+Q during repair reveals window and shows non-cancellable alert")
      quitApp.handleRunningJobAlertResponse(.alertFirstButtonReturn, canCancel: false)
      try check(!quitApp.quitAlertOpen && probe.terminated == 0, "Keep Waiting dismisses alert without quitting")
      while quitModel.job != nil {
        try await Task.sleep(for: .milliseconds(10))
      }
    }

    try "sleep 10\n".write(to: script, atomically: true, encoding: .utf8)
    try await withWatchdog("Cmd+Q active cancellable job") {
      probe.terminated = 0
      probe.revealed = 0
      probe.alerts = []
      quitModel.refresh(interactive: true)
      try check(quitModel.job != nil && quitModel.activeOperation == .checking, "interactive check job started")
      let reply = quitApp.applicationShouldTerminate(NSApp)
      try check(reply == .terminateCancel && probe.revealed > 0 && probe.alerts.count == 1 &&
                probe.alerts[0].canCancel == true && quitApp.quitAlertOpen && probe.terminated == 0,
                "Cmd+Q during checking reveals window and offers Cancel & Quit")
      quitApp.handleRunningJobAlertResponse(.alertSecondButtonReturn, canCancel: true)
      while probe.terminated == 0 {
        try await Task.sleep(for: .milliseconds(10))
      }
      try check(probe.terminated == 1 && quitModel.job == nil && !quitApp.pendingQuit && !quitApp.quitAlertOpen,
                "Cancel & Quit cancels checking job and terminates cleanly within 3s")
      quitModel.terminating = false
    }

    try check((UserDefaults.standard.object(forKey: "LauncherAnimations") as? Bool) == standardAnimInitial &&
              (UserDefaults.standard.object(forKey: "IncludeSanitizedDX9Recipes") as? Bool) == standardRecipeInitial,
              "SWTORModelTests leaves UserDefaults.standard untouched")
  }
}
