import Combine
import SwiftUI

enum LauncherOperation: Equatable, Sendable {
  case checking
  case starting
  case installing
  case upgrading
  case repairing
  case resettingPrefix
  case rollingBack
  case uninstalling
  case collectingLogs

  struct QuitAlert: Equatable, Sendable {
    let messageText: String
    let informativeText: String
    let canCancel: Bool
  }

  var canCancelOnQuit: Bool {
    switch self {
    case .checking, .collectingLogs: true
    case .starting, .installing, .upgrading, .repairing, .resettingPrefix, .rollingBack, .uninstalling: false
    }
  }

  var quitAlert: QuitAlert {
    switch self {
    case .checking:
      .init(messageText: "Checking your setup",
            informativeText: "SWTOR on Mac is still checking your installation. Wait for it to finish, or cancel and quit.",
            canCancel: true)
    case .collectingLogs:
      .init(messageText: "Collecting logs",
            informativeText: "Log collection is still in progress. Wait for it to finish, or cancel it and quit.",
            canCancel: true)
    case .starting:
      .init(messageText: "Starting the game",
            informativeText: "Wait for the game launch check to finish before quitting.",
            canCancel: false)
    case .installing:
      .init(messageText: "Installing SWTOR on Mac",
            informativeText: "Wait for installation to finish before quitting so your installation stays intact.",
            canCancel: false)
    case .upgrading:
      .init(messageText: "Upgrading SWTOR on Mac",
            informativeText: "Wait for the upgrade to finish before quitting so your installation stays intact.",
            canCancel: false)
    case .repairing:
      .init(messageText: "Repairing the engine",
            informativeText: "Wait for the repair to finish before quitting so your installation stays intact.",
            canCancel: false)
    case .resettingPrefix:
      .init(messageText: "Resetting the game environment",
            informativeText: "Wait for the reset to finish before quitting so your installation stays intact.",
            canCancel: false)
    case .rollingBack:
      .init(messageText: "Rolling back to 0.1.x",
            informativeText: "Wait for the rollback to finish before quitting so your installation stays intact.",
            canCancel: false)
    case .uninstalling:
      .init(messageText: "Uninstalling SWTOR on Mac",
            informativeText: "Wait for uninstall to finish before quitting so the official launcher is restored cleanly.",
            canCancel: false)
    }
  }
}

@MainActor
final class SWTORLauncherModel: ObservableObject {
  let navigation = LauncherNavigationState()
  private(set) lazy var updater = SWTORUpdater(defaults: preferences)
  let debug: SWTORDebugFlows?
  private let monitor: SWTORSessionMonitor?
  private let backend: SWTORBackendClient?
  private var supported: Bool
  static let startupPresentationCap: Duration = .milliseconds(500)
  private(set) var job: Task<Void, Never>?
  private(set) var refreshTask: Task<Void, Never>?
  private var showTask: Task<Void, Never>?
  private var refreshGeneration: UInt64 = 0
  private(set) var saveTask: Task<Bool, Never>?
  private(set) var hasCompletedInitialLoad = false
  private var wallpaperReady = false
  private var hasPresentedWindow = false
  private var hasResignedAfterPresentation = false
  private var startupWaiters = [UUID: (needsWallpaper: Bool, continuation: CheckedContinuation<Void, Never>)]()
  private var confirmed = [String: String]()
  private var edits = [(String, String)]()
  private var inFlightEditKey: String?
  @Published var windowVisible = false
  @Published var windowFocused = true
  private static let animationsKey = "LauncherAnimations"
  @Published var animations: Bool {
    didSet {
      if oldValue != animations {
        preferences?.set(animations, forKey: Self.animationsKey)
      }
    }
  }
  @Published private var result: ResultStage?
  private var previewUpdate: SWTORPreview?
  private var previewReleases: LauncherReleasesModel?
  @Published private var skipFile: URL?
  @Published private var busy: LauncherOperation?
  @Published private var progress = LauncherProgressBlock()
  @Published private var session: LauncherSessionBlock?
  @Published private(set) var sessionStart: Date?
  @Published private(set) var sessionTargetTitle: String?
  @Published private var status = [String: String]()
  @Published private(set) var values = [String: String]()
  @Published private(set) var settingsError: String?
  @Published private var modal: LauncherModal?
  private let preferences: UserDefaults?
  private static let recipeKey = "IncludeSanitizedDX9Recipes"
  @Published var includeRecipes: Bool {
    didSet { preferences?.set(includeRecipes, forKey: Self.recipeKey) }
  }
  @Published var showLogOptions = false
  @Published private var offeredVersion: String?
  @Published private(set) var waitingVersion: String?
  var terminating = false {
    didSet {
      if oldValue != terminating { syncPostponeRelaunch() }
    }
  }

  var activeOperation: LauncherOperation? { busy }
  var isSupportedMacOS: Bool { supported }
  var shouldPostponeRelaunch: Bool {
    busy != nil || session != nil || saveTask != nil || refreshTask != nil || terminating
  }
  var canConfigure: Bool { supported && status["generation"] == "arm64" && busy == nil && session == nil }
  var isWindowPresented: Bool { hasPresentedWindow }
  var sessionActivePublisher: AnyPublisher<Bool, Never> {
    $session.map { $0 != nil }.removeDuplicates().eraseToAnyPublisher()
  }

  init(resources: URL = Bundle.main.resourceURL!,
       version: String? = nil, debugFlows: Bool = false, preferences: UserDefaults? = nil,
       persistPreferences: Bool = true) {
    self.preferences = (debugFlows || !persistPreferences) ? nil : (preferences ?? .standard)
    includeRecipes = self.preferences?.bool(forKey: Self.recipeKey) ?? false
    debug = debugFlows ? SWTORDebugFlows() : nil
    if debugFlows {
      backend = nil
      monitor = nil
      supported = true
      hasCompletedInitialLoad = true
      animations = true
      debug?.show(.ready, animated: false, on: self)
      return
    }
    animations = self.preferences?.object(forKey: Self.animationsKey) as? Bool ?? true
    backend = .init(resources: resources)
    monitor = SWTORSessionMonitor()
    let env = ProcessInfo.processInfo.environment
    let override = (env["SWTOR_ON_MAC_ROOT"] ?? "").isEmpty ? nil : env["SWTOR_ON_MAC_TEST_MACOS_VERSION"]
    let major = (version ?? override).flatMap { $0.isEmpty ? nil : $0 }.map { Int($0.prefix(while: { $0.isNumber })) ?? 0 }
    supported = (major ?? ProcessInfo.processInfo.operatingSystemVersion.majorVersion) >= 27
    hasCompletedInitialLoad = !supported
    monitor?.onUpdate = { [weak self] in self?.handleSessionEvent($0) }
    updater.offer = { [weak self] version in
      guard let self, self.supported else { return }
      if self.offeredVersion != version { self.offeredVersion = version }
    }
    updater.onWaitingVersionChanged = { [weak self] version in
      guard let self else { return }
      if self.waitingVersion != version { self.waitingVersion = version }
    }
  }

  private func syncPostponeRelaunch() {
    guard debug == nil else { return }
    updater.shouldPostponeRelaunch = shouldPostponeRelaunch
  }

  private func cancelRefresh() {
    refreshGeneration &+= 1
    refreshTask?.cancel()
    refreshTask = nil
  }

  func checkForUpdates() {
    guard supported, !terminating else { return }
    if debug != nil { runDebugFlow(.update) }
    else { updater.check() }
  }

  func start() {
    guard let monitor else {
      noteInitialLoadCompleted()
      return
    }
    monitor.observe()
    if supported {
      refresh()
      if job == nil && refreshTask == nil { noteInitialLoadCompleted() }
      updater.start()
      objectWillChange.send()
    } else {
      noteInitialLoadCompleted()
    }
  }

  func noteWallpaperReady() {
    guard !wallpaperReady else { return }
    wallpaperReady = true
    resumeReadyStartupWaiters()
  }

  func noteWindowPresented() {
    hasPresentedWindow = true
  }

  func handleApplicationDidResignActive() {
    if hasPresentedWindow { hasResignedAfterPresentation = true }
  }

  func handleApplicationDidBecomeActive() {
    guard debug == nil, hasPresentedWindow, hasResignedAfterPresentation else { return }
    hasResignedAfterPresentation = false
    if !shouldPostponeRelaunch { refresh() }
  }

  func waitForStartupReady(reduceMotion: Bool, timeout: Duration = startupPresentationCap) async {
    let needsWallpaper = animations && !reduceMotion
    guard !isStartupReady(waitingForWallpaper: needsWallpaper), !Task.isCancelled else { return }
    let id = UUID()
    let timer = Task { @MainActor [weak self] in
      try? await Task.sleep(for: timeout)
      guard !Task.isCancelled else { return }
      self?.resumeStartupWaiter(id)
    }
    defer { timer.cancel() }
    await withTaskCancellationHandler {
      await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        if isStartupReady(waitingForWallpaper: needsWallpaper) || Task.isCancelled {
          continuation.resume()
        } else {
          startupWaiters[id] = (needsWallpaper, continuation)
        }
      }
    } onCancel: {
      timer.cancel()
      Task { @MainActor [weak self] in
        self?.resumeStartupWaiter(id)
      }
    }
  }

  private func isStartupReady(waitingForWallpaper: Bool) -> Bool {
    hasCompletedInitialLoad && (!waitingForWallpaper || wallpaperReady)
  }

  private func noteInitialLoadCompleted() {
    guard !hasCompletedInitialLoad else { return }
    hasCompletedInitialLoad = true
    resumeReadyStartupWaiters()
  }

  private func resumeStartupWaiter(_ id: UUID) {
    startupWaiters.removeValue(forKey: id)?.continuation.resume()
  }

  private func resumeReadyStartupWaiters() {
    let readyIDs = startupWaiters.compactMap { id, entry in
      isStartupReady(waitingForWallpaper: entry.needsWallpaper) ? id : nil
    }
    for id in readyIDs {
      resumeStartupWaiter(id)
    }
  }

  func handleSessionEvent(_ event: SWTORSessionTracker.Event) {
    switch event {
    case .starting:
      sessionChanged(.init(elapsedText: "", active: false), start: nil, targetTitle: nil)
    case .running(let start, let targetTitle):
      if session?.active == true, sessionStart == start, sessionTargetTitle == targetTitle { return }
      sessionChanged(.init(elapsedText: SWTORMotion.elapsed(-start.timeIntervalSinceNow)),
                     start: start, targetTitle: targetTitle)
    case .ended:
      sessionChanged(nil, start: nil, targetTitle: nil)
    case .failed(let message):
      sessionFailed(message)
    }
  }

  func sessionChanged(_ block: LauncherSessionBlock?, start: Date? = nil, targetTitle: String? = nil) {
    let nextStart: Date? = block?.active == true ? (start ?? sessionStart ?? Date()) : nil
    let nextTitle: String? = block?.active == true ? (targetTitle ?? sessionTargetTitle) : nil
    guard block != session || nextStart != sessionStart || nextTitle != sessionTargetTitle else { return }
    if block != nil { cancelRefresh() }
    let ended = session != nil && block == nil
    if session != block { session = block }
    if sessionStart != nextStart { sessionStart = nextStart }
    if sessionTargetTitle != nextTitle { sessionTargetTitle = nextTitle }
    if block != nil, result != nil { result = nil }
    if debug != nil { return }
    if ended { refresh() }
    syncPostponeRelaunch()
  }

  func sessionFailed(_ message: String) {
    cancelRefresh()
    if session != nil { session = nil }
    if sessionStart != nil { sessionStart = nil }
    if sessionTargetTitle != nil { sessionTargetTitle = nil }
    let next = ResultStage.blocked(message)
    if result != next { result = next }
    syncPostponeRelaunch()
  }

  private func perform(_ operation: LauncherOperation, _ work: @escaping @MainActor () async throws -> Void) {
    guard busy == nil else { return }
    cancelRefresh()
    if operation != .collectingLogs, result != nil { result = nil }
    busy = operation
    syncPostponeRelaunch()
    progress = .init()
    job = Task { [saveTask] in
      defer {
        job = nil
        busy = nil
        syncPostponeRelaunch()
        if operation == .checking { noteInitialLoadCompleted() }
      }
      if let saveTask, !(await saveTask.value) { return }
      do { try await work() }
      catch is CancellationError { return }
      catch {
        let message = error.localizedDescription
        switch operation {
        case .checking:
          status = [:]
          settingsError = nil
          result = .retry(message)
        case .starting: result = .blocked(message)
        case .installing: result = .installError(message)
        case .repairing: result = .broken(message)
        case .upgrading, .resettingPrefix, .rollingBack, .uninstalling, .collectingLogs:
          showError(message)
        }
      }
    }
  }

  func showError(_ message: String) {
    modal = .init(title: "Couldn’t finish", body: .message(message),
                  primaryAction: .init(title: "OK") { [weak self] in self?.modal = nil },
                  onDismiss: { [weak self] in self?.modal = nil })
  }

  func refresh(interactive: Bool = false) {
    if let debug {
      debug.show(debug.screen == .missing ? .install : .ready, animated: false, on: self)
      return
    }
    guard supported, busy == nil, saveTask == nil else { return }
    if interactive || status.isEmpty {
      perform(.checking) { try await self.reload(quiet: false) }
      return
    }
    guard session == nil else { return }
    if refreshTask?.isCancelled == true { cancelRefresh() }
    guard refreshTask == nil else { return }
    refreshGeneration &+= 1
    let generation = refreshGeneration
    refreshTask = Task {
      defer {
        if self.refreshGeneration == generation {
          self.refreshTask = nil
          self.syncPostponeRelaunch()
        }
      }
      do { try await reload(quiet: true) }
      catch {
        // Keep last-known status intact on transient background refresh failures.
      }
    }
    syncPostponeRelaunch()
  }

  private func reload(quiet: Bool = false) async throws {
    guard let backend else { return }
    let current = try await backend.run("status")
    guard ["none", "legacy", "arm64"].contains(current["generation"] ?? ""),
          current["official_app"] != nil else { throw SWTORFailure("Incomplete installation status.") }
    try Task.checkCancellation()
    if current["generation"] != status["generation"] || current["official_app"] != status["official_app"]
        || current["engine_sync"] != status["engine_sync"] || current["hook_state"] != status["hook_state"]
        || current["settings_state"] != status["settings_state"] {
      if result != nil { result = nil }
    }
    if status != current { status = current }

    if current["settings_state"] == "invalid" {
      let message = "The launcher couldn’t read your settings. Check again or open Maintenance."
      if settingsError != message { settingsError = message }
      if current["generation"] == "arm64", current["official_app"] != "missing" {
        let next = ResultStage.settingsError(message)
        if result != next { result = next }
      }
      return
    }

    do {
      let settings = try await readSettings()
      try Task.checkCancellation()
      if confirmed != settings { confirmed = settings }
      if values != settings { values = settings }
      if settingsError != nil { settingsError = nil }
      if case .settingsError = result { result = nil }
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      try Task.checkCancellation()
      if quiet, !values.isEmpty { return }
      let message = error.localizedDescription
      if settingsError != message { settingsError = message }
      if current["generation"] == "arm64", current["official_app"] != "missing" {
        let next = ResultStage.settingsError(message)
        if result != next { result = next }
      }
    }
  }

  private func readSettings() async throws -> [String: String] {
    guard let backend else { return values }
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
    cancelRefresh()
    values[key] = value
    guard debug == nil else { return }
    if let index = edits.firstIndex(where: { $0.0 == key }) {
      if confirmed[key] == value && inFlightEditKey != key {
        edits.remove(at: index)
      } else {
        edits[index] = (key, value)
      }
    } else if confirmed[key] != value || inFlightEditKey == key {
      edits.append((key, value))
    }
    if saveTask == nil, !edits.isEmpty {
      saveTask = Task { await drainEdits() }
    }
    syncPostponeRelaunch()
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
    guard let backend else { return false }
    var failure: String?
    while !edits.isEmpty {
      let (key, value) = edits.removeFirst()
      inFlightEditKey = key
      do {
        _ = try await backend.run("settings-set", [key, value])
        confirmed[key] = value
      } catch {
        let superseded = edits.contains { $0.0 == key }
        if !superseded {
          if failure == nil { failure = error.localizedDescription }
          if let current = try? await readSettings() { confirmed = current }
          var pending = confirmed
          for (pendingKey, pendingValue) in edits { pending[pendingKey] = pendingValue }
          if values != pending { values = pending }
        }
      }
      inFlightEditKey = nil
    }
    if let failure { showError(failure) }
    saveTask = nil
    syncPostponeRelaunch()
    return failure == nil
  }

  private static func operation(for command: String) -> LauncherOperation? {
    switch command {
    case "install": .installing
    case "migrate": .upgrading
    case "repair": .repairing
    case "reset-prefix": .resettingPrefix
    case "rollback": .rollingBack
    case "uninstall": .uninstalling
    default: nil
    }
  }

  func change(_ command: String, label: String, confirmation: String? = nil) {
    guard supported, busy == nil, session == nil, let operation = Self.operation(for: command) else { return }
    if ["reset-prefix", "rollback", "uninstall", "repair"].contains(command) {
      guard canConfigure, command != "rollback" || status["legacy"] == "1" else { return }
    }
    if let confirmation {
      let dismiss: @MainActor () -> Void = { [weak self] in self?.modal = nil }
      let title: String
      let primaryTitle: String
      switch command {
      case "uninstall":
        title = "Uninstall SWTOR on Mac?"
        primaryTitle = label
      case "reset-prefix":
        title = "Reset Game Environment?"
        primaryTitle = "Reset Game Environment"
      case "rollback":
        title = label + "?"
        primaryTitle = "Roll back"
      default:
        title = label + "?"
        primaryTitle = label
      }
      modal = .init(id: command, title: title, body: .message(confirmation),
                    primaryAction: .init(title: primaryTitle, role: .destructive) { [weak self] in
                      dismiss()
                      self?.change(command, label: label)
                    }, secondaryAction: .init(title: "Cancel", role: .secondary, action: dismiss),
                    onDismiss: dismiss)
      return
    }
    if let debug {
      let stages: [LauncherOperation: SWTORPreview] = [
        .installing: .installing, .upgrading: .upgrade, .repairing: .repair,
        .resettingPrefix: .reset, .uninstalling: .remove, .rollingBack: .rollback,
      ]
      if let stage = stages[operation] { debug.show(stage, animated: true, on: self) }
      return
    }
    guard let backend else { return }
    navigation.closeDrawer()
    perform(operation) {
      guard self.session == nil else { return }
      _ = try await backend.run(command) { self.progress = $0 }
      self.status = [:]
      self.settingsError = nil
      do {
        try await self.reload()
      } catch {
        self.status = [:]
        self.settingsError = nil
        self.result = .retry(error.localizedDescription)
        return
      }
      if operation == .repairing, self.status["generation"] == "arm64", self.settingsError == nil {
        self.result = .fixed
      }
    }
  }

  func showGame() {
    guard supported, busy == nil, session?.active == true else { return }
    if let debug {
      debug.show(debug.screen == .later ? .updated : .ready, animated: debug.screen != .later, on: self)
      return
    }
    guard let monitor, showTask == nil else { return }
    if !monitor.isObserving {
      if monitor.show() { return }
      finishMissingGameTarget()
      return
    }
    showTask = Task {
      defer { self.showTask = nil }
      if await monitor.showOrRescan() { return }
      if self.session?.active == true { self.sessionChanged(nil) }
      guard self.session == nil, self.busy == nil, self.modal == nil else { return }
      self.showGameClosedNotice()
    }
  }

  private func finishMissingGameTarget() {
    sessionChanged(nil)
    showGameClosedNotice()
  }

  private func showGameClosedNotice() {
    modal = .init(
      id: "game-closed",
      title: "Game closed",
      body: .message("The game is no longer running."),
      primaryAction: .init(title: "OK") { [weak self] in self?.modal = nil },
      onDismiss: { [weak self] in self?.modal = nil }
    )
  }

  func play() {
    guard supported, busy == nil, session == nil else { return }
    if let debug {
      debug.show(.starting, animated: true, on: self)
      return
    }
    guard let monitor, let backend else { return }
    let focus = monitor.focusGeneration
    perform(.starting) {
      if monitor.show() { return }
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
      switch await backend.preparePlay(skip: skip, progress: { self.progress = $0 }) {
      case .blocked(let reason): throw SWTORFailure(reason)
      case .ready(_, let url):
        guard ProcessInfo.processInfo.environment["SWTOR_ON_MAC_ROOT", default: ""].isEmpty,
              url.path == "/Applications/Star Wars - The Old Republic.app" else {
          throw SWTORFailure("Cannot launch outside the official app.")
        }
        if monitor.show() { return }
        try await monitor.openLauncher(url, focus: focus)
      }
    }
  }

  var collectingLogs: Bool { busy == .collectingLogs }

  func collectLogs(optIn: Bool = false) {
    guard busy == nil else { return }
    if optIn { includeRecipes = true }
    let includeRecipes = self.includeRecipes
    if let debug {
      debug.recipes = includeRecipes
      debug.show(.collecting, animated: true, on: self)
      return
    }
    guard let backend else { return }
    perform(.collectingLogs) {
      let limit = NSScreen.screens.first.map {
        "\($0.maximumFramesPerSecond) " + String(format: "%.1f %.1f", $0.minimumRefreshInterval * 1000,
                                                 $0.maximumRefreshInterval * 1000)
      }
      let archive = try await backend.collectLogs(screenLimit: limit, includeRecipes: includeRecipes)
      NSWorkspace.shared.activateFileViewerSelecting([archive])
    }
  }

  private enum ResultStage: Equatable {
    case retry(String), installError(String), blocked(String), fixed, broken(String), settingsError(String)
  }

  func openSettings(tab: String = "settings-graphics") {
    guard modal == nil, !showLogOptions else { return }
    navigation.openSettings(tabID: tab, from: .topSettings)
  }

  func dismiss() -> LauncherFocusTarget? {
    navigation.dismissForemostLayer(hasModal: modal != nil) { self.modal?.onDismiss() }
  }

  var snapshot: LauncherSnapshot {
    let (rawStage, bar) = stageAndActions
    let stage: LauncherStageState
    if collectingLogs {
      stage = LauncherStageState(
        status: .init(indicator: .spinner, label: "Collecting logs…", tone: .accent),
        header: rawStage.header,
        headline: rawStage.headline,
        bodyText: rawStage.bodyText,
        bodyTone: rawStage.bodyTone,
        footnoteText: rawStage.footnoteText,
        summaryChips: rawStage.summaryChips,
        sourceCards: rawStage.sourceCards,
        commandBox: rawStage.commandBox,
        fileChecks: rawStage.fileChecks,
        progress: rawStage.progress,
        session: rawStage.session,
        inlinePill: rawStage.inlinePill,
        pinnedContent: rawStage.pinnedContent,
        customContent: rawStage.customContent
      )
    } else {
      stage = rawStage
    }
    let activeOffer = supported ? offeredVersion : nil
    let actions = LauncherActionBar(
      primary: bar.primary,
      secondary: bar.secondary ?? (supported && busy == nil && session?.active != false && waitingVersion == nil ? updateAction : nil)
    )
    return .init(stage: stage, actions: actions,
                 settings: settings(legacy: status["legacy"] == "1"), legal: .swtor,
                 releases: previewReleases ?? .github(profile: .swtor, offeredVersion: activeOffer), modal: modal)
  }

  private var optimizingShaders: Bool {
    progress.steps.contains { $0.id == "shaders" && $0.state == .current }
  }

  private func skipShaders(_ file: URL) {
    guard skipFile == file, optimizingShaders else { return }
    do {
      try Data().write(to: file, options: .withoutOverwriting)
      skipFile = nil
    } catch { showError("Couldn’t skip shader optimization.") }
  }

  private var stageAndActions: (LauncherStageState, LauncherActionBar) {
    func task(_ label: String, _ heading: String, _ text: String, _ primary: LauncherPrimaryAction,
              tone: LauncherTone = .warning, secondary: LauncherSecondaryAction? = nil)
      -> (LauncherStageState, LauncherActionBar) {
      (.init(status: .init(label: label, tone: tone), header: .heading(heading), bodyText: text),
       .init(primary: primary, secondary: secondary))
    }
    let maintenance = LauncherSecondaryAction(title: "Maintenance") { self.openSettings(tab: "settings-maintenance") }
    let play = LauncherPrimaryAction.button("Play", icon: .init("play-fill"), enabled: canConfigure) { self.play() }
    let retryScan = LauncherPrimaryAction.button("Check Again", icon: .init("rotate-cw")) { self.refresh(interactive: true) }
    if !supported {
      return task("Unsupported macOS", "macOS 27 required", "On macOS 26, use SWTOR on Mac v0.1.19.",
                  .button("Get v0.1.19", icon: .init("external-link")) {
        if let debug = self.debug { debug.show(.legacy, animated: false, on: self); return }
        NSWorkspace.shared.open(URL(string: "https://github.com/jdrly/swtor-on-mac/releases/tag/v0.1.19")!)
      })
    }
    if let previewUpdate { return updateFixture(previewUpdate, play: play, liveProgress: debug?.active == true ? progress : nil) }
    if let session {
      if !session.active {
        let stage = LauncherStageState(status: .init(indicator: .spinner, label: "Starting"),
                                       header: .heading("Starting the game"),
                                       bodyText: "Waiting for the official launcher to start the game.")
        return (stage, .init(primary: .busy("Starting")))
      }
      let show = LauncherPrimaryAction.button(debug == nil ? "Show Game" : "Exit Game", enabled: busy == nil) {
        self.showGame()
      }
      if let version = waitingVersion {
        return task("Restart pending", "Waiting for the game to close",
                    "SWTOR on Mac will install version \(version) after you quit the game.", show)
      }
      return (.init(status: .init(label: "Running", tone: .good), header: .logo, session: session),
              .init(primary: show))
    }
    if let busy, busy != .collectingLogs {
      let label: String
      let heading: String
      var detail: String?
      switch busy {
      case .checking:
        label = "Checking installation"
        heading = "Checking your setup"
        detail = "Looking for the official SWTOR app and an existing installation."
      case .starting:
        label = "Starting"
        heading = "Starting the game"
        if optimizingShaders {
          let stage = LauncherStageState(status: .init(indicator: .spinner, label: label),
                                         header: .heading(heading), progress: progress)
          if let debug {
            return (stage, .init(primary: .button("Skip") { debug.show(.running, animated: true, on: self) }))
          }
          let primary = skipFile.map { file in
            LauncherPrimaryAction.button("Skip") { self.skipShaders(file) }
          }
          return (stage, .init(primary: primary ?? .busy(label)))
        }
        detail = "Checking your installation before opening the official SWTOR app."
      case .installing: label = "Installing"; heading = "Installing SWTOR on Mac"
      case .upgrading: label = "Upgrading"; heading = "Upgrading to " + SWTORApp.version
      case .repairing: label = "Repairing"; heading = "Repairing the engine"
      case .resettingPrefix: label = "Resetting game environment"; heading = "Resetting the game environment"
      case .rollingBack: label = "Rolling back"; heading = "Restoring 0.1.x"
      case .uninstalling, .collectingLogs: label = "Uninstalling"; heading = "Removing SWTOR on Mac"
      }
      let primary: LauncherPrimaryAction = debug != nil && busy == .installing
        ? .button("Cancel") { self.debug?.show(.install, animated: false, on: self) } : .busy(label)
      return (.init(status: .init(indicator: .spinner, label: label), header: .heading(heading),
                    bodyText: detail, progress: detail == nil ? progress : nil), .init(primary: primary))
    }

    switch result {
    case .retry(let reason):
      return task("Setup", "Check installation", reason, retryScan, tone: .danger)
    case .installError(let reason):
      let step = progress.steps.last { $0.state == .current || $0.state == .failed }
      return task("Installation failed", "Couldn’t install the engine", (step.map { $0.title + ". " } ?? "") + reason,
                  .button("Try Again", icon: .init("rotate-cw")) { self.change("install", label: "Installing") },
                  tone: .danger)
    case .blocked(let reason):
      let repair = reason.hasPrefix("Repair ") && canConfigure
      let action = LauncherPrimaryAction.button(repair ? "Repair Engine" : "Try Again",
                                                 icon: .init(repair ? "arrow-right" : "rotate-cw")) {
        if repair { self.change("repair", label: "Repairing") } else { self.play() }
      }
      return task("Launch failed", "Couldn’t start the game", reason, action, tone: .danger, secondary: maintenance)
    case .fixed:
      return task("Repair complete", "Engine repaired", "The engine and launcher hook are ready. Your settings and player data are unchanged.",
                  play, tone: .good, secondary: maintenance)
    case .broken(let reason):
      return task("Repair failed", "Couldn’t repair the engine", reason,
                  .button("Try Again", icon: .init("rotate-cw")) { self.change("repair", label: "Repairing") },
                  tone: .danger, secondary: maintenance)
    case .settingsError(let reason):
      return task("Settings unreadable", "Couldn’t read your settings", reason,
                  retryScan, tone: .danger, secondary: maintenance)
    case nil: break
    }

    if status["official_app"] == "missing", ["none", "legacy", "arm64"].contains(status["generation"] ?? "") {
      return task("Setup required", "Official SWTOR app not found",
                  "Install the Mac app from swtor.com and open it once. Then check again here.",
                  .button("Get SWTOR", icon: .init("external-link")) {
        if let debug = self.debug { debug.show(.install, animated: false, on: self); return }
        NSWorkspace.shared.open(URL(string: "https://www.swtor.com/download")!)
      }, secondary: .init(title: "Check Again") { self.refresh(interactive: true) })
    }

    switch status["generation"] {
    case "legacy":
      let upgrade = "Upgrade to " + SWTORApp.version
      return task("Previous installation", upgrade, "Bring your existing settings and player data over to the new engine.",
                  .button(upgrade, icon: .init("circle-arrow-up")) { self.change("migrate", label: "Upgrading") })
    case "none":
      return task("Setup", "Install SWTOR on Mac", "The official app is ready. Install the engine and set up the launcher to play.",
                  .button("Install", icon: .init("download")) { self.change("install", label: "Installing") })
    case "arm64":
      if status["engine_sync"] == "needs_repair" {
        return task("Engine update required", "Repair the engine",
                    "The installed engine is out of sync with this version of SWTOR on Mac. Repair the engine before playing; your settings and player data stay intact.",
                    .button("Repair Engine", icon: .init("arrow-right")) { self.change("repair", label: "Repairing") },
                    tone: .warning, secondary: maintenance)
      }
      if status["hook_state"] == "missing" {
        return task("Hook missing", "Repair the Launcher Hook",
                    "A launcher update replaced the launcher hook. Repair it to play through SWTOR on Mac.",
                    .button("Repair Engine", icon: .init("arrow-right")) { self.change("repair", label: "Repairing") },
                    tone: .warning, secondary: maintenance)
      }
      return (.init(status: .init(label: offeredVersion == nil ? "Ready" : "Update available",
                                  tone: offeredVersion == nil ? .good : .warning),
                    header: .logo, pinnedContent: AnyView(renderer)), .init(primary: play))
    default:
      return task("Setup", "Check installation", "The launcher couldn’t read the installation status.", retryScan, tone: .danger)
    }
  }

  private var updateAction: LauncherSecondaryAction? {
    guard supported, let version = offeredVersion else { return nil }
    return LauncherSecondaryAction(title: "Update to " + version) {
      if let debug = self.debug { debug.show(.update, animated: true, on: self) }
      else { self.updater.check() }
    }
  }
}

extension SWTORLauncherModel {
  static func preview(_ preview: SWTORPreview) -> SWTORLauncherModel {
    let model = SWTORLauncherModel(version: preview == .unsupported ? "26" : "27", persistPreferences: false)
    applyPreview(preview, to: model)
    return model
  }

  private static func applyPreview(_ preview: SWTORPreview, to model: SWTORLauncherModel) {
    model.status = ["generation": "arm64"]
    if model.values.isEmpty {
      model.values = ["renderer": preview == .readyDX12 ? "dx12" : "dx9", "vsync": "1", "native_fullscreen": "1",
                      "fps_limit": "60", "fps_limit_battery": "1", "retina": "1", "game_mode": "1",
                      "overlay": "1", "overlay_lines": "fps,frametime,draws,version", "overlay_position": "top-right",
                      "overlay_x": "-20", "overlay_y": "20",
                      "physical_keyboard": "1", "mouse_look_speed": "1", "cursor_size": "1"]
    }
    if let debug = model.debug {
      if preview == .readyDX9 || preview == .readyDX12 { model.values["renderer"] = preview == .readyDX9 ? "dx9" : "dx12" }
      if preview == .rollbackAsk || preview == .legacyTools { debug.legacy = true }
      if debug.legacy { model.status["legacy"] = "1" }
    }
    func progress(_ operation: LauncherOperation, _ steps: [String], _ step: Int, _ fraction: Double) {
      model.busy = operation
      model.progress = .init(fraction: fraction, detail: "Step \(step) of \(steps.count)",
                             steps: steps.enumerated().map { index, title in
        .init(id: String(index), title: title, state: index + 1 == step ? .current : index < step ? .done : .pending)
      })
    }
    switch preview {
    case .scan: model.busy = .checking
    case .missing: model.status = ["generation": "none", "official_app": "missing"]
    case .retry: model.result = .retry("The launcher couldn’t read the installation status. Try checking again.")
    case .install: model.status = ["generation": "none", "official_app": "present"]
    case .installing:
      progress(.installing, ["Check the official app", "Download the engine", "Prepare the prefix",
                             "Install the launcher hook"], 3, 0.54)
    case .installError: model.result = .installError("The engine download was interrupted. Check your connection and try again.")
    case .legacy: model.status = ["generation": "legacy"]
    case .upgrade:
      progress(.upgrading, ["Back up the previous installation", "Import settings and player data",
                            "Install the launcher hook"], 2, 0.42)
    case .starting: model.busy = .starting
    case .shaders, .minimumShaders:
      model.busy = .starting
      if model.debug == nil { model.skipFile = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
      model.progress = .init(fraction: 0.5, detail: "Optimizing shaders (125/250)", steps: [
        .init(id: "verify", title: "Installation verified", state: .done),
        .init(id: "shaders", title: "Optimizing shaders...", state: .current),
      ])
    case .running, .runningSettings:
      model.session = .init(elapsedText: "01:24:36")
      if preview == .runningSettings { model.openSettings() }
    case .blocked: model.result = .blocked("Repair the engine before trying again.")
    case .graphics, .input, .maintenance: model.openSettings(tab: preview.rawValue)
    case .minimumGraphics: model.openSettings()
    case .launcher: model.openSettings(tab: "settings-launcher")
    case .social: model.navigation.openDrawer(.social, from: .topSocial)
    case .legal, .license:
      model.navigation.openDrawer(.legal, from: .footerLegal)
      if preview == .license { model.navigation.openLicense("swtor") }
    case .patch: model.navigation.openDrawer(.patchNotes, from: .stagePatchNotes)
    case .collecting, .legacyTools, .resetAsk, .uninstallAsk, .rollbackAsk:
      model.openSettings(tab: SWTORPreview.maintenance.rawValue)
      if preview == .legacyTools || preview == .rollbackAsk { model.status["legacy"] = "1" }
      if preview == .collecting { model.busy = .collectingLogs }
      let actions: [SWTORPreview: String] = [.resetAsk: "Reset Prefix", .uninstallAsk: "Uninstall",
                                            .rollbackAsk: "Roll back to 0.1.x"]
      if let id = actions[preview], let action = model.snapshot.settings.tabs.last(where: { $0.id == SWTORPreview.maintenance.rawValue })?
          .sections.flatMap(\.rows).first(where: { $0.id == id }), case .action(_, _, let tap) = action.kind {
        tap()
      }
    case .repair: progress(.repairing, ["Check engine components", "Verify settings and prefix", "Restore the launcher hook"], 2, 0.5)
    case .fixed: model.result = .fixed
    case .broken: model.result = .broken("The launcher couldn’t read your settings. Try again or collect logs in Maintenance.")
    case .reset: progress(.resettingPrefix, ["Save player data", "Prepare a fresh prefix", "Restore player data"], 2, 0.48)
    case .rollback: progress(.rollingBack, ["Check the previous installation", "Restore the launcher hook", "Restore settings"], 3, 0.78)
    case .remove: progress(.uninstalling, ["Restore the official launcher", "Remove the engine", "Remove launcher settings"], 3, 0.7)
    case .offer: model.offeredVersion = "0.3.0"
    case .later:
      model.sessionChanged(.init(elapsedText: "01:24:36"))
      model.offeredVersion = "0.3.0"
      if model.debug != nil { model.waitingVersion = "0.3.0" }
      else { _ = model.updater.postpone(version: "0.3.0") {} }
    case .check, .restart, .update, .updated, .current, .offline: model.previewUpdate = preview
    case .ready, .readyDX9, .readyDX12, .unsupported, .minimum: break
    }
    if model.previewReleases == nil && (model.debug != nil || preview == .patch) {
      let url = LauncherProfile.swtor.releasesFallbackURL
      let entry = LauncherReleaseEntry(id: "sample", tagName: "v0.1.18.1", version: "0.1.18.1",
                                       title: "SWTOR on Mac 0.1.18.1", url: url,
                                       blocks: LauncherReleaseMarkdownParser.parse("## DirectX 9\nI fixed blocky patches with Anti-Aliasing on High or Very High."))
      model.previewReleases = .init(state: .loaded(entries: [entry]), installedVersion: SWTORApp.version, githubURL: url)
    }
  }
}

extension SWTORLauncherModel {
  func runDebugFlow(_ flow: SWTORDebugFlow) {
    guard let debug else { return }
    debug.show(flow.first, animated: true, on: self)
    if flow == .logs { showLogOptions = true }
  }

  func setDebugRenderer(_ renderer: String) {
    guard debug != nil else { return }
    values["renderer"] = renderer
  }

  func setDebugLegacy(_ enabled: Bool) {
    guard let debug else { return }
    debug.legacy = enabled
    status["legacy"] = enabled ? "1" : "0"
  }

  func loadPreview(_ screen: SWTORPreview) {
    guard let debug else { return }
    navigation.closeDrawer()
    showLogOptions = false
    modal = nil
    busy = nil
    session = nil
    sessionStart = nil
    sessionTargetTitle = nil
    result = nil
    settingsError = nil
    progress = .init()
    offeredVersion = nil
    waitingVersion = nil
    previewUpdate = nil
    supported = screen != .unsupported
    Self.applyPreview(screen, to: self)
    if debug.active {
      if screen == .running {
        session = .init(elapsedText: "00:00:00")
        sessionStart = Date()
      }
      updateDebugProgress(screen, fraction: 0)
    }
  }

  func updateDebugProgress(_ screen: SWTORPreview, fraction: Double) {
    guard debug != nil else { return }
    if screen == .shaders {
      let count = Int((fraction * 1155).rounded())
      progress = .init(fraction: fraction, detail: "Optimizing shaders (\(count)/1155)", steps: progress.steps)
      return
    }
    let titles: [String]
    switch screen {
    case .installing: titles = ["Download the engine", "Verify the download", "Configure the prefix", "Install the launcher hook"]
    case .update: titles = ["Download update", "Verify signature", "Prepare to restart"]
    case .collecting: titles = ["Gather diagnostics", "Prepare archive"]
    default: titles = progress.steps.map(\.title)
    }
    guard !titles.isEmpty else { return }
    let index = min(Int(fraction * Double(titles.count)), titles.count - 1)
    progress = .init(fraction: fraction, detail: titles[index], steps: titles.enumerated().map { i, title in
      .init(id: String(i), title: title, state: i < index || fraction == 1 ? .done : i == index ? .current : .pending)
    })
  }

  var debugLogProgress: String? {
    guard debug != nil, collectingLogs, let fraction = progress.fraction else { return nil }
    return (progress.detail ?? "Collecting logs") + " · " + String(Int(fraction * 100)) + "%"
  }

  func finishDebugLogs() {
    guard let debug else { return }
    let detail = debug.recipes ? "I included DX9 pipeline recipes." : "I left out DX9 pipeline recipes."
    modal = .init(title: "Logs collected", body: .message(detail + " This simulation created no files."),
                  primaryAction: .init(title: "Done") { [weak self] in self?.modal = nil },
                  onDismiss: { [weak self] in self?.modal = nil })
  }
}
