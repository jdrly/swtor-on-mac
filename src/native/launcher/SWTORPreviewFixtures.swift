import SwiftUI

enum SWTORPreview: String, CaseIterable {
  case readyDX9 = "ready-dx9"
  case readyDX12 = "ready-dx12"
  case install, running
  case graphics = "settings-graphics"
  case input = "settings-input"
  case maintenance = "settings-maintenance"
  case unsupported = "unsupported-macos"
  case minimum = "min-ready"

  @MainActor
  func shell() -> LauncherShellView {
    let navigation = LauncherNavigationState()
    let stage: LauncherStageState
    let primary: LauncherPrimaryAction
    let renderer = LauncherSegmentedControl(
      label: "Renderer",
      options: [.init(id: 9, label: "DirectX 9"), .init(id: 12, label: "DirectX 12")],
      selection: self == .readyDX12 ? 12 : 9
    ) { _ in }

    switch self {
    case .install:
      stage = LauncherStageState(
        status: .init(indicator: .spinner, label: "Installing"),
        header: .heading("SWTOR on Mac"),
        progress: .init(fraction: 0.54, steps: [
          .init(id: "app", title: "Check official app", state: .done),
          .init(id: "engine", title: "Download engine", state: .current),
          .init(id: "prefix", title: "Prepare prefix", state: .pending),
          .init(id: "hook", title: "Install launcher hook", state: .pending),
        ])
      )
      primary = .busy("Installing")
    case .running:
      stage = LauncherStageState(
        status: .init(label: "Running", tone: .good, badge: "DirectX 9"),
        header: .logo, session: .init(elapsedText: "01:24:36")
      )
      primary = .button("Show Game") {}
    case .unsupported:
      stage = LauncherStageState(
        status: .init(label: "Unsupported macOS", tone: .warning),
        header: .heading("macOS 27 required"),
        bodyText: "On macOS 26, use SWTOR on Mac v0.1.18.1."
      )
      primary = .button("Get v0.1.18.1") {}
    case .readyDX9, .readyDX12, .minimum, .graphics, .input, .maintenance:
      if Self.settings.tabs.contains(where: { $0.id == rawValue }) {
        navigation.openSettings(tabID: rawValue)
      }
      stage = LauncherStageState(
        status: .init(label: "Ready", tone: .good, badge: "v0.3.0"),
        header: .logo, pinnedContent: AnyView(renderer)
      )
      primary = .button("Play", icon: .init("play.fill")) {}
    }

    let snapshot = LauncherSnapshot(
      stage: stage, actions: LauncherActionBar(primary: primary),
      settings: Self.settings, legal: .swtor, releases: .github(profile: .swtor, offeredVersion: nil)
    )
    return LauncherShellView(profile: .swtor, snapshot: snapshot, navigation: navigation)
  }

  @MainActor private static let settings = LauncherSettingsModel(tabs: [
    .init(id: graphics.rawValue, title: "Graphics", symbolName: "display", sections: [
      .init(id: "display", title: "Display", rows: [
        segments("Renderer", ["DirectX 9", "DirectX 12"], selected: "DirectX 9"),
        toggle("MetalFX Upscaling", false),
        toggle("Retina Mode", true),
        toggle("Native Fullscreen", true),
      ]),
      .init(id: "performance", title: "Performance", rows: [
        segments("Frame Rate Limit", ["Off", "30", "40", "45", "60"], selected: "60"),
        toggle("Only on battery", true),
      ]),
    ]),
    .init(id: input.rawValue, title: "Game & Input", symbolName: "keyboard", sections: [
      .init(id: "game", title: "Game", rows: [
        toggle("Game Mode", true),
        toggle("Metal HUD", false),
      ]),
      .init(id: "controls", title: "Controls", rows: [
        toggle("Keyboard by Position", true),
        segments("Mouse-Look Speed", ["0.5×", "1×", "1.5×", "2×"], selected: "1×"),
      ]),
    ]),
    .init(id: maintenance.rawValue, title: "Maintenance", symbolName: "wrench.and.screwdriver", sections: [
      .init(id: "tools", title: "SWTOR on Mac", rows: [
        .init(id: "updates", title: "Automatic Updates", kind: .custom(AnyView(
          HStack(spacing: 16) {
            Button("Check Now") {}.buttonStyle(LauncherDrawerPillButtonStyle())
            Toggle("Automatic Updates", isOn: .constant(true))
              .toggleStyle(LauncherSwitchToggleStyle()).labelsHidden()
          }
        ))),
        toggle("Debug Logging", false),
        action("Diagnostics", "Collect Logs"),
        action("Game Files", "Open Game Folder"),
        action("Engine", "Repair Engine"),
        action("Prefix", "Reset Prefix"),
        action("SWTOR on Mac", "Uninstall"),
      ]),
    ]),
  ])

  private static func toggle(_ title: String, _ enabled: Bool) -> LauncherSettingsRow {
    .init(id: title, title: title, kind: .toggle(isOn: enabled, onChange: { _ in }))
  }

  private static func action(_ title: String, _ label: String) -> LauncherSettingsRow {
    .init(id: title, title: title, kind: .action(labels: .init(idle: label), onTap: {}))
  }

  @MainActor
  private static func segments(_ title: String, _ labels: [String], selected: String) -> LauncherSettingsRow {
    let control = LauncherSegmentedControl(
      label: title, options: labels.map { .init(id: $0, label: $0) }, selection: selected
    ) { _ in }
    return .init(id: title, title: title, kind: .custom(AnyView(control.frame(width: 258))))
  }
}
