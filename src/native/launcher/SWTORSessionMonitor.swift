import AppKit

@MainActor
final class SWTORSessionMonitor: NSObject {
  struct ProcInfo: Equatable, Sendable {
    let name: String?
    let prefix: String?
  }

  struct AppCandidate: Sendable {
    let pid: pid_t
    let bundleID: String?
    let executablePath: String?
    let bundleName: String?
    let isRegular: Bool
    let isKnownOfficial: Bool
  }

  struct ScanResult: Equatable, Sendable {
    let gamePID: pid_t?
    let gamePrefix: String?
    let officialPID: pid_t?
    let receipt: SWTORHandoff.Receipt?
    let receiptModified: Date?
    let wineLive: Bool
  }

  private var applications: NSKeyValueObservation?
  private var target: NSRunningApplication?
  private var session = SWTORSessionState()
  private var tracker = SWTORSessionTracker()
  private(set) var focusGeneration = 0
  private var poll: Task<Void, Never>?
  private var scanTask: Task<Void, Never>?
  private var scanGeneration: UInt64 = 0
  private var launchAttempt: UInt64 = 0
  private var official: NSRunningApplication?
  private var lastReportedFailureReceiptDate: Date?
  private var failedOfficialPID: pid_t?
  private let prefix = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/SWTOR on Mac/prefix-arm64")
  private let receipt = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/SWTOR on Mac/launch-receipt.txt")
  var onUpdate: (SWTORSessionTracker.Event) -> Void = { _ in }

  func observe() {
    guard ProcessInfo.processInfo.environment["SWTOR_ON_MAC_ROOT", default: ""].isEmpty else { return }
    let workspace = NSWorkspace.shared
    for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                 NSWorkspace.didActivateApplicationNotification] {
      workspace.notificationCenter.addObserver(self, selector: #selector(workspaceChanged(_:)), name: name, object: nil)
    }
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(wineWillActivate(_:)), name: .init("WineAppWillActivateNotification"),
      object: nil, suspensionBehavior: .deliverImmediately)
    NotificationCenter.default.addObserver(self, selector: #selector(workspaceChanged(_:)),
                                           name: NSApplication.didBecomeActiveNotification, object: nil)
    // Workspace can omit termination notifications for accessory apps.
    applications = workspace.observe(\.runningApplications) { [weak self] _, _ in
      Task { @MainActor in self?.refresh() }
    }
    refresh()
  }

  deinit {
    poll?.cancel()
    scanTask?.cancel()
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    DistributedNotificationCenter.default().removeObserver(self)
    NotificationCenter.default.removeObserver(self)
  }

  func openLauncher(_ url: URL, focus: Int) async throws {
    launchAttempt &+= 1
    let attempt = launchAttempt
    scanGeneration &+= 1
    scanTask?.cancel()
    scanTask = nil
    failedOfficialPID = nil
    session = SWTORSessionState(handoff: .init(now: Date()))
    if focus != focusGeneration { session.handoff?.activated(.other) }
    if let event = tracker.beginStarting() { onUpdate(event) }
    recordActivation(NSWorkspace.shared.frontmostApplication)
    do {
      let configuration = NSWorkspace.OpenConfiguration()
      configuration.activates = NSApp.isActive && session.handoff?.focusPending == true
      let app = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
      guard attempt == launchAttempt else { return }
      if alive(app) {
        official = app
        if session.handoff == nil, target == nil {
          var resumed = SWTORHandoff(now: Date())
          resumed.activated(.other)
          session = SWTORSessionState(handoff: resumed)
          if let event = tracker.beginStarting() { onUpdate(event) }
        }
      }
      refresh()
    } catch {
      guard attempt == launchAttempt else { throw error }
      finishHandoff()
      if target == nil, let event = tracker.apply(action: nil, pid: nil, kind: nil, launchDate: nil, title: nil, now: Date()) {
        onUpdate(event)
      }
      throw error
    }
  }

  private func pollHandoff() {
    guard poll == nil else { return }
    // A policy change from accessory to regular need not change runningApplications.
    poll = Task { [weak self] in
      while !Task.isCancelled {
        let delay: Duration = self?.official == nil ? .milliseconds(250) : .seconds(1)
        do { try await Task.sleep(for: delay) } catch { return }
        self?.refresh()
      }
    }
  }

  private func finishHandoff() {
    poll?.cancel()
    poll = nil
    session.handoff = nil
    official = nil
  }

  @objc private func wineWillActivate(_ note: Notification) {
    guard session.handoff != nil, let number = note.userInfo?["ActivatingAppPID"] as? NSNumber,
          let pid = pid_t(exactly: number), pid > 0 else { return }
    let path = note.userInfo?["ActivatingAppPrefix"] as? String ?? ""
    session.handoff?.requested(pid: pid, prefix: path, expected: prefix)
    refresh()
  }

  @objc private func workspaceChanged(_ notification: Notification) {
    if notification.name == NSWorkspace.didActivateApplicationNotification {
      let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
      if owner(app) == .other { focusGeneration += 1 }
      recordActivation(app)
    }
    refresh()
  }

  private func isOfficial(_ app: NSRunningApplication) -> Bool {
    app == official || Self.isOfficialCandidate(bundleID: app.bundleIdentifier,
                                                executable: app.executableURL?.path,
                                                bundleName: app.bundleURL?.lastPathComponent)
  }

  nonisolated private static func isOfficialCandidate(bundleID: String?, executable: String?, bundleName: String?) -> Bool {
    isLauncher(bundleID: bundleID, executable: executable) || bundleName == "Star Wars - The Old Republic.app"
  }

  private func owner(_ app: NSRunningApplication?) -> SWTORHandoff.Owner {
    guard let app else { return .unknown }
    if app == .current { return .launcher }
    if let target, app == target, tracker.active?.kind == .game { return .game }
    if Self.isKnownGameBundle(app.bundleIdentifier) || Self.isSwtorExe(app.executableURL?.path ?? "") { return .game }
    return isOfficial(app) ? .official : .other
  }

  private func recordActivation(_ app: NSRunningApplication?) {
    guard session.handoff?.focusPending == true else { return }
    let front = owner(app)
    session.handoff?.activated(front)
    if session.handoff?.focusPending == false { NSLog("Startup owner=\(front) result=focus released") }
  }

  var isObserving: Bool { applications != nil }

  func refresh() {
    _ = startScan()
  }

  @discardableResult
  private func startScan() -> Task<Void, Never>? {
    guard applications != nil else { return nil }
    let workspace = NSWorkspace.shared
    let knownOfficialPID = official.flatMap { alive($0) ? $0.processIdentifier : nil }
    let candidates: [AppCandidate] = workspace.runningApplications.compactMap { app in
      let pid = app.processIdentifier
      guard !app.isTerminated, pid > 0 else { return nil }
      return AppCandidate(
        pid: pid,
        bundleID: app.bundleIdentifier,
        executablePath: app.executableURL?.path,
        bundleName: app.bundleURL?.lastPathComponent,
        isRegular: app.activationPolicy == .regular,
        isKnownOfficial: pid == knownOfficialPID
      )
    }
    let receiptURL = receipt
    let receiptSince = session.receiptSince
    let minFailureDate = lastReportedFailureReceiptDate
    let expectedPrefix = prefix
    scanGeneration &+= 1
    let generation = scanGeneration
    scanTask?.cancel()
    let task = Task.detached(priority: .userInitiated) {
      let result = Self.inspectProcesses(
        candidates: candidates,
        expectedPrefix: expectedPrefix,
        receiptURL: receiptURL,
        receiptSince: receiptSince,
        minFailureDate: minFailureDate
      )
      await MainActor.run { [weak self] in
        self?.applyScan(result, generation: generation)
      }
    }
    scanTask = task
    return task
  }

  nonisolated static func inspectProcesses(
    candidates: [AppCandidate],
    expectedPrefix: URL,
    receiptURL: URL,
    receiptSince: Date?,
    minFailureDate: Date?,
    isAlive: (pid_t) -> Bool = pidAlive,
    readProcInfo: (pid_t) -> ProcInfo? = arguments
  ) -> ScanResult {
    var evidence: SWTORHandoff.Receipt?
    var evidenceDate: Date?
    if let since = receiptSince, let found = SWTORHandoff.Receipt.readWithDate(receiptURL, since: since) {
      if found.receipt.isFailed, let minFailureDate, found.modified <= minFailureDate {
        evidence = nil
      } else {
        evidence = found.receipt
        evidenceDate = found.modified
      }
    }
    var winePID: pid_t?
    if case .passed(let pid) = evidence { winePID = pid }
    let wineLive = winePID.map { isAlive($0) } ?? false

    var gamePID: pid_t?
    var gamePrefix: String?
    var officialPID: pid_t?
    for candidate in candidates where isAlive(candidate.pid) {
      var cachedInfo: ProcInfo?
      var loadedInfo = false
      func procInfo() -> ProcInfo? {
        if !loadedInfo {
          cachedInfo = readProcInfo(candidate.pid)
          loadedInfo = true
        }
        return cachedInfo
      }
      func prefixAllowed(requireMatch: Bool) -> Bool {
        if let procPrefix = procInfo()?.prefix {
          return matchesPrefix(procPrefix, expected: expectedPrefix)
        }
        return !requireMatch
      }
      if isGame(bundleID: candidate.bundleID, executable: candidate.executablePath, argument: procInfo()?.name) {
        let needsPrefix = isEngineWineLoader(candidate.executablePath)
          && !isKnownGameBundle(candidate.bundleID)
          && !isSwtorExe(candidate.executablePath ?? "")
        if prefixAllowed(requireMatch: needsPrefix) {
          gamePID = candidate.pid
          gamePrefix = procInfo()?.prefix
          if candidate.isRegular { break }
        }
      } else if candidate.pid == winePID, candidate.isRegular {
        if prefixAllowed(requireMatch: false) {
          gamePID = candidate.pid
          gamePrefix = procInfo()?.prefix
        }
      } else if candidate.isKnownOfficial || isOfficialCandidate(
        bundleID: candidate.bundleID, executable: candidate.executablePath, bundleName: candidate.bundleName
      ) {
        officialPID = candidate.pid
      }
    }
    return ScanResult(
      gamePID: gamePID,
      gamePrefix: gamePrefix,
      officialPID: officialPID,
      receipt: evidence,
      receiptModified: evidenceDate,
      wineLive: wineLive
    )
  }

  private func applyScan(_ result: ScanResult, generation: UInt64) {
    guard !Task.isCancelled, scanGeneration == generation else { return }
    let workspace = NSWorkspace.shared
    let running = workspace.runningApplications
    var appsByPID = [pid_t: NSRunningApplication]()
    appsByPID.reserveCapacity(running.count)
    for app in running where !app.isTerminated && app.processIdentifier > 0 {
      appsByPID[app.processIdentifier] = app
    }

    var launcher = result.officialPID.flatMap { appsByPID[$0] }.flatMap { alive($0) ? $0 : nil }
      ?? official.flatMap { alive($0) ? $0 : nil }
    let game = result.gamePID.flatMap { appsByPID[$0] }.flatMap { alive($0) ? $0 : nil }

    if let failedPID = failedOfficialPID {
      if game != nil || result.receipt != nil || appsByPID[failedPID] == nil {
        failedOfficialPID = nil
      } else if launcher?.processIdentifier == failedPID {
        launcher = nil
      }
    }

    if game == nil, launcher == nil, let target, alive(target) { return }
    let now = Date()
    let action = session.refresh(
      now: now,
      official: launcher.map { $0.launchDate ?? tracker.active?.start ?? now },
      receipt: result.receipt,
      live: result.wineLive,
      game: game.map { $0.activationPolicy == .regular ? .regular : .accessory }
    )
    if session.handoff != nil {
      official = launcher
      recordActivation(workspace.frontmostApplication)
      pollHandoff()
    } else if poll != nil || official != nil {
      finishHandoff()
    }

    switch action {
    case .keep:
      if let target, !alive(target) {
        self.target = nil
        tracker.clearDeadTargetIfNeeded(alive: false)
      }
      return
    case .official:
      guard let launcher else { return }
      target = launcher
      let title = launcher.localizedName ?? "Official Launcher"
      if let event = tracker.apply(action: .official, pid: launcher.processIdentifier, kind: .official,
                                   launchDate: launcher.launchDate, title: title, now: now) {
        onUpdate(event)
      }
    case .game:
      guard let game else { return }
      target = game
      let title = game.localizedName ?? "Star Wars: The Old Republic"
      if let event = tracker.apply(action: .game, pid: game.processIdentifier, kind: .game,
                                   launchDate: game.launchDate, title: title, now: now) {
        onUpdate(event)
      }
      guard session.handoff != nil else { return }
      if game.isActive { recordActivation(game) }
      if session.handoff?.focusPending == true {
        let pid = game.processIdentifier
        let front = owner(workspace.frontmostApplication)
        if session.handoff?.takeFocus(pid: pid, regularGame: alive(game) && game.activationPolicy == .regular,
                                      prefix: result.gamePrefix, expected: prefix, owner: front, active: NSApp.isActive) == true,
           NSApp.isActive {
          NSApp.yieldActivation(to: game)
          let accepted = NSApp.isActive && game.activate(from: .current, options: [])
          NSLog("Startup owner=launcher result=yield accepted=\(accepted) pid=\(pid)")
        }
      }
      if session.handoff?.focusPending == false { finishHandoff() }
    case .failed(let reason):
      if let modified = result.receiptModified { lastReportedFailureReceiptDate = modified }
      failedOfficialPID = launcher?.processIdentifier
      finishHandoff()
      target = nil
      if let event = tracker.apply(action: .failed(reason), pid: nil, kind: nil, launchDate: nil, title: nil, now: now) {
        onUpdate(event)
      }
    case nil:
      target = nil
      if let event = tracker.apply(action: nil, pid: nil, kind: nil, launchDate: nil, title: nil, now: now) {
        onUpdate(event)
      }
    }
  }

  private func alive(_ app: NSRunningApplication) -> Bool {
    !app.isTerminated && Self.pidAlive(app.processIdentifier)
  }

  nonisolated private static func pidAlive(_ pid: pid_t) -> Bool {
    pid > 0 && (kill(pid, 0) == 0 || errno == EPERM)
  }

  private func activateTargetIfAlive() -> Bool {
    guard let app = target, alive(app) else { return false }
    if session.finishOnShow { finishHandoff() }
    app.unhide()
    if NSApp.isActive { NSApp.yieldActivation(to: app) }
    return app.activate() || alive(app)
  }

  func show() -> Bool {
    if activateTargetIfAlive() { return true }
    if let target, !alive(target) {
      self.target = nil
      tracker.clearDeadTargetIfNeeded(alive: false)
    }
    refresh()
    return session.handoff != nil
  }

  func showOrRescan() async -> Bool {
    if activateTargetIfAlive() { return true }
    if let target, !alive(target) {
      self.target = nil
      tracker.clearDeadTargetIfNeeded(alive: false)
    }
    var pending = startScan()
    while let task = pending {
      let awaitedGeneration = scanGeneration
      await task.value
      guard !Task.isCancelled else { break }
      if scanGeneration == awaitedGeneration { break }
      pending = scanTask
    }
    if activateTargetIfAlive() { return true }
    return session.handoff != nil
  }

  nonisolated static func isLauncher(bundleID: String?, executable: String?) -> Bool {
    bundleID == "com.bioware.starwars-theoldrepubliclauncher" || bundleID == "com.solidstatenetworks.host"
      || executable?.hasSuffix("/Star Wars - The Old Republic Launcher") == true
  }

  nonisolated private static func isKnownGameBundle(_ bundleID: String?) -> Bool {
    bundleID == "cz.jandrly.swtoronmac.swtor" || bundleID == "cz.jandrly.swtoronmac.game"
  }

  nonisolated static func matchesPrefix(_ path: String, expected: URL) -> Bool {
    path.hasPrefix("/") && URL(fileURLWithPath: path).resolvingSymlinksInPath().path == expected.resolvingSymlinksInPath().path
  }

  nonisolated private static func baseName(_ path: String) -> String {
    String(path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last ?? "").lowercased()
  }

  nonisolated private static func isWineLoader(_ path: String) -> Bool {
    ["wine", "wine64", "wine-preloader", "wine64-preloader"].contains(baseName(path))
  }

  nonisolated private static func isEngineWineLoader(_ path: String?) -> Bool {
    guard let path, path.contains("/engine-arm64/") else { return false }
    return isWineLoader(path)
  }

  nonisolated private static func isStartExe(_ path: String) -> Bool {
    let name = baseName(path)
    return name == "start" || name == "start.exe"
  }

  nonisolated private static let startNoArgFlags: Set<String> = [
    "/unix", "/exec", "/wait", "/w", "/b", "/i", "/min", "/max",
    "/low", "/normal", "/high", "/realtime", "/abovenormal", "/belownormal",
    "/separate", "/shared", "/progidopen", "/?", "/help",
  ]

  nonisolated private static let startValueFlags: Set<String> = [
    "/d", "/node", "/affinity", "/machine",
  ]

  nonisolated static func isGame(bundleID: String?, executable: String?, argument: @autoclosure () -> String?) -> Bool {
    if isKnownGameBundle(bundleID) { return true }
    guard let path = executable, !path.isEmpty else { return false }
    if isSwtorExe(path) { return true }
    if path.contains("/winetemp-") {
      if isSwtorExe(URL(fileURLWithPath: path).resolvingSymlinksInPath().path) { return true }
    } else {
      guard isEngineWineLoader(path) else { return false }
    }
    return isSwtorExe(argument() ?? "")
  }

  nonisolated static func isSwtorExe(_ path: String) -> Bool {
    let name = baseName(path)
    return name == "swtor.exe" || name == "swtor_rc2.exe"
  }

  // KERN_PROCARGS2 packs argc, a padded executable path, argv and the environment.
  nonisolated static func parseProcArgs2(_ buf: [UInt8]) -> ProcInfo? {
    enum ArgState { case initial, afterLoader, afterLoaderDash, afterStart, skipStartValue, done }
    let size = buf.count
    guard size > MemoryLayout<Int32>.size else { return nil }
    var i = MemoryLayout<Int32>.size
    while i < size, buf[i] != 0 { i += 1 }
    while i < size, buf[i] == 0 { i += 1 }
    let argc = Int(buf.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
    guard argc > 0, argc <= size - i else { return nil }
    var state = ArgState.initial
    var guest: String?
    for _ in 0..<argc {
      let argStart = i
      while i < size, buf[i] != 0 { i += 1 }
      guard i < size else { return nil }
      if state == .done {
        i += 1
        continue
      }
      if state == .skipStartValue {
        state = .afterStart
        i += 1
        continue
      }
      let arg = String(decoding: buf[argStart..<i], as: UTF8.self)
      switch state {
      case .initial:
        if isWineLoader(arg) || (arg.contains("/winetemp-") && !baseName(arg).hasSuffix(".exe")) {
          state = .afterLoader
        } else if isStartExe(arg) {
          state = .afterStart
        } else {
          guest = arg
          state = .done
        }
      case .afterLoader:
        if isWineLoader(arg) {
          break
        } else if arg == "--" {
          state = .afterLoaderDash
        } else if arg.hasPrefix("-") {
          state = .done
        } else if isStartExe(arg) {
          state = .afterStart
        } else {
          guest = arg
          state = .done
        }
      case .afterLoaderDash:
        if isStartExe(arg) {
          state = .afterStart
        } else {
          guest = arg
          state = .done
        }
      case .afterStart:
        let lower = arg.lowercased()
        if startValueFlags.contains(lower) {
          state = .skipStartValue
        } else if startNoArgFlags.contains(lower) {
          break
        } else {
          guest = arg
          state = .done
        }
      case .skipStartValue, .done:
        break
      }
      i += 1
    }
    let key = "WINEPREFIX=".utf8
    var prefix: String?
    for field in buf[i..<size].split(separator: 0) where field.starts(with: key) {
      prefix = String(decoding: field.dropFirst(key.count), as: UTF8.self)
      break
    }
    return ProcInfo(name: guest, prefix: prefix)
  }

  nonisolated static func arguments(_ pid: pid_t) -> ProcInfo? {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 0
    guard pid > 0, sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
    var buf = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0 else { return nil }
    return parseProcArgs2(size == buf.count ? buf : Array(buf.prefix(size)))
  }
}
