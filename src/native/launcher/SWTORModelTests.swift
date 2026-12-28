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
    try check(title(old) == "Get v0.1.18.1" && old.snapshot.stage.header == .heading("macOS 27 required"), "floor")
    let model = SWTORLauncherModel(resources: directory, version: "27.0")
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
    func hasMetalFX() -> Bool {
      model.snapshot.settings.tabs[0].sections[0].rows.contains { $0.id == "metalfx" }
    }
    try check(hasVSync() && hasMetalFX(), "DX9 offers VSync and MetalFX")
    model.set("renderer", "dx12")
    try check(!hasVSync() && !hasMetalFX() && model.values["vsync"] == "1", "DX12 hides and preserves VSync")
    model.set("renderer", "dx9")
    model.set("vsync", "0")
    model.refresh()
    try check(model.canConfigure && model.job == nil && model.refreshTask == nil && hasVSync() &&
              model.values["vsync"] == "0" && title(model) == "Play", "optimistic edits stay interactive")
    var resumed = 0
    try check(model.updater.postpone { resumed += 1 }, "Sparkle deferred")
    model.play()
    await model.job?.value
    try check(try calls() == ["settings-set renderer dx12", "settings-set renderer dx9",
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
    model.collectLogs(includeRecipes: true)
    await model.job?.value
    model.collectLogs()
    await model.job?.value
    try check(try calls().suffix(2) == ["called --include-recipes", "called"], "recipe consent covers one zip")

    let beforeDebug = try calls()
    let demo = SWTORLauncherModel(resources: directory, debugFlows: true)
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
    demo.collectLogs(includeRecipes: true)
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
    let saved = ["renderer": "dx12", "vsync": "0", "retina": "0", "metalfx": "1",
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
        }
      }
    }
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
  }
}
