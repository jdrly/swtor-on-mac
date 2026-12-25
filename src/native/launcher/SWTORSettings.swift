import SwiftUI

extension SWTORLauncherModel {
  var renderer: some View {
    LauncherSegmentedControl(
      label: "Renderer", options: [.init(id: "dx9", label: "DirectX 9"), .init(id: "dx12", label: "DirectX 12")],
      selection: values["renderer"] ?? "dx9"
    ) { self.set("renderer", $0) }
    .disabled(!canConfigure)
  }

  private func segments(_ key: String, _ title: String, _ choices: [String]) -> LauncherSettingsRow {
    let control = LauncherSegmentedControl(
      label: title, options: choices.map { value in
        .init(id: value, label: key == "mouse_look_speed" ? value + "×" : value == "0" ? "Off" : value)
      }, selection: values[key] ?? ""
    ) { self.set(key, $0) }
    return .init(id: key, title: title, kind: .custom(AnyView(control.frame(width: 258).disabled(!canConfigure))))
  }

  private func toggle(_ key: String, _ title: String, subtitle: String? = nil) -> LauncherSettingsRow {
    .init(id: key, title: title, subtitle: subtitle, kind: .toggle(isOn: values[key] == "1", enabled: canConfigure) {
      self.set(key, $0 ? "1" : "0")
    })
  }

  private func action(_ title: String, _ label: String, enabled: Bool,
                      perform: @escaping @MainActor () -> Void) -> LauncherSettingsRow {
    .init(id: label, title: title, kind: .action(labels: .init(idle: label),
                                                phase: enabled ? .idle : .disabled, onTap: perform))
  }

  private var updates: LauncherSettingsRow {
    .init(id: "updates", title: "Automatic Updates",
          kind: .toggle(isOn: updater.automatic, enabled: !updater.development) { automatic in
            self.objectWillChange.send()
            self.updater.automatic = automatic
          })
  }

  private var diagnostics: LauncherSettingsRow {
    let labels = LauncherActionLabels(idle: "Collect Logs", busy: "Collecting…")
    let phase: LauncherRowActionPhase = collectingLogs ? .busy : (job == nil ? .idle : .disabled)
    return .init(id: labels.idle, title: "Diagnostics", kind: .action(labels: labels, phase: phase) {
      self.collectLogs()
    })
  }

  private func openFolder() {
    let root = ProcessInfo.processInfo.environment["SWTOR_ON_MAC_ROOT"] ?? ""
    let home = root.isEmpty ? FileManager.default.homeDirectoryForCurrentUser : URL(fileURLWithPath: root + "/home")
    let folder = home.appendingPathComponent("Library/Application Support/com.broadsword.swtor/Star Wars - The Old Republic")
    NSWorkspace.shared.open(folder)
  }

  func settings(legacy: Bool) -> LauncherSettingsModel {
    var tools = [
      updates,
      action("Software Updates", "Check Now", enabled: true) { self.updater.check() },
      toggle("debug_logging", "Debug Logging"),
      diagnostics,
      action("Game Files", "Open Game Folder", enabled: true) { self.openFolder() },
      action("Engine", "Repair Engine", enabled: canConfigure) { self.change("repair", label: "Repairing") },
      action("Prefix", "Reset Prefix", enabled: canConfigure) {
        self.change("reset-prefix", label: "Reset Prefix", confirmation: "Replace the prefix and keep SWTOR player data?")
      },
    ]
    if legacy {
      tools.append(action("Previous version", "Roll back to 0.1.x", enabled: canConfigure) {
        self.change("rollback", label: "Roll back to 0.1.x", confirmation: "Restore the previous launcher hook and settings?")
      })
    }
    tools.append(action("SWTOR on Mac", "Uninstall", enabled: canConfigure) {
      self.change("uninstall", label: "Uninstall", confirmation: "Remove the engine and settings and restore the official launcher?")
    })
    return .init(tabs: [
      .init(id: "settings-graphics", title: "Graphics", symbolName: "display", sections: [
        .init(id: "display", title: "Display", rows: [
          .init(id: "renderer", title: "Renderer", kind: .custom(AnyView(renderer.frame(width: 258)))),
          toggle("metalfx", "MetalFX Upscaling", subtitle: "For DirectX 9, set in-game Anti-Aliasing to Off or Medium."),
          toggle("retina", "Retina Mode", subtitle: "Renders at 2× pixels (1080p scaling renders at 4K)."),
          toggle("native_fullscreen", "Native Fullscreen", subtitle: "Opens the game in its own fullscreen Space."),
        ] + ((values["renderer"] ?? "dx9") != "dx12" ? [
          toggle("vsync", "VSync", subtitle: "Reduces screen tearing and overrides the in-game setting."),
        ] : [])),
        .init(id: "performance", title: "Performance", rows: [
          segments("fps_limit", "Frame Rate Limit", ["0", "30", "40", "60", "120"]),
          toggle("fps_limit_battery", "Only on battery"),
        ]),
      ]),
      .init(id: "settings-input", title: "Game & Input", symbolName: "keyboard", sections: [
        .init(id: "game", title: "Game", rows: [toggle("game_mode", "Game Mode"), toggle("metal_hud", "Metal HUD")]),
        .init(id: "controls", title: "Controls", rows: [
          toggle("physical_keyboard", "Ignore Keyboard Layout for Keybinds"),
          segments("mouse_look_speed", "Mouse-Look Speed", ["0.5", "1", "1.5", "2"]),
        ]),
      ]),
      .init(id: "settings-maintenance", title: "Maintenance", symbolName: "wrench.and.screwdriver",
            sections: [.init(id: "tools", title: "SWTOR on Mac", rows: tools)]),
    ])
  }
}
