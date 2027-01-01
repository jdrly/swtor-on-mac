import AVFoundation
import SwiftUI

@MainActor
enum SWTORModelTests {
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
    let old = SWTORLauncherModel(resources: directory, version: "26.7.3")
    try check(title(old) == "Get v0.1.19" && old.snapshot.stage.header == .heading("macOS 27 required"), "floor")
    let suite = UUID().uuidString
    let preferences = UserDefaults(suiteName: suite)!
    defer { preferences.removePersistentDomain(forName: suite) }
    let model = SWTORLauncherModel(resources: directory, version: "27.0", preferences: preferences)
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
    var launch = Handoff(now: now)
    func waiting(_ offset: Double, official: Bool = false, receipt: Handoff.Receipt? = nil, live: Bool = false) -> Bool {
      launch.waiting(now: now.addingTimeInterval(offset), official: official, receipt: receipt, live: live)
    }
    model.sessionChanged(.init(elapsedText: "", active: false))
    try check(waiting(45, official: true) && waiting(46) && waiting(53, receipt: passed, live: true),
              "official launcher to bootstrap to live Wine PID")
    model.play()
    try check(model.job == nil && model.snapshot.stage.status.label == "Starting" && !model.canConfigure &&
              model.shouldPostponeRelaunch && title(model).isEmpty, "no Play during startup")
    model.sessionChanged(.init(elapsedText: "00:00:00"))
    try check(title(model) == "Show Game", "running after discovery")
    model.sessionChanged(nil)
    await model.refreshTask?.value
    try check(title(model) == "Play" && !waiting(54, receipt: passed) && !waiting(55, receipt: .failed) &&
              !waiting(67) && !waiting(1801, official: true) && !waiting(1801, receipt: passed, live: true),
              "release on exit, failure and timeout")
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
    for failure in [nil, Handoff.Receipt.failed, passed] {
      session = SWTORSessionState()
      try check(step(1, official: true) == .official && step(2) == .keep &&
                step(failure == nil ? 22 : 3, receipt: failure) == nil && session.handoff == nil,
                "release an external session on close, failed verification or dead Wine")
    }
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
    let alias = directory.appendingPathComponent("alias")
    try FileManager.default.createDirectory(at: prefix, withIntermediateDirectories: false)
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: prefix)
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

    let shaderModel = SWTORLauncherModel(resources: directory, version: "27")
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
    let beforeSkip = shaderModel.snapshot
    try check(SWTORStageIdentity.content(for: beforeSkip.stage) == .heading("Starting the game") &&
              SWTORStageIdentity.actionBar(for: beforeSkip.actions) == .button("Skip"),
              "shader optimization stage identity before Skip")
    skip()
    let afterSkip = shaderModel.snapshot
    try check(title(shaderModel).isEmpty && afterSkip.stage.progress?.fraction == 0.5 &&
              SWTORStageIdentity.content(for: afterSkip.stage) == SWTORStageIdentity.content(for: beforeSkip.stage) &&
              SWTORStageIdentity.actionBar(for: afterSkip.actions) == .busy,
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
    func metalFX() -> LauncherSettingsRow? {
      model.snapshot.settings.tabs[0].sections[0].rows.first { $0.id == "metalfx" }
    }
    guard case .menu(let modes, "off", true, let chooseMode) = metalFX()?.kind else {
      throw SWTORFailure("Missing MetalFX menu")
    }
    try check(hasVSync() && modes.map { $0.id } == ["off", "quality", "balanced", "performance"],
              "DX9 offers VSync and all MetalFX modes")
    chooseMode("performance")
    model.set("renderer", "dx12")
    try check(!hasVSync() && metalFX() == nil && model.values["vsync"] == "1" && model.values["metalfx"] == "performance",
              "DX12 hides and preserves VSync and MetalFX")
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
    try check(try calls() == ["settings-set metalfx performance", "settings-set renderer dx12", "settings-set renderer dx9",
                              "settings-set vsync 0", "prepare-play"], "Play follows ordered saves")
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
    try check(model.refreshTask != nil && model.job == nil && model.canConfigure && title(model) == "Play",
              "quiet reactivation")
    model.set("renderer", "dx12")
    resumed = 0
    try check(model.updater.postpone { resumed += 1 }, "session handoff deferred")
    model.sessionChanged(.init(elapsedText: "00:00:01"))
    _ = await model.saveTask?.value
    await model.refreshTask?.value
    model.set("renderer", "dx9")
    try check(model.job == nil && model.values["renderer"] == "dx12" && !model.canConfigure &&
              model.snapshot.stage.session?.active == true && title(model) == "Show Game" &&
              model.updater.shouldPostponeRelaunch && resumed == 0, "active session")
    model.play()
    model.sessionChanged(nil)
    try check(resumed == 0, "handoff hold")
    await model.job?.value
    try check(model.snapshot.stage.bodyText == "Target exited" && title(model) == "Try Again", "Show Game rechecks prepare-play")
    try check(!model.updater.shouldPostponeRelaunch && resumed == 1, "idle resumes once")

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
    try check(logPhase() == .busy, "log collection starts in the drawer")
    await model.job?.value
    try check(logPhase() == .idle && (try calls()).filter { $0 == "called" }.count == 1,
              "log collection runs once and resets after failure")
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
    let demo = SWTORLauncherModel(resources: directory, debugFlows: true, preferences: preferences)
    try recipeToggle(demo)(true)
    try check(demo.includeRecipes && !SWTORLauncherModel(resources: directory, preferences: preferences).includeRecipes,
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
    try check(try calls().suffix(3) == ["settings-set overlay_lines fps", "settings-set overlay_lines fps,gpu",
                                      "settings-set overlay_lines gpu"], "queued overlay edits")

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
    let writer = SWTORLauncherModel(resources: directory, version: "27")
    try "@kv renderer dx9\n".write(to: directory.appendingPathComponent("backend/settings"), atomically: true, encoding: .utf8)
    writer.refresh()
    await writer.job?.value
    for (key, value) in saved { writer.set(key, value) }
    writer.change("repair", label: "Repairing")
    await writer.job?.value
    try check(writer.values == saved && writer.snapshot.stage.status.label == "Repair complete",
              "all settings survive repair and reload")

    try "echo '@protocol 1'; test \"$1\" = repair || exit 1; echo '@done'".write(to: script, atomically: true, encoding: .utf8)
    writer.change("repair", label: "Repairing")
    await writer.job?.value
    guard case .button("Try Again", _, _, true, let retry) = writer.snapshot.actions.primary.kind else {
      throw SWTORFailure("No retry after status read failed")
    }
    retry()
    try check(writer.job != nil && writer.snapshot.stage.status.label == "Checking installation",
              "retry checks installation after a successful repair with unreadable status")
    await writer.job?.value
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

    let readySnapshot = SWTORLauncherModel.preview(.ready).snapshot
    let offerSnapshot = SWTORLauncherModel.preview(.offer).snapshot
    let runningSnapshot = SWTORLauncherModel.preview(.running).snapshot
    let installSnapshot = SWTORLauncherModel.preview(.install).snapshot
    let installingSnapshot = SWTORLauncherModel.preview(.installing).snapshot
    let repairSnapshot = SWTORLauncherModel.preview(.repair).snapshot
    let fixedSnapshot = SWTORLauncherModel.preview(.fixed).snapshot
    let startingSnapshot = SWTORLauncherModel.preview(.starting).snapshot
    let shadersSnapshot = SWTORLauncherModel.preview(.shaders).snapshot
    try check(readySnapshot.stage.status.label == "Ready" &&
              offerSnapshot.stage.status.label == "Update available" &&
              readySnapshot.actions.secondary == nil &&
              offerSnapshot.actions.secondary?.title == "Update to 0.3.0",
              "ready and update-offer fixtures differ by status and secondary action")
    try check(SWTORStageIdentity.content(for: readySnapshot.stage) == .pinned &&
              SWTORStageIdentity.content(for: offerSnapshot.stage) == .pinned,
              "stage content identity stays stable across Ready and Update available")
    try check(SWTORStageIdentity.actionBar(for: readySnapshot.actions) == .button("Play") &&
              SWTORStageIdentity.actionBar(for: offerSnapshot.actions) == .button("Play"),
              "action bar identity stays stable when secondary update button appears")
    try check(SWTORStageIdentity.content(for: runningSnapshot.stage) == .session &&
              SWTORStageIdentity.actionBar(for: runningSnapshot.actions) == .button("Show Game"),
              "running session uses distinct session content and action bar identities")
    try check(SWTORStageIdentity.content(for: installSnapshot.stage) == .heading("Install SWTOR on Mac") &&
              SWTORStageIdentity.content(for: repairSnapshot.stage) == .heading("Repairing the engine") &&
              SWTORStageIdentity.content(for: shadersSnapshot.stage) == .heading("Starting the game") &&
              SWTORStageIdentity.actionBar(for: installSnapshot.actions) == .button("Install") &&
              SWTORStageIdentity.actionBar(for: shadersSnapshot.actions) == .button("Skip") &&
              SWTORStageIdentity.actionBar(for: installingSnapshot.actions) == .busy &&
              SWTORStageIdentity.actionBar(for: repairSnapshot.actions) == .busy,
              "heading and busy stage identities distinguish distinct screens and transitions")
    try check(!SWTORMotion.statusMarkerAnimates(status: readySnapshot.stage.status, hasSession: false) &&
              !SWTORMotion.statusTimelineActive(status: readySnapshot.stage.status, hasSession: false, moving: true) &&
              !SWTORMotion.statusMarkerAnimates(status: offerSnapshot.stage.status, hasSession: false) &&
              !SWTORMotion.statusMarkerAnimates(status: fixedSnapshot.stage.status, hasSession: false),
              "idle status dots do not run a 24 Hz timeline")
    try check(SWTORMotion.statusMarkerAnimates(status: runningSnapshot.stage.status, hasSession: true) &&
              SWTORMotion.statusTimelineActive(status: runningSnapshot.stage.status, hasSession: true, moving: true) &&
              !SWTORMotion.statusTimelineActive(status: runningSnapshot.stage.status, hasSession: true, moving: false),
              "active session dot pulses only while moving")
    try check(SWTORMotion.statusMarkerAnimates(status: startingSnapshot.stage.status, hasSession: false) &&
              SWTORMotion.statusTimelineActive(status: startingSnapshot.stage.status, hasSession: false, moving: true) &&
              !SWTORMotion.statusTimelineActive(status: startingSnapshot.stage.status, hasSession: false, moving: false),
              "spinner status marker animates only while moving")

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
    let running = SWTORLauncherModel.preview(.runningSettings)
    try check(running.dismiss() == .topSettings && running.dismiss() == nil && title(running) == "Show Game" &&
              running.snapshot.stage.session?.elapsedText == "01:24:36", "Escape never ends a session")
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

    let presentationModel = SWTORLauncherModel(resources: directory, version: "27", preferences: preferences)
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

    let activationModel = SWTORLauncherModel(resources: directory, version: "27", preferences: preferences)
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

    let bothModel = SWTORLauncherModel(resources: directory, version: "27", preferences: preferences)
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

    let stillModel = SWTORLauncherModel(resources: directory, version: "27", preferences: preferences)
    stillModel.animations = false
    stillModel.refresh()
    let stillStart = ContinuousClock.now
    await stillModel.waitForStartupReady(reduceMotion: false, timeout: .seconds(5))
    try check(stillModel.hasCompletedInitialLoad && ContinuousClock.now - stillStart < .seconds(1),
              "animations-off startup skips waiting for wallpaper")

    let cappedModel = SWTORLauncherModel(resources: directory, version: "27", preferences: preferences)
    cappedModel.animations = true
    cappedModel.refresh()
    let capStart = ContinuousClock.now
    await cappedModel.waitForStartupReady(reduceMotion: false, timeout: .milliseconds(60))
    try check(ContinuousClock.now - capStart < .seconds(1), "startup presentation cap bounds missing wallpaper readiness")
    await cappedModel.job?.value

    let missingBackdrop = SWTORWallpaperVideoView.VideoView()
    let missingModel = SWTORLauncherModel(resources: directory, version: "27", preferences: preferences)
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
    let slowModel = SWTORLauncherModel(resources: directory, version: "27", preferences: preferences)
    slowModel.refresh()
    let slowStart = ContinuousClock.now
    await slowModel.waitForStartupReady(reduceMotion: true, timeout: .milliseconds(50))
    try check(ContinuousClock.now - slowStart < .milliseconds(250) && !slowModel.hasCompletedInitialLoad,
              "startup cap does not hang on a slow backend")
    await slowModel.job?.value
    try check(slowModel.hasCompletedInitialLoad && title(slowModel) == "Play",
              "slow backend completes cleanly after capped presentation")
  }
}
