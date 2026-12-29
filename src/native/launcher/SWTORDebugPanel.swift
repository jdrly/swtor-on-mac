import SwiftUI

@MainActor
final class SWTORDebugPanel: NSObject {
  enum Command {
    case run(SWTORDebugFlow), jump(SWTORPreview)
    case reference, minimum, arrange, fail, slow, legacy, renderer
  }

  private let model: SWTORLauncherModel
  private let debug: SWTORDebugFlows
  private let window: NSWindow
  private let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .utilityWindow], backing: .buffered, defer: false)
  private let reserve = SWTORDebugLayout.width + SWTORDebugLayout.gap

  init(model: SWTORLauncherModel, debug: SWTORDebugFlows, window: NSWindow, menu: NSMenu) {
    self.model = model
    self.debug = debug
    self.window = window
    super.init()
    panel.title = "Debug Flows"
    panel.isFloatingPanel = true
    panel.isRestorable = false
    panel.isMovable = false
    panel.contentView = NSHostingView(rootView: DebugControls(model: model, debug: debug) { [weak self] in self?.performCommand($0) })

    let commands = NSMenu(title: "Debug")
    menu.addItem(withTitle: "Debug", action: nil, keyEquivalent: "").submenu = commands
    add("Show Debug Flows", .arrange, to: commands)
    commands.addItem(.separator())
    for flow in SWTORDebugFlow.allCases { add(flow.rawValue, .run(flow), to: commands) }
    commands.addItem(.separator())
    for group in SWTORPreview.Group.allCases {
      let submenu = NSMenu(title: group.rawValue)
      commands.addItem(withTitle: group.rawValue, action: nil, keyEquivalent: "").submenu = submenu
      for state in SWTORPreview.allCases where state.entry.group == group { add(state.entry.title, .jump(state), to: submenu) }
    }
    commands.addItem(.separator())
    add("Reference 1100 × 700", .reference, to: commands)
    add("Minimum 760 × 540", .minimum, to: commands)
    add("Fail next action", .fail, to: commands)
    add("Slow progress", .slow, to: commands)
    add("Legacy tools", .legacy, to: commands)
    add("Use DirectX 12", .renderer, to: commands)
  }

  private func add(_ title: String, _ command: Command, to menu: NSMenu) {
    let item = menu.addItem(withTitle: title, action: #selector(selected(_:)), keyEquivalent: "")
    item.target = self
    item.representedObject = command
  }

  @objc private func selected(_ item: NSMenuItem) {
    if let command = item.representedObject as? Command { performCommand(command) }
  }

  private func performCommand(_ command: Command) {
    window.makeKeyAndOrderFront(nil)
    switch command {
    case .run(let flow): model.runDebugFlow(flow)
    case .jump(let screen):
      if [.minimum, .minimumShaders, .minimumGraphics].contains(screen) { resize(minimum: true) }
      debug.show(screen, animated: false, on: model)
    case .reference: resize(minimum: false)
    case .minimum: resize(minimum: true)
    case .arrange: arrange()
    case .fail: debug.failNext.toggle()
    case .slow: debug.slow.toggle()
    case .legacy: model.setDebugLegacy(!debug.legacy)
    case .renderer: model.setDebugRenderer(model.values["renderer"] == "dx12" ? "dx9" : "dx12")
    }
    place()
  }

  private func resize(minimum: Bool) {
    window.setContentSize(minimum ? window.contentMinSize : NSSize(width: LauncherShellMetrics.referenceWidth, height: LauncherShellMetrics.referenceHeight))
    if let screen = window.screen, window.frame.width + reserve <= screen.visibleFrame.width {
      arrange()
    } else {
      window.center()
    }
  }

  func arrange() {
    guard let bounds = window.screen?.visibleFrame else { return }
    let available = bounds.width - reserve
    let size = NSSize(width: max(window.contentMinSize.width, min(available, window.frame.width)),
                      height: min(bounds.height, window.frame.height))
    let origin = NSPoint(x: max(bounds.minX, bounds.midX - (size.width + reserve) / 2),
                         y: bounds.midY - size.height / 2)
    window.setFrame(NSRect(origin: origin, size: size), display: true)
    place()
  }

  func hide() { panel.orderOut(nil) }

  func place() {
    guard window.isVisible, !window.isMiniaturized, let bounds = window.screen?.visibleFrame else { hide(); return }
    guard let frame = SWTORDebugLayout.panelFrame(beside: window.frame, in: bounds) else { hide(); return }
    panel.setFrame(frame, display: true)
    if !panel.isVisible { panel.orderFront(nil) }
  }
}

extension SWTORDebugPanel: NSMenuItemValidation {
  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    guard let command = item.representedObject as? Command else { return false }
    let on: Bool
    switch command {
    case .fail: on = debug.failNext
    case .slow: on = debug.slow
    case .legacy: on = debug.legacy
    case .renderer: on = model.values["renderer"] == "dx12"
    default: on = false
    }
    item.state = on ? .on : .off
    return true
  }
}

private struct DebugControls: View {
  @ObservedObject var model: SWTORLauncherModel
  @ObservedObject var debug: SWTORDebugFlows
  let send: (SWTORDebugPanel.Command) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var page = "Flows"
  private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible())]
  private let palette = LauncherPalette.swtor

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Simulation").font(.inter(16, .semibold))
        Spacer()
        button("Back to Ready", .jump(.ready)).frame(width: 112)
      }
      Text("Changes stay in memory.").font(.inter(12)).foregroundStyle(palette.textMuted)
      SWTORSegments(label: "Controls", options: ["Flows", "Screens"].map { .init(id: $0, label: $0) },
                    selection: page) { page = $0 }
      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          if page == "Flows" {
            LazyVGrid(columns: columns, spacing: 6) {
              ForEach(SWTORDebugFlow.allCases, id: \.self) { flow in
                button(flow.rawValue, .run(flow))
              }
            }
          } else {
            ForEach(SWTORPreview.Group.allCases, id: \.self) { group in
              Text(group.rawValue).font(.inter(13, .semibold))
              LazyVGrid(columns: columns, spacing: 6) {
                ForEach(SWTORPreview.allCases.filter { $0.entry.group == group }, id: \.self) { screen in
                  button(screen.entry.title, .jump(screen))
                }
              }
            }
          }
        }
        .padding(3)
      }
      .modifier(SWTORScrollIndicator(trailing: 0)).id(page)
      Divider()
      Toggle("Fail next action", isOn: $debug.failNext)
      Toggle("Slow progress", isOn: $debug.slow)
      Toggle("Legacy tools", isOn: Binding(get: { debug.legacy }, set: model.setDebugLegacy))
      SWTORSegments(label: "Renderer", options: [.init(id: "dx9", label: "DX9"), .init(id: "dx12", label: "DX12")],
                    selection: model.values["renderer"] ?? "dx9", select: model.setDebugRenderer)
      HStack(spacing: 6) {
        button("1100 × 700", .reference).help("Reference size")
        button("760 × 540", .minimum).help("Minimum size")
      }
    }
    .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .environment(\.launcherMoving, SWTORMotion.active(visible: model.windowVisible, enabled: model.animations, reduceMotion: reduceMotion))
    .toggleStyle(SWTORCheckboxStyle())
    .foregroundStyle(palette.textPrimary)
    .background(Color(rgba: 0x161217FF))
    .preferredColorScheme(.dark)
    .focusEffectDisabled().scrollIndicators(.never)
  }

  private func button(_ title: String, _ command: SWTORDebugPanel.Command) -> some View {
    DebugButton(title: title) { send(command) }
  }
}

private struct DebugButton: View {
  let title: String
  let action: @MainActor () -> Void
  @FocusState private var focused: Bool
  @Environment(\.colorSchemeContrast) private var contrast
  @State private var hovered = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 9)
    SWTORFocusableButton(action: action) {
      Text(title).font(.inter(12, .medium)).lineLimit(1).minimumScaleFactor(0.9)
        .frame(maxWidth: .infinity, minHeight: 31)
        .background(.white.opacity(hovered ? 0.15 : 0.06), in: shape)
        .overlay(shape.strokeBorder(focused ? LauncherPalette.swtor.accent : .white.opacity(contrast == .increased ? 0.45 : 0.16)))
        .contentShape(shape)
    }
    .buttonStyle(.plain).focused($focused).onHover { hovered = $0 }
  }
}
