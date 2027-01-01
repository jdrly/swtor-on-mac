import SwiftUI

@main
@MainActor
final class SWTORApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
  static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
  private static let windowAutosaveName: NSWindow.FrameAutosaveName = "SWTORLauncherWindow"
  private let model: SWTORLauncherModel
  private let terminateAction: @MainActor () -> Void
  private let revealWindowAction: (@MainActor () -> Void)?
  private let runningJobAlertAction: (@MainActor (LauncherOperation.QuitAlert) -> Void)?
  private var flows: SWTORDebugPanel?
  private var window: NSWindow?
  private var startupTask: Task<Void, Never>?
  private var windowPresented = false
  private(set) var pendingQuit = false
  private(set) var quitAlertOpen = false

  init(
    model: SWTORLauncherModel,
    onTerminate: @escaping @MainActor () -> Void = { NSApp.terminate(nil) },
    onRevealWindow: (@MainActor () -> Void)? = nil,
    onRunningJobAlert: (@MainActor (LauncherOperation.QuitAlert) -> Void)? = nil
  ) {
    self.model = model
    terminateAction = onTerminate
    revealWindowAction = onRevealWindow
    runningJobAlertAction = onRunningJobAlert
    super.init()
  }

  private convenience init(debugFlows: Bool) {
    self.init(model: SWTORLauncherModel(debugFlows: debugFlows))
  }

  static func main() throws {
    let args = Array(CommandLine.arguments.dropFirst())
    let debugFlows = args.contains("--debug-flows")
    let flags = args.filter { $0.hasPrefix("--") }
    switch debugFlows ? nil : args.first {
    case "--version" where args.count == 1: print(version)
    case "--render" where args.count == 2 && !args[1].hasPrefix("--"):
      try SWTORPreview.render(to: URL(fileURLWithPath: args[1], isDirectory: true))
    #if SWTOR_MODEL_TESTS
    case "--test-model" where args.count == 1:
      NSApplication.shared.setActivationPolicy(.prohibited)
      Task {
        do {
          try await SWTORModelTests.run()
          print("Launcher model passed")
          exit(0)
        } catch {
          FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
          exit(1)
        }
      }
      while true { _ = RunLoop.main.run(mode: .default, before: .distantFuture) }
    #endif
    case _ where flags.contains { $0 != "--debug-flows" }: exit(2)
    default:
      let app = NSApplication.shared
      let delegate = SWTORApp(debugFlows: debugFlows)
      app.delegate = delegate
      app.setActivationPolicy(.regular)
      withExtendedLifetime(delegate) { app.run() }
    }
  }

  func makeMainMenu() -> (main: NSMenu, windows: NSMenu) {
    let menu = NSMenu()
    let main = NSMenu()
    menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = main
    main.addItem(withTitle: "About SWTOR on Mac", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                 keyEquivalent: "")
    main.addItem(withTitle: "Check for Updates…", action: #selector(check), keyEquivalent: "").target = self
    main.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target = self
    main.addItem(withTitle: "Collect Logs…", action: #selector(logs), keyEquivalent: "").target = self
    main.addItem(.separator())
    main.addItem(withTitle: "Hide SWTOR on Mac", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    let hideOthers = main.addItem(withTitle: "Hide Others",
                                  action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
    hideOthers.keyEquivalentModifierMask = [.command, .option]
    main.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
    main.addItem(.separator())
    main.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    main.addItem(withTitle: "Quit SWTOR on Mac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

    let edit = NSMenu(title: "Edit")
    menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
    edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
    edit.addItem(.separator())
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

    let windowMenu = NSMenu(title: "Window")
    menu.addItem(withTitle: "Window", action: nil, keyEquivalent: "").submenu = windowMenu
    windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
    windowMenu.addItem(.separator())
    windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)),
                       keyEquivalent: "")
    return (menu, windowMenu)
  }

  func makeWindow() -> NSWindow {
    let size = NSSize(width: LauncherShellMetrics.referenceWidth, height: LauncherShellMetrics.referenceHeight)
    let window = NSWindow(contentRect: .init(origin: .zero, size: size),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.collectionBehavior = .fullScreenNone
    window.isOpaque = false
    window.backgroundColor = .clear
    window.title = "SWTOR on Mac"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none
    let toolbar = NSToolbar(identifier: "SWTORMainToolbar")
    toolbar.allowsUserCustomization = false
    toolbar.allowsDisplayModeCustomization = false
    window.toolbar = toolbar
    window.toolbarStyle = .unified
    window.contentView = NSHostingView(rootView: Root(model: model).ignoresSafeArea())
    window.contentMinSize = .init(width: LauncherShellMetrics.minimumWidth, height: LauncherShellMetrics.minimumHeight)
    window.setContentSize(size)
    window.center()
    return window
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    if Bundle.main.bundleURL.pathExtension.lowercased() == "app",
       (ProcessInfo.processInfo.environment["ONMAC_KIT_RESOURCES"] ?? "").isEmpty,
       let resources = Bundle.main.resourceURL {
      Kit.resources = resources
    }
    precondition(Kit.registerFonts(), "Missing Barlow Condensed")
    NSApp.appearance = NSAppearance(named: .darkAqua)
    if model.debug == nil {
      SWTORDockIcon(rawValue: UserDefaults.standard.string(forKey: SWTORDockIcon.key) ?? "")?.apply()
    }
    let menus = makeMainMenu()
    NSApp.mainMenu = menus.main
    NSApp.windowsMenu = menus.windows

    let window = makeWindow()
    self.window = window
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(windowKeyDidChange),
                       name: NSWindow.didBecomeKeyNotification, object: nil)
    center.addObserver(self, selector: #selector(windowKeyDidChange),
                       name: NSWindow.didResignKeyNotification, object: nil)
    updateWindowFocus()
    if let debug = model.debug {
      window.isRestorable = false
      flows = SWTORDebugPanel(model: model, debug: debug, window: window, menu: menus.main)
      flows?.arrange()
      model.start()
      presentWindow()
      return
    }
    let restored = window.setFrameUsingName(Self.windowAutosaveName)
    _ = window.setFrameAutosaveName(Self.windowAutosaveName)
    if restored { clampWindowToVisibleScreen(window) }
    model.start()
    window.layoutIfNeeded()
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    startupTask = Task { @MainActor [weak self] in
      guard let self else { return }
      await self.model.waitForStartupReady(reduceMotion: reduceMotion)
      guard !Task.isCancelled, !self.windowPresented else { return }
      self.presentWindow()
    }
  }

  private func presentWindow() {
    guard let window else { return }
    windowPresented = true
    startupTask?.cancel()
    startupTask = nil
    model.noteWindowPresented()
    window.layoutIfNeeded()
    window.makeKeyAndOrderFront(nil)
    flows?.place()
    NSApp.activate()
    model.windowVisible = window.isVisible
    updateWindowFocus()
  }

  private struct Root: View {
    @ObservedObject var model: SWTORLauncherModel
    var body: some View {
      Group {
        if model.debug != nil {
          SWTORWindow(model: model, navigation: model.navigation)
            .environment(\.openURL, OpenURLAction { _ in .discarded })
        } else {
          SWTORWindow(model: model, navigation: model.navigation)
        }
      }
      .sheet(isPresented: $model.showLogOptions) { LogOptions(model: model).focusEffectDisabled() }
      .preferredColorScheme(.dark)
    }
  }

  private struct LogOptions: View {
    let model: SWTORLauncherModel
    @State private var includeRecipes = false

    var body: some View {
      VStack(alignment: .leading, spacing: 16) {
        Text("Collect Logs").font(.inter(16, .semibold))
        Text("Review the zip in Finder before sharing it.").font(.inter(14))
        if model.includeRecipes {
          Text("Sanitized DX9 shader recipes included. Turn off in Settings → Maintenance → Diagnostics.")
            .font(.inter(13)).foregroundStyle(.secondary)
        } else {
          Toggle("Include sanitized DX9 shader recipes in this and future exports (shader hashes and render states only).",
                 isOn: $includeRecipes)
            .toggleStyle(SWTORCheckboxStyle())
            .fixedSize(horizontal: false, vertical: true)
        }
        HStack {
          Spacer()
          Button("Cancel") { model.showLogOptions = false }.keyboardShortcut(.cancelAction)
          Button("Collect Logs") {
            model.showLogOptions = false
            model.collectLogs(optIn: includeRecipes)
          }.keyboardShortcut(.defaultAction)
        }
      }
      .padding(24)
      .frame(width: 420)
    }
  }

  func windowDidChangeOcclusionState(_ notification: Notification) {
    model.windowVisible = window?.occlusionState.contains(.visible) == true
  }

  private func clampWindowToVisibleScreen(_ window: NSWindow) {
    let screens = NSScreen.screens
    guard !screens.isEmpty else { return }
    let frame = window.frame
    let best = screens.max { a, b in
      let ia = frame.intersection(a.visibleFrame)
      let ib = frame.intersection(b.visibleFrame)
      let areaA = ia.isNull ? 0 : ia.width * ia.height
      let areaB = ib.isNull ? 0 : ib.width * ib.height
      return areaA < areaB
    }
    let bestOverlap = best.map { frame.intersection($0.visibleFrame) } ?? .null
    let hasVisibleOverlap = !bestOverlap.isNull
      && bestOverlap.width >= min(frame.width, 100)
      && bestOverlap.height >= min(frame.height, 100)
    let titleBarHeight = min(frame.height, 40)
    let titleBar = NSRect(x: frame.minX, y: frame.maxY - titleBarHeight, width: frame.width, height: titleBarHeight)
    let titleBarReachable = screens.contains { screen in
      let overlap = titleBar.intersection(screen.visibleFrame)
      return !overlap.isNull
        && overlap.width >= min(frame.width, 100)
        && overlap.height >= min(titleBarHeight, 20)
    }
    if hasVisibleOverlap && titleBarReachable { return }
    guard let targetScreen = hasVisibleOverlap ? best : (NSScreen.main ?? screens.first) else { return }
    let visible = targetScreen.visibleFrame
    let width = min(frame.width, visible.width)
    let height = min(frame.height, visible.height)
    let origin: NSPoint
    if hasVisibleOverlap {
      origin = NSPoint(
        x: min(max(frame.minX, visible.minX), visible.maxX - width),
        y: min(max(frame.minY, visible.minY), visible.maxY - height)
      )
    } else {
      origin = NSPoint(
        x: visible.midX - width / 2,
        y: visible.midY - height / 2
      )
    }
    let clamped = NSRect(origin: origin, size: NSSize(width: width, height: height)).integral
    if clamped != frame.integral {
      window.setFrame(clamped, display: false)
      window.saveFrame(usingName: Self.windowAutosaveName)
    }
  }

  private func bringWindowToFront() {
    if let revealWindowAction {
      revealWindowAction()
      return
    }
    if !windowPresented {
      presentWindow()
      return
    }
    guard let window else { return }
    if window.isMiniaturized { window.deminiaturize(nil) }
    window.makeKeyAndOrderFront(nil)
    flows?.place()
    NSApp.activate()
  }

  private func updateWindowFocus() {
    let focused = NSApp.isActive && window?.isMiniaturized == false
      && (window?.isKeyWindow == true || NSApp.keyWindow?.sheetParent === window)
    if model.windowFocused != focused { model.windowFocused = focused }
  }

  @objc private func windowKeyDidChange(_ notification: Notification) { updateWindowFocus() }
  func applicationDidResignActive(_ notification: Notification) {
    updateWindowFocus()
    model.handleApplicationDidResignActive()
  }
  func windowDidResize(_ notification: Notification) { flows?.place() }
  func windowDidMove(_ notification: Notification) { flows?.place() }
  func windowDidChangeScreen(_ notification: Notification) { flows?.place() }
  func windowDidMiniaturize(_ notification: Notification) {
    updateWindowFocus()
    flows?.hide()
  }

  func windowDidDeminiaturize(_ notification: Notification) {
    updateWindowFocus()
    flows?.place()
  }

  func windowWillClose(_ notification: Notification) {
    model.windowVisible = false
    updateWindowFocus()
    model.debug?.show(.ready, animated: false, on: model)
    flows?.hide()
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    updateWindowFocus()
    if !pendingQuit { model.handleApplicationDidBecomeActive() }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    bringWindowToFront()
    return true
  }

  // Never return .terminateLater: AppKit enters a modal termination loop where @MainActor
  // continuations can stall. Cancel the quit, drain on @MainActor, then re-issue terminate(nil).
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard !pendingQuit else { return .terminateCancel }
    if quitAlertOpen {
      model.terminating = false
      bringWindowToFront()
      return .terminateCancel
    }
    if model.job != nil {
      model.terminating = false
      bringWindowToFront()
      showRunningJobAlert()
      return .terminateCancel
    }
    if model.saveTask != nil || model.refreshTask != nil {
      drainAndTerminate()
      return .terminateCancel
    }
    model.terminating = true
    startupTask?.cancel()
    return .terminateNow
  }

  private func showRunningJobAlert() {
    guard !quitAlertOpen else { return }
    let info = model.activeOperation?.quitAlert ?? .init(
      messageText: "An operation is still running",
      informativeText: "Wait for it to finish before quitting so your installation stays intact.",
      canCancel: false
    )
    if let runningJobAlertAction {
      quitAlertOpen = true
      runningJobAlertAction(info)
      return
    }
    guard let window, window.attachedSheet == nil else { return }
    let alert = NSAlert()
    alert.alertStyle = .informational
    alert.messageText = info.messageText
    alert.informativeText = info.informativeText
    alert.addButton(withTitle: "Keep Waiting")
    if info.canCancel {
      alert.addButton(withTitle: "Cancel & Quit")
    }
    quitAlertOpen = true
    alert.beginSheetModal(for: window) { [weak self] response in
      alert.window.orderOut(nil)
      Task { @MainActor in
        self?.handleRunningJobAlertResponse(response, canCancel: info.canCancel)
      }
    }
  }

  func handleRunningJobAlertResponse(_ response: NSApplication.ModalResponse, canCancel: Bool) {
    quitAlertOpen = false
    guard response == .alertSecondButtonReturn, canCancel else { return }
    if model.job == nil {
      if model.snapshot.modal != nil {
        bringWindowToFront()
        return
      }
      terminateAction()
      return
    }
    guard model.activeOperation?.canCancelOnQuit == true else { return }
    drainAndTerminate(cancelJob: true)
  }

  private func drainAndTerminate(cancelJob: Bool = false) {
    guard !pendingQuit else { return }
    pendingQuit = true
    model.terminating = true
    model.refreshTask?.cancel()
    let initialSave = model.saveTask
    let jobToCancel = cancelJob ? model.job : nil
    jobToCancel?.cancel()
    Task { @MainActor [weak self] in
      guard let self else { return }
      if let initialSave {
        let saved = await initialSave.value
        if let jobToCancel { await jobToCancel.value }
        guard saved, self.model.job == nil else {
          self.pendingQuit = false
          self.model.terminating = false
          self.bringWindowToFront()
          return
        }
      } else if let jobToCancel {
        await jobToCancel.value
        guard self.model.job == nil else {
          self.pendingQuit = false
          self.model.terminating = false
          self.bringWindowToFront()
          return
        }
      }
      if let save = self.model.saveTask {
        let ready = await self.model.canTerminate(after: save)
        guard ready else {
          self.pendingQuit = false
          self.model.terminating = false
          self.bringWindowToFront()
          return
        }
      }
      self.startupTask?.cancel()
      while let refresh = self.model.refreshTask {
        refresh.cancel()
        await refresh.value
      }
      guard self.model.job == nil else {
        self.pendingQuit = false
        self.model.terminating = false
        self.bringWindowToFront()
        return
      }
      self.pendingQuit = false
      self.terminateAction()
    }
  }

  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    switch menuItem.action {
    case #selector(check):
      return model.isSupportedMacOS && !pendingQuit && !quitAlertOpen
    case #selector(settings):
      return !pendingQuit && !quitAlertOpen
    case #selector(logs):
      return !pendingQuit && !quitAlertOpen && model.job == nil && model.snapshot.modal == nil
    default:
      return true
    }
  }

  @objc private func settings() {
    guard !pendingQuit, !quitAlertOpen else { return }
    bringWindowToFront()
    model.openSettings()
  }

  @objc private func check() {
    guard model.isSupportedMacOS, !pendingQuit, !quitAlertOpen else { return }
    model.checkForUpdates()
  }
  @objc private func logs() {
    guard !pendingQuit, !quitAlertOpen, model.job == nil, model.snapshot.modal == nil else { return }
    bringWindowToFront()
    if model.debug != nil { model.runDebugFlow(.logs); return }
    model.openSettings(tab: "settings-maintenance")
    model.showLogOptions = true
  }
}
