import SwiftUI

@main
@MainActor
final class SWTORApp: NSObject, NSApplicationDelegate {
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
    case "--is-game" where args.count == 4:
      print(SWTORSessionMonitor.isGame(bundleID: args[1], executable: args[2], pid: Int32(args[3]) ?? 0)
            ? "game" : "not game")
    case "--is-launcher" where args.count == 3:
      print(SWTORSessionMonitor.isLauncher(bundleID: args[1], executable: args[2]) ? "launcher" : "not launcher")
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
      LauncherShellView(profile: .swtor, snapshot: model.snapshot, navigation: model.navigation)
        .preferredColorScheme(.dark)
    }
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    if !model.shouldPostponeRelaunch { model.refresh() }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    window?.makeKeyAndOrderFront(nil)
    return true
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard model.job == nil else { return .terminateCancel }
    guard model.saveTask != nil else { return .terminateNow }
    Task {
      while let save = model.saveTask { _ = await save.value }
      NSApp.reply(toApplicationShouldTerminate: model.job == nil)
    }
    return .terminateLater
  }

  @objc private func settings() {
    window?.makeKeyAndOrderFront(nil)
    model.navigation.openSettings()
  }

  @objc private func check() { model.updater.check() }
  @objc private func logs() { model.collectLogs() }
}
