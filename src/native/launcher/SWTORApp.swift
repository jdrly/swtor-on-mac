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
    switch debugFlows ? nil : args.first {
    case "--version": print(version)
    case "--render" where args.count == 2:
      try SWTORPreview.render(to: URL(fileURLWithPath: args[1], isDirectory: true))
    #if SWTOR_MODEL_TESTS
    case "--test-model":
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
    case let arg? where arg.hasPrefix("--"): exit(2)
    default:
      let app = NSApplication.shared
      let delegate = SWTORApp(debugFlows: debugFlows)
      app.delegate = delegate
      app.setActivationPolicy(.regular)
      withExtendedLifetime(delegate) { app.run() }
    }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    if model.debug != nil, let resources = Bundle.main.resourceURL { Kit.resources = resources }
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
    main.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    main.addItem(withTitle: "Quit SWTOR on Mac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    NSApp.mainMenu = menu

    let size = NSSize(width: LauncherShellMetrics.referenceWidth, height: LauncherShellMetrics.referenceHeight)
    let window = NSWindow(contentRect: .init(origin: .zero, size: size),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.delegate = self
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
        Text("Collect Logs").font(.headline)
        Text("Review the zip in Finder before sharing it.")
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

  private func updateWindowFocus() {
    model.windowFocused = NSApp.isActive && window?.isKeyWindow == true && window?.isMiniaturized == false
  }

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
      window?.makeKeyAndOrderFront(nil)
      flows?.place()
    }
    return true
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard model.job == nil else { return .terminateCancel }
    guard let save = model.saveTask else { return .terminateNow }
    Task {
      let ready = await model.canTerminate(after: save)
      if !ready { window?.makeKeyAndOrderFront(nil) }
      sender.reply(toApplicationShouldTerminate: ready)
    }
    return .terminateLater
  }

  @objc private func settings() {
    if !windowPresented { presentWindow() }
    else { window?.makeKeyAndOrderFront(nil) }
    model.openSettings()
  }

  @objc private func check() { model.checkForUpdates() }
  @objc private func logs() {
    guard model.job == nil, model.snapshot.modal == nil else { return }
    if !windowPresented { presentWindow() }
    else { window?.makeKeyAndOrderFront(nil) }
    if model.debug != nil { model.runDebugFlow(.logs); return }
    model.openSettings(tab: "settings-maintenance")
    model.showLogOptions = true
  }
}
