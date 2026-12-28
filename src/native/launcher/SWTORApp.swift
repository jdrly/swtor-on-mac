import SwiftUI

@main
@MainActor
final class SWTORApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
  static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
  private let model = SWTORLauncherModel()
  private var window: NSWindow?

  static func main() throws {
    let args = Array(CommandLine.arguments.dropFirst())
    switch args.first {
    case "--version": print(version)
    case "--render" where args.count == 2:
      try SWTORPreview.render(to: URL(fileURLWithPath: args[1], isDirectory: true))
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
    case let arg? where arg.hasPrefix("--"): exit(2)
    default:
      let app = NSApplication.shared
      let delegate = SWTORApp()
      app.delegate = delegate
      app.setActivationPolicy(.regular)
      withExtendedLifetime(delegate) { app.run() }
    }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    precondition(Kit.registerFonts(), "Missing Barlow Condensed")
    NSApp.appearance = NSAppearance(named: .darkAqua)
    SWTORDockIcon(rawValue: UserDefaults.standard.string(forKey: SWTORDockIcon.key) ?? "")?.apply()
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
    model.start()
    window.makeKeyAndOrderFront(nil)
    NSApp.activate()
  }

  private struct Root: View {
    @ObservedObject var model: SWTORLauncherModel
    var body: some View {
      SWTORWindow(model: model, navigation: model.navigation)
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
        Toggle("Include DX9 pipeline recipes (shader hashes and render states only, no account data or game code)",
               isOn: $includeRecipes)
          .toggleStyle(SWTORCheckboxStyle())
          .fixedSize(horizontal: false, vertical: true)
        HStack {
          Spacer()
          Button("Cancel") { model.showLogOptions = false }.keyboardShortcut(.cancelAction)
          Button("Collect Logs") {
            model.showLogOptions = false
            model.collectLogs(includeRecipes: includeRecipes)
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

  func windowWillClose(_ notification: Notification) { model.windowVisible = false }

  func applicationDidBecomeActive(_ notification: Notification) {
    if !model.shouldPostponeRelaunch { model.refresh() }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    window?.makeKeyAndOrderFront(nil)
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
    window?.makeKeyAndOrderFront(nil)
    model.openSettings()
  }

  @objc private func check() { model.updater.check() }
  @objc private func logs() {
    guard model.job == nil, model.snapshot.modal == nil else { return }
    window?.makeKeyAndOrderFront(nil)
    model.openSettings(tab: "settings-maintenance")
    model.showLogOptions = true
  }
}
