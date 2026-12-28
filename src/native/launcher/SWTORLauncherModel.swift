import SwiftUI

@MainActor
final class SWTORLauncherModel: ObservableObject {
  let navigation = LauncherNavigationState()
  let updater = SWTORUpdater()
  private let monitor = SWTORSessionMonitor()
  private let backend: SWTORBackendClient
  private let supported: Bool
  private(set) var job: Task<Void, Never>?
  private(set) var refreshTask: Task<Void, Never>?
  private(set) var saveTask: Task<Bool, Never>?
  private var confirmed = [String: String]()
  private var edits = [(String, String)]()
  @Published private var skipFile: URL?
  @Published private var busy: String?
  @Published private var progress = LauncherProgressBlock()
  @Published private var session: LauncherSessionBlock?
  @Published private var status = [String: String]()
  @Published private(set) var values = [String: String]()
  @Published private var modal: LauncherModal?
  @Published var showLogOptions = false
  @Published private var offeredVersion: String?

  var shouldPostponeRelaunch: Bool { busy != nil || session != nil || saveTask != nil }
  var canConfigure: Bool { supported && status["generation"] == "arm64" && busy == nil && session == nil }

  init(resources: URL = Bundle.main.resourceURL!,
       version: String? = nil) {
    backend = .init(resources: resources)
    let env = ProcessInfo.processInfo.environment
    let override = (env["SWTOR_ON_MAC_ROOT"] ?? "").isEmpty ? nil : env["SWTOR_ON_MAC_TEST_MACOS_VERSION"]
    let major = (version ?? override).flatMap { $0.isEmpty ? nil : $0 }.map { Int($0.prefix(while: { $0.isNumber })) ?? 0 }
    supported = (major ?? ProcessInfo.processInfo.operatingSystemVersion.majorVersion) >= 27
    monitor.changed = { [weak self] in self?.sessionChanged($0) }
    updater.offer = { [weak self] in self?.offeredVersion = $0 }
  }

  func start() {
    monitor.observe()
    refresh()
    objectWillChange.send()
    updater.start()
  }

  func sessionChanged(_ block: LauncherSessionBlock?) {
    if block != nil { refreshTask?.cancel() }
    session = block
    updater.shouldPostponeRelaunch = shouldPostponeRelaunch
  }

  private func perform(_ label: String, _ operation: @escaping @MainActor () async throws -> Void) {
    guard busy == nil else { return }
    refreshTask?.cancel()
    busy = label
    updater.shouldPostponeRelaunch = shouldPostponeRelaunch
    progress = .init()
    job = Task { [saveTask] in
      defer {
        job = nil
        busy = nil
        updater.shouldPostponeRelaunch = shouldPostponeRelaunch
      }
      if let saveTask, !(await saveTask.value) { return }
      do { try await operation() }
      catch { showError(error.localizedDescription) }
    }
  }

  private func showError(_ message: String) {
    modal = .init(title: "Couldn’t finish", body: .message(message),
                  primaryAction: .init(title: "OK") { [weak self] in self?.modal = nil },
                  onDismiss: { [weak self] in self?.modal = nil })
  }

  func refresh() {
    guard supported, busy == nil, saveTask == nil else { return }
    if status.isEmpty {
      perform("Checking") { try await self.reload() }
      return
    }
    guard session == nil, refreshTask == nil else { return }
    refreshTask = Task {
      defer { refreshTask = nil }
      do { try await reload() }
      catch { if !Task.isCancelled { showError(error.localizedDescription) } }
    }
  }

  private func reload() async throws {
    let current = try await backend.run("status")
    guard ["none", "legacy", "arm64"].contains(current["generation"] ?? ""),
          current["official_app"] != nil else { throw SWTORFailure("Incomplete installation status.") }
    let settings = try await readSettings()
    try Task.checkCancellation()
    confirmed = settings
    status = current
    values = settings
  }

  private func readSettings() async throws -> [String: String] {
    let settings = try await backend.run("settings-get")
    guard ["dx9", "dx12"].contains(settings["renderer"] ?? "") else {
      throw SWTORFailure("Incomplete settings.")
    }
    return settings
  }

  var overlayLines: [String] {
    (values["overlay_lines"] ?? "").split(separator: ",").map(String.init)
  }

  func setOverlayLine(_ line: String, enabled: Bool) {
    var lines = overlayLines
    guard lines.contains(line) != enabled else { return }
    if enabled { lines.append(line) }
    else { lines.removeAll { $0 == line } }
    if !lines.isEmpty { set("overlay_lines", lines.joined(separator: ",")) }
  }

  func set(_ key: String, _ value: String) {
    guard canConfigure, values[key] != value else { return }
    refreshTask?.cancel()
    values[key] = value
    edits.append((key, value))
    guard saveTask == nil else { return }
    saveTask = Task { await drainEdits() }
    updater.shouldPostponeRelaunch = shouldPostponeRelaunch
  }

  func canTerminate(after save: Task<Bool, Never>) async -> Bool {
    var pending = save
    while await pending.value {
      guard let next = saveTask else { return job == nil }
      pending = next
    }
    return false
  }

  private func drainEdits() async -> Bool {
    var failure: String?
    while !edits.isEmpty {
      let (key, value) = edits.removeFirst()
      do {
        _ = try await backend.run("settings-set", [key, value])
        confirmed[key] = value
      } catch {
        if failure == nil { failure = error.localizedDescription }
        if let current = try? await readSettings() { confirmed = current }
        var pending = confirmed
        for (key, value) in edits { pending[key] = value }
        values = pending
      }
    }
    if let failure { showError(failure) }
    saveTask = nil
    updater.shouldPostponeRelaunch = shouldPostponeRelaunch
    return failure == nil
  }

  func change(_ command: String, label: String, confirmation: String? = nil) {
    guard supported, busy == nil, session == nil else { return }
    if let confirmation {
      let dismiss: @MainActor () -> Void = { [weak self] in self?.modal = nil }
      modal = .init(id: command, title: label + "?", body: .message(confirmation),
                    primaryAction: .init(title: label, role: .destructive) { [weak self] in
                      dismiss()
                      self?.change(command, label: label)
                    }, secondaryAction: .init(title: "Cancel", role: .secondary, action: dismiss),
                    onDismiss: dismiss)
      return
    }
    navigation.closeDrawer()
    perform(label) {
      guard self.session == nil else { return }
      _ = try await self.backend.run(command) { self.progress = $0 }
      self.status = [:]
      try await self.reload()
    }
  }

  func play() {
    guard supported, busy == nil else { return }
    perform("Starting") {
      if self.monitor.show() { return }
      guard self.status["generation"] == "arm64" else {
        try await self.reload()
        return
      }
      let skip = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      self.skipFile = skip
      defer {
        self.skipFile = nil
        try? FileManager.default.removeItem(at: skip)
      }
      switch await self.backend.preparePlay(skip: skip, progress: { self.progress = $0 }) {
      case .blocked(let reason): throw SWTORFailure(reason)
      case .ready(_, let url):
        guard ProcessInfo.processInfo.environment["SWTOR_ON_MAC_ROOT", default: ""].isEmpty,
              url.path == "/Applications/Star Wars - The Old Republic.app" else {
          throw SWTORFailure("Cannot launch outside the official app.")
        }
        if self.monitor.show() { return }
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
        self.monitor.update(app)
        self.monitor.refresh()
      }
    }
  }

  private static let collecting = "Collecting logs"
  var collectingLogs: Bool { busy == Self.collecting }

  func collectLogs(includeRecipes: Bool = false) {
    perform(Self.collecting) {
      let limit = NSScreen.screens.first.map {
        "\($0.maximumFramesPerSecond) " + String(format: "%.1f %.1f", $0.minimumRefreshInterval * 1000,
                                                 $0.maximumRefreshInterval * 1000)
      }
      let archive = try await self.backend.collectLogs(screenLimit: limit, includeRecipes: includeRecipes)
      NSWorkspace.shared.activateFileViewerSelecting([archive])
    }
  }

  var snapshot: LauncherSnapshot {
    let stage: LauncherStageState
    let primary: LauncherPrimaryAction
    let pill = LauncherInlinePill(title: offeredVersion.map { "What’s new in \($0)" } ?? "Patch Notes",
                                  kind: .patchNotes)
    if !supported {
      stage = .init(status: .init(label: "Unsupported macOS", tone: .warning), header: .heading("macOS 27 required"),
                    bodyText: "On macOS 26, use SWTOR on Mac v0.1.18.1.")
      primary = .button("Get v0.1.18.1") {
        NSWorkspace.shared.open(URL(string: "https://github.com/jdrly/swtor-on-mac/releases/tag/v0.1.18.1")!)
      }
    } else if let session {
      stage = .init(status: .init(label: "Running", tone: .good), header: .logo, session: session, inlinePill: pill)
      primary = .button("Show Game", enabled: busy == nil) { self.play() }
    } else if let busy {
      stage = .init(status: .init(indicator: .spinner, label: busy), header: .heading("SWTOR on Mac"),
                    progress: progress)
      if let skipFile, progress.steps.contains(where: { $0.id == "shaders" && $0.state == .current }) {
        primary = .button("Skip") {
          guard self.skipFile == skipFile else { return }
          do {
            try Data().write(to: skipFile, options: .withoutOverwriting)
            self.skipFile = nil
          } catch { self.showError("Couldn’t skip shader optimization.") }
        }
      } else {
        primary = .busy(busy)
      }
    } else {
      switch status["generation"] {
      case "legacy":
        let upgrade = "Upgrade to " + SWTORApp.version
        stage = .init(status: .init(label: "Previous installation"), header: .heading(upgrade),
                      inlinePill: pill)
        primary = .button(upgrade) { self.change("migrate", label: "Upgrading") }
      case "none" where status["official_app"] == "missing":
        stage = .init(status: .init(label: "Setup", tone: .warning), header: .heading("Official SWTOR app not found"),
                      bodyText: "Install the Mac app from swtor.com and open it once.", inlinePill: pill)
        primary = .button("Get SWTOR") { NSWorkspace.shared.open(URL(string: "https://www.swtor.com/download")!) }
      case "none":
        stage = .init(status: .init(label: "Setup"), header: .heading("SWTOR on Mac"), inlinePill: pill)
        primary = .button("Install") { self.change("install", label: "Installing") }
      case "arm64":
        stage = .init(status: .init(label: "Ready", tone: .good, badge: "v" + SWTORApp.version),
                      header: .logo, inlinePill: pill, pinnedContent: AnyView(renderer))
        primary = .button("Play", icon: .init("play.fill"), enabled: canConfigure) { self.play() }
      default:
        stage = .init(status: .init(label: "Setup"), header: .heading("Check installation"))
        primary = .button("Try Again") { self.refresh() }
      }
    }
    let update = offeredVersion.map { _ in LauncherSecondaryAction(title: "Update") { self.updater.check() } }
    return .init(stage: stage, actions: .init(primary: primary, secondary: update),
                 settings: settings(legacy: status["legacy"] == "1"), legal: .swtor,
                 releases: .github(profile: .swtor, offeredVersion: offeredVersion), modal: modal)
  }
}

extension SWTORLauncherModel {
  static func preview(_ preview: SWTORPreview) -> SWTORLauncherModel {
    let model = SWTORLauncherModel(version: preview == .unsupported ? "26" : "27")
    model.status = ["generation": "arm64"]
    model.values = ["renderer": preview == .readyDX12 ? "dx12" : "dx9", "vsync": "1", "native_fullscreen": "1",
                    "fps_limit": "60", "fps_limit_battery": "1", "retina": "1", "game_mode": "1",
                    "overlay": "1", "overlay_lines": "fps,frametime,draws,version", "overlay_position": "top-right",
                    "overlay_x": "-20", "overlay_y": "20",
                    "physical_keyboard": "1", "mouse_look_speed": "1", "cursor_size": "1"]
    switch preview {
    case .graphics, .input, .maintenance: model.navigation.openSettings(tabID: preview.rawValue)
    case .ready: model.offeredVersion = "0.3.0"
    case .collecting:
      model.status["legacy"] = "1"
      model.busy = Self.collecting
      model.navigation.openSettings(tabID: SWTORPreview.maintenance.rawValue)
    case .running: model.session = .init(elapsedText: "01:24:36")
    case .install:
      model.busy = "Installing"
      model.progress = .init(fraction: 0.54, steps: [
        .init(id: "app", title: "Check official app", state: .done),
        .init(id: "engine", title: "Download engine", state: .current),
        .init(id: "prefix", title: "Prepare prefix", state: .pending),
        .init(id: "hook", title: "Install launcher hook", state: .pending),
      ])
    default: break
    }
    return model
  }
}
