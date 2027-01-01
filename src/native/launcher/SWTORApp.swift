import SwiftUI

@main
@MainActor
final class SWTORApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
  static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
  private let model: SWTORLauncherModel
  private var flows: SWTORDebugPanel?
  private var window: NSWindow?
  private var startupTask: Task<Void, Never>?
  private var windowPresented = false

  private init(debugFlows: Bool) {
    model = SWTORLauncherModel(debugFlows: debugFlows)
    super.init()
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
    NSApp.mainMenu = menu
    NSApp.windowsMenu = windowMenu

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
    window.contentView = NSHostingView(rootView: Root(model: model).ignoresSafeArea())
    window.contentMinSize = .init(width: LauncherShellMetrics.minimumWidth, height: LauncherShellMetrics.minimumHeight)
    window.setContentSize(size)
    window.center()
    self.window = window
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(windowKeyDidChange),
                       name: NSWindow.didBecomeKeyNotification, object: nil)
    center.addObserver(self, selector: #selector(windowKeyDidChange),
                       name: NSWindow.didResignKeyNotification, object: nil)
    updateWindowFocus()
    if let debug = model.debug {
      window.isRestorable = false
      flows = SWTORDebugPanel(model: model, debug: debug, window: window, menu: menu)
      flows?.arrange()
      model.start()
      presentWindow()
      return
    }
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

  private func bringWindowToFront() {
    guard let window else { return }
    if window.isMiniaturized { window.deminiaturize(nil) }
    window.makeKeyAndOrderFront(nil)
    flows?.place()
  }

  private func updateWindowFocus() {
    let focused = NSApp.isActive && window?.isMiniaturized == false
      && (window?.isKeyWindow == true || NSApp.keyWindow?.sheetParent === window)
    if model.windowFocused != focused { model.windowFocused = focused }
  }

  @objc private func windowKeyDidChange(_ notification: Notification) { updateWindowFocus() }
  func windowDidBecomeKey(_ notification: Notification) { updateWindowFocus() }
  func windowDidResignKey(_ notification: Notification) { updateWindowFocus() }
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
    model.handleApplicationDidBecomeActive()
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !windowPresented {
      presentWindow()
    } else {
      bringWindowToFront()
    }
    return true
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard model.job == nil else { return .terminateCancel }
    if let save = model.saveTask {
      model.refreshTask?.cancel()
      Task {
        let ready = await model.canTerminate(after: save)
        if ready {
          startupTask?.cancel()
          if let refresh = model.refreshTask {
            refresh.cancel()
            await refresh.value
          }
        } else {
          bringWindowToFront()
        }
        sender.reply(toApplicationShouldTerminate: ready)
      }
      return .terminateLater
    }
    startupTask?.cancel()
    if let refresh = model.refreshTask {
      refresh.cancel()
      Task {
        await refresh.value
        sender.reply(toApplicationShouldTerminate: true)
      }
      return .terminateLater
    }
    return .terminateNow
  }

  @objc private func settings() {
    if !windowPresented { presentWindow() }
    else { bringWindowToFront() }
    model.openSettings()
  }

  @objc private func check() { model.checkForUpdates() }
  @objc private func logs() {
    guard model.job == nil, model.snapshot.modal == nil else { return }
    if !windowPresented { presentWindow() }
    else { bringWindowToFront() }
    if model.debug != nil { model.runDebugFlow(.logs); return }
    model.openSettings(tab: "settings-maintenance")
    model.showLogOptions = true
  }
}
