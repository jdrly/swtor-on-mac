import AppKit

@MainActor
final class SWTORSessionMonitor: NSObject {
  private var applications: NSKeyValueObservation?
  private var clock: Task<Void, Never>?
  private var start: Date?
  private var target: NSRunningApplication?
  private var handoff: SWTORHandoff?
  private(set) var focusGeneration = 0
  private var poll: Task<Void, Never>?
  private var official: NSRunningApplication?
  private let prefix = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/SWTOR on Mac/prefix-arm64")
  private let receipt = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/SWTOR on Mac/launch-receipt.txt")
  var changed: (LauncherSessionBlock?) -> Void = { _ in }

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
    clock?.cancel()
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    DistributedNotificationCenter.default().removeObserver(self)
    NotificationCenter.default.removeObserver(self)
  }

  func openLauncher(_ url: URL, focus: Int) async throws {
    handoff = .init(now: Date())
    if focus != focusGeneration { handoff?.activated(.other) }
    changed(.init(elapsedText: "", active: false))
    recordActivation(NSWorkspace.shared.frontmostApplication)
    do {
      let configuration = NSWorkspace.OpenConfiguration()
      configuration.activates = NSApp.isActive && handoff?.focusPending == true
      let app = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
      guard handoff != nil else { return }
      official = app
    } catch {
      finishHandoff()
      throw error
    }
    refresh()
    guard handoff != nil else { return }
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
    handoff = nil
    official = nil
    if target == nil { changed(nil) }
  }

  @objc private func wineWillActivate(_ note: Notification) {
    guard handoff != nil, let number = note.userInfo?["ActivatingAppPID"] as? NSNumber,
          let pid = pid_t(exactly: number), pid > 0 else { return }
    let path = note.userInfo?["ActivatingAppPrefix"] as? String ?? ""
    handoff?.requested(pid: pid, prefix: path, expected: prefix)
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
    app == official || Self.isLauncher(bundleID: app.bundleIdentifier, executable: app.executableURL?.path)
      || app.bundleURL?.lastPathComponent == "Star Wars - The Old Republic.app"
  }

  private func owner(_ app: NSRunningApplication?) -> SWTORHandoff.Owner {
    guard let app else { return .unknown }
    if app == .current { return .launcher }
    if Self.isGame(bundleID: app.bundleIdentifier, executable: app.executableURL?.path, pid: app.processIdentifier) {
      return .game
    }
    return isOfficial(app) ? .official : .other
  }

  private func recordActivation(_ app: NSRunningApplication?) {
    guard handoff?.focusPending == true else { return }
    let front = owner(app)
    handoff?.activated(front)
    if handoff?.focusPending == false { NSLog("Startup owner=\(front) result=focus released") }
  }

  func refresh() {
    guard applications != nil else { return }
    let workspace = NSWorkspace.shared
    var launcher = official.flatMap { alive($0) ? $0 : nil }
    var game: NSRunningApplication?
    let evidence = handoff.flatMap { SWTORHandoff.Receipt.read(receipt, since: $0.began) }
    var winePID: pid_t?
    if case .passed(let pid) = evidence { winePID = pid }
    for app in workspace.runningApplications where !app.isTerminated {
      let pid = app.processIdentifier
      if Self.isGame(bundleID: app.bundleIdentifier, executable: app.executableURL?.path, pid: pid), alive(app) {
        game = app
        if app.activationPolicy == .regular { break }
      } else if pid == winePID, app.activationPolicy == .regular, alive(app) {
        game = app
      } else if isOfficial(app), alive(app) { launcher = app }
    }
    if handoff != nil {
      official = launcher
      recordActivation(workspace.frontmostApplication)
      let live = winePID.map { kill($0, 0) == 0 || errno == EPERM } ?? false
      let waiting = handoff?.waiting(now: Date(), official: launcher != nil && game == nil,
                                     receipt: evidence, live: live || game != nil) == true
      if let game, game.activationPolicy == .regular {
        update(game)
        if game.isActive { recordActivation(game) }
        if waiting, handoff?.focusPending == true {
          let pid = game.processIdentifier
          let path = Self.arguments(pid)?.prefix
          let front = owner(workspace.frontmostApplication)
          if handoff?.takeFocus(pid: pid, regularGame: alive(game) && game.activationPolicy == .regular,
                                prefix: path, expected: prefix, owner: front, active: NSApp.isActive) == true,
             NSApp.isActive {
            NSApp.yieldActivation(to: game)
            let accepted = NSApp.isActive && game.activate(from: .current, options: [])
            NSLog("Startup owner=launcher result=yield accepted=\(accepted) pid=\(pid)")
          }
        }
        if !waiting || handoff?.focusPending == false { finishHandoff() }
        return
      }
      if waiting && target == nil { return }
      NSLog("Startup owner=\(owner(workspace.frontmostApplication)) result=ended without a regular game")
      finishHandoff()
    }
    if let game { update(game); return }
    if let target, alive(target), launcher == nil { return }
    update(launcher)
  }

  private func alive(_ app: NSRunningApplication) -> Bool {
    let pid = app.processIdentifier
    return !app.isTerminated && pid > 0 && (kill(pid, 0) == 0 || errno == EPERM)
  }

  func show() -> Bool {
    refresh()
    if let app = target, alive(app) {
      if handoff != nil { finishHandoff() }
      app.unhide()
      if NSApp.isActive { NSApp.yieldActivation(to: app) }
      if app.activate() || alive(app) { return true }
    }
    update(nil)
    return false
  }

  func update(_ app: NSRunningApplication?) {
    target = app
    if let app {
      guard start == nil else { return }
      start = app.launchDate ?? Date()
      tick()
      clock = Task { [weak self] in
        while !Task.isCancelled {
          do { try await Task.sleep(for: .seconds(1)) } catch { return }
          guard let self else { return }
          self.tick()
        }
      }
    } else if start != nil {
      clock?.cancel()
      clock = nil
      start = nil
      changed(nil)
    }
  }

  private func tick() {
    guard let start else { return }
    changed(.init(elapsedText: SWTORMotion.elapsed(-start.timeIntervalSinceNow)))
  }

  nonisolated static func isLauncher(bundleID: String?, executable: String?) -> Bool {
    bundleID == "com.bioware.starwars-theoldrepubliclauncher" || bundleID == "com.solidstatenetworks.host"
      || executable?.hasSuffix("/Star Wars - The Old Republic Launcher") == true
  }

  nonisolated static func isGame(bundleID: String?, executable: String?, pid: pid_t) -> Bool {
    if bundleID == "cz.jandrly.swtoronmac.swtor" || bundleID == "cz.jandrly.swtoronmac.game" { return true }
    guard let path = executable, !path.isEmpty else { return false }
    if isSwtorExe(path) { return true }
    guard path.contains("/winetemp-") else { return false }
    return isSwtorExe(URL(fileURLWithPath: path).resolvingSymlinksInPath().path) || isSwtorExe(arguments(pid)?.name ?? "")
  }

  nonisolated static func isSwtorExe(_ path: String) -> Bool {
    let name = path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last?.lowercased()
    return name == "swtor.exe" || name == "swtor_rc2.exe"
  }

  // KERN_PROCARGS2 packs argc, a padded executable path, argv and the environment.
  nonisolated static func arguments(_ pid: pid_t) -> (name: String, prefix: String?)? {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 0
    guard pid > 0, sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
    var buf = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0 else { return nil }
    var i = MemoryLayout<Int32>.size
    while i < size, buf[i] != 0 { i += 1 }
    while i < size, buf[i] == 0 { i += 1 }
    let argc = Int(buf.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
    guard argc > 0, argc <= size - i else { return nil }
    let start = i
    for _ in 0..<argc {
      while i < size, buf[i] != 0 { i += 1 }
      guard i < size else { return nil }
      i += 1
    }
    let name = String(decoding: buf[start..<i].prefix { $0 != 0 }, as: UTF8.self)
    let key = "WINEPREFIX=".utf8
    for field in buf[i..<size].split(separator: 0) where field.starts(with: key) {
      return (name, String(decoding: field.dropFirst(key.count), as: UTF8.self))
    }
    return (name, nil)
  }
}
