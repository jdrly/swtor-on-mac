import AppKit

@MainActor
final class SWTORSessionMonitor: NSObject {
  private var applications: NSKeyValueObservation?
  private var clock: Task<Void, Never>?
  private var start: Date?
  private var target: NSRunningApplication?
  var changed: (LauncherSessionBlock?) -> Void = { _ in }

  func observe() {
    guard ProcessInfo.processInfo.environment["SWTOR_ON_MAC_ROOT", default: ""].isEmpty else { return }
    let workspace = NSWorkspace.shared
    for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                 NSWorkspace.didActivateApplicationNotification] {
      workspace.notificationCenter.addObserver(self, selector: #selector(workspaceChanged(_:)), name: name, object: nil)
    }
    // Workspace can omit termination notifications for accessory apps.
    applications = workspace.observe(\.runningApplications) { [weak self] _, _ in
      Task { @MainActor in self?.refresh() }
    }
    refresh()
  }

  @objc private func workspaceChanged(_ notification: Notification) { refresh() }

  func refresh() {
    guard applications != nil else { return }
    var launcher: NSRunningApplication?
    for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
      let path = app.executableURL?.path
      if Self.isGame(bundleID: app.bundleIdentifier, executable: path, pid: app.processIdentifier), alive(app) {
        update(app)
        return
      }
      if Self.isLauncher(bundleID: app.bundleIdentifier, executable: path) ||
          app.bundleURL?.lastPathComponent == "Star Wars - The Old Republic.app" {
        if alive(app) { launcher = app }
      }
    }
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
      app.unhide()
      NSApp.yieldActivation(to: app)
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
    let seconds = max(0, Int(-start.timeIntervalSinceNow))
    changed(.init(elapsedText: String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)))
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
    return isSwtorExe(resolved(path)) || isSwtorExe(argv0(pid) ?? "")
  }

  nonisolated static func isSwtorExe(_ path: String) -> Bool {
    let name = path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last?.lowercased()
    return name == "swtor.exe" || name == "swtor_rc2.exe"
  }

  nonisolated static func resolved(_ path: String) -> String {
    URL(fileURLWithPath: path).resolvingSymlinksInPath().path
  }

  // the process's argv[0] as ps shows it (KERN_PROCARGS2: argc, the executable path, then argv)
  nonisolated static func argv0(_ pid: pid_t) -> String? {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 0
    guard pid > 0, sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
    var buf = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0 else { return nil }
    var i = MemoryLayout<Int32>.size
    while i < size, buf[i] != 0 { i += 1 }
    while i < size, buf[i] == 0 { i += 1 }
    let start = i
    while i < size, buf[i] != 0 { i += 1 }
    return i > start ? String(decoding: buf[start..<i], as: UTF8.self) : nil
  }
}
