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
    try check(frames.values == ["name": "The Old Republic"] && frames.notice == "test" &&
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
                                      ("legacy", "/Applications/App.app", "Upgrade to 0.3.0"),
                                      ("arm64", "/Applications/App.app", "Play")] {
      try """
      echo '@protocol 1'
      case "$1" in
        status) echo '@kv generation \(generation)'; echo '@kv official_app \(app)' ;;
        settings-get) echo '@kv renderer dx9' ;;
        settings-set) [ "$2 $3" = "renderer dx12" ] || exit 1 ;;
        prepare-play) echo '@error Target exited' ;;
        *) exit 1 ;;
      esac
      echo '@done'
      """.write(to: script, atomically: true, encoding: .utf8)
      model.refresh()
      await model.job?.value
      try check(title(model) == button && model.snapshot.modal == nil, generation + " stage")
    }
    try check(model.snapshot.stage.pinnedContent != nil && model.canConfigure && model.values["renderer"] == "dx9",
              "renderer ready")
    try check(model.snapshot.settings.tabs[0].sections[0].rows.contains { $0.id == "native_fullscreen" },
              "native fullscreen in Graphics")
    model.set("renderer", "dx12")
    try check(model.updater.shouldPostponeRelaunch && !model.canConfigure, "busy hold")
    var resumed = 0
    try check(model.updater.postpone { resumed += 1 }, "Sparkle deferred")
    model.sessionChanged(.init(elapsedText: "00:00:01"))
    await model.job?.value
    model.set("renderer", "dx9")
    try check(model.job == nil && model.values["renderer"] == "dx12" && !model.canConfigure &&
              model.snapshot.stage.session?.active == true && title(model) == "Show Game" &&
              model.updater.shouldPostponeRelaunch && resumed == 0, "active session")
    model.play()
    model.sessionChanged(nil)
    try check(resumed == 0, "handoff hold")
    await model.job?.value
    try check(model.snapshot.modal?.body == .message("Target exited"), "Show Game rechecks prepare-play")
    try check(!model.updater.shouldPostponeRelaunch && resumed == 1, "idle resumes once")

    for selector in ["standardUserDriverShouldHandleShowingScheduledUpdate:andInImmediateFocus:",
                     "standardUserDriverWillHandleShowingUpdate:forUpdate:state:",
                     "updater:shouldPostponeRelaunchForUpdate:untilInvokingBlock:"] {
      try check(model.updater.responds(to: NSSelectorFromString(selector)), selector)
    }
    let notices = LauncherLegalModel.swtor.notices
    try check(notices.count == 4 && notices.allSatisfy { $0.body.count > 200 }, "bundled license texts")
  }
}
