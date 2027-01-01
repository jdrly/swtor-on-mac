import SwiftUI

private struct SWTOROffsetField: View {
  let axis: String
  let value: Int
  let commit: @MainActor (Int) -> Void

  @State private var text: String
  @FocusState private var focused: Bool
  @Environment(\.isEnabled) private var enabled
  @Environment(\.launcherInteractionBlocked) private var blocked
  @Environment(\.colorSchemeContrast) private var contrast
  @EnvironmentObject private var navigation: LauncherNavigationState

  init(axis: String, value: Int, commit: @escaping @MainActor (Int) -> Void) {
    self.axis = axis
    self.value = value
    self.commit = commit
    _text = State(initialValue: String(value))
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
    HStack(spacing: 6) {
      Text(axis)
      TextField(axis, text: $text)
        .textFieldStyle(.plain)
        .labelsHidden()
        .multilineTextAlignment(.trailing)
        .monospacedDigit()
        .font(.inter(13.5))
        .padding(5)
        .frame(width: 64)
        .background(.black.opacity(0.25), in: shape)
        .overlay(shape.strokeBorder(.white.opacity(focused ? 0.35 : contrast == .increased ? 0.4 : 0.14)))
        .swtorFocusRing(focused, in: shape)
        .focused($focused)
        .focusEffectDisabled()
        .disabled(blocked)
        .accessibilityLabel("Overlay \(axis) offset")
        .onSubmit { commitText() }
        .onChange(of: focused) { wasFocused, isFocused in
          if wasFocused && !isFocused { commitText() }
        }
        .onChange(of: value) { _, newValue in
          if !focused { text = String(newValue) }
        }
        .onChange(of: navigation.selectedSettingsTabID) { _, _ in
          if focused || text != String(value) {
            focused = false
            commitText()
          }
        }
        .onDisappear {
          if focused || text != String(value) { commitText() }
        }
    }
    .opacity(enabled ? 1 : 0.45)
  }

  private func commitText() {
    guard enabled else {
      text = String(value)
      return
    }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let clamped: Int
    if let parsed = Int(trimmed) {
      clamped = min(4096, max(-4096, parsed))
    } else if let sign = Self.overflowSign(trimmed) {
      clamped = sign < 0 ? -4096 : 4096
    } else {
      text = String(value)
      return
    }
    text = String(clamped)
    if clamped != value { commit(clamped) }
  }

  private static func overflowSign(_ text: String) -> Int? {
    var digits = text[...]
    var sign = 1
    if digits.first == "-" {
      sign = -1
      digits = digits.dropFirst()
    } else if digits.first == "+" {
      digits = digits.dropFirst()
    }
    guard !digits.isEmpty, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber) else { return nil }
    return sign
  }
}

extension SWTORLauncherModel {
  var renderer: some View {
    SWTORSegments(
      label: "Renderer", options: [.init(id: "dx9", label: "DirectX 9"), .init(id: "dx12", label: "DirectX 12")],
      selection: values["renderer"] ?? "dx9"
    ) { self.set("renderer", $0) }
    .disabled(!canConfigure)
  }

  private func segments(_ key: String, _ title: String, _ choices: [String]) -> LauncherSettingsRow {
    let control = SWTORSegments(
      label: title, options: choices.map { value in
        .init(id: value, label: key == "mouse_look_speed" ? value + "×" : value == "0" ? "Off" : value)
      }, selection: values[key] ?? ""
    ) { self.set(key, $0) }
    return .init(id: key, title: title, kind: .custom(AnyView(control.frame(width: 258).disabled(!canConfigure))))
  }

  private func toggle(_ key: String, _ title: String, subtitle: String? = nil, enabled: Bool? = nil) -> LauncherSettingsRow {
    .init(id: key, title: title, subtitle: subtitle, kind: .toggle(isOn: values[key] == "1", enabled: enabled ?? canConfigure) {
      self.set(key, $0 ? "1" : "0")
    })
  }

  private func overlayLine(_ id: String, _ label: String) -> some View {
    Toggle(label, isOn: Binding(
      get: { self.overlayLines.contains(id) },
      set: { self.setOverlayLine(id, enabled: $0) }
    ))
    .disabled(overlayLines == [id])
  }

  private func offset(_ key: String, _ axis: String) -> some View {
    SWTOROffsetField(axis: axis, value: Int(values[key] ?? "") ?? 0) { clamped in
      self.set(key, String(clamped))
    }
  }

  private var overlaySection: LauncherSettingsSection {
    var rows = [toggle("overlay", "Show Overlay")]
    if values["overlay"] == "1" {
      let lines = Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
        GridRow { overlayLine("fps", "FPS"); overlayLine("frametime", "Frame time") }
        GridRow { overlayLine("gpu", "GPU time"); overlayLine("draws", "Draws") }
        GridRow { overlayLine("cpu", "Driver CPU"); overlayLine("switches", "Switches") }
        GridRow { overlayLine("version", "Version") }
      }
      .toggleStyle(SWTORCheckboxStyle())
      .disabled(!canConfigure)
      let positions = ["top-left", "top-center", "top-right", "center-left", "center",
                       "center-right", "bottom-left", "bottom-center", "bottom-right"]
      let offsets = HStack(spacing: 16) {
        offset("overlay_x", "X")
        offset("overlay_y", "Y")
      }.disabled(!canConfigure)
      rows.append(.init(id: "overlay_lines", title: "Lines", kind: .custom(AnyView(lines))))
      rows.append(.init(id: "overlay_position", title: "Position", kind: .menu(
        options: positions.map { .init(id: $0, label: $0.replacingOccurrences(of: "-", with: " ").capitalized) },
        selectionID: values["overlay_position"] ?? "top-right", enabled: canConfigure,
        onSelect: { self.set("overlay_position", $0) }
      )))
      rows.append(.init(id: "overlay_offset", title: "Offset in Points", kind: .custom(AnyView(offsets))))
    }
    return .init(id: "overlay", title: "Performance Overlay", rows: rows)
  }

  private func action(_ title: String, _ label: String, id: String? = nil, enabled: Bool,
                      perform: @escaping @MainActor () -> Void) -> LauncherSettingsRow {
    .init(id: id ?? label, title: title, kind: .action(labels: .init(idle: label),
                                                      phase: enabled ? .idle : .disabled, onTap: perform))
  }

  private var updates: LauncherSettingsRow {
    .init(id: "updates", title: "Automatic Updates",
          kind: .toggle(isOn: debug?.automatic ?? updater.automatic, enabled: isSupportedMacOS && (debug != nil || !updater.development)) { automatic in
            self.objectWillChange.send()
            if let debug = self.debug { debug.automatic = automatic }
            else { self.updater.automatic = automatic }
          })
  }

  private var diagnostics: LauncherSettingsRow {
    let labels = LauncherActionLabels(idle: "Collect Logs", busy: "Collecting…")
    let phase: LauncherRowActionPhase = collectingLogs ? .busy : (job == nil ? .idle : .disabled)
    return .init(id: labels.idle, title: "Log Archive", kind: .action(labels: labels, phase: phase) {
      self.showLogOptions = true
    })
  }

  private func openFolder() {
    guard debug == nil else { showError("Opening folders is disabled in Debug Flows."); return }
    let root = ProcessInfo.processInfo.environment["SWTOR_ON_MAC_ROOT"] ?? ""
    let home = root.isEmpty ? FileManager.default.homeDirectoryForCurrentUser : URL(fileURLWithPath: root + "/home")
    let folder = home.appendingPathComponent("Library/Application Support/com.broadsword.swtor/Star Wars - The Old Republic")
    if !NSWorkspace.shared.open(folder) { showError("Couldn’t open the game folder.") }
  }

  func settings(legacy: Bool) -> LauncherSettingsModel {
    let logging = LauncherSettingsSection(id: "diagnostics", title: "Diagnostics", rows: [
      toggle("debug_logging", "Debug Logging"),
      .init(id: "recipes", title: "Shader Recipes", subtitle: "Include sanitized DX9 shader recipes in collected logs.",
            kind: .toggle(isOn: includeRecipes) { self.includeRecipes = $0 }),
      diagnostics,
    ])
    var tools = [
      action("Game Files", "Open Game Folder", enabled: true) { self.openFolder() },
      action("Engine", "Repair Engine", enabled: canConfigure) { self.change("repair", label: "Repairing") },
      action("Game Environment", "Reset Game Environment", id: "Reset Prefix", enabled: canConfigure) {
        self.change("reset-prefix", label: "Reset Game Environment",
                    confirmation: "Rebuild the game environment while keeping your SWTOR settings and player data?")
      },
    ]
    if legacy {
      tools.append(action("Previous version", "Roll back to 0.1.x", enabled: canConfigure) {
        self.change("rollback", label: "Roll back to 0.1.x",
                    confirmation: "Restore the previous launcher hook and settings?")
      })
    }
    tools.append(action("SWTOR on Mac", "Uninstall", enabled: canConfigure) {
      self.change("uninstall", label: "Uninstall", confirmation: "Remove the engine and settings and restore the official launcher?")
    })
    var display = [LauncherSettingsRow(id: "renderer", title: "Renderer", kind: .custom(AnyView(renderer.frame(width: 258))))]
    let dx9 = values["renderer"] != "dx12"
    if dx9 {
      display.append(.init(
        id: "metalfx", title: "MetalFX Upscaling", subtitle: "Use Off or Medium for Anti-Aliasing.",
        kind: .menu(
          options: [.init(id: "off", label: "Off"), .init(id: "quality", label: "Quality (75%)"),
                    .init(id: "balanced", label: "Balanced (67%)"), .init(id: "performance", label: "Performance (50%)")],
          selectionID: values["metalfx"] ?? "off", enabled: canConfigure,
          onSelect: { self.set("metalfx", $0) }
        )
      ))
    }
    display.append(toggle("retina", "Retina Mode", subtitle: "Renders at 2× pixels (1080p scaling renders at 4K)."))
    display.append(toggle("native_fullscreen", "Native Fullscreen", subtitle: "Opens the game in its own fullscreen Space."))
    display.append(toggle(
      "vsync", "VSync",
      subtitle: dx9
        ? "Reduces screen tearing and overrides the in-game setting."
        : "Caps the game at your display’s limit when Frame Rate Limit is Off."
    ))
    let hasFPSLimit = (values["fps_limit"] ?? "0") != "0"
    return .init(footerCaption: debugLogProgress ?? (collectingLogs ? "Preparing a diagnostic archive…" : "Changes apply on next launch"), tabs: [
      .init(id: "settings-graphics", title: "Graphics", symbolName: "monitor", sections: [
        .init(id: "display", title: "Display", rows: display),
        .init(id: "performance", title: "Performance", rows: [
          segments("fps_limit", "Frame Rate Limit", ["0", "30", "40", "60", "120"]),
          toggle("fps_limit_battery", "Only on battery", enabled: canConfigure && hasFPSLimit),
        ]),
      ] + (dx9 ? [overlaySection] : [])),
      .init(id: "settings-input", title: "Game & Input", symbolName: "keyboard", sections: [
        .init(id: "game", title: "Game", rows: [toggle("game_mode", "Game Mode"), toggle("metal_hud", "Metal HUD")]),
        .init(id: "controls", title: "Controls", rows: [
          toggle("physical_keyboard", "Ignore Keyboard Layout for Keybinds"),
          segments("mouse_look_speed", "Mouse-Look Speed", ["0.5", "1", "1.5", "2"]),
          .init(id: "cursor_size", title: "Cursor Size", kind: .menu(
            options: [.init(id: "1", label: "1x (Standard)"), .init(id: "1.5", label: "1.5x"), .init(id: "2", label: "2x")],
            selectionID: values["cursor_size"] ?? "1", enabled: canConfigure,
            onSelect: { self.set("cursor_size", $0) }
          )),
        ]),
      ]),
      .init(id: "settings-maintenance", title: "Maintenance", symbolName: "wrench",
            sections: [
              .init(id: "updates", title: "SWTOR on Mac", rows: [
                action("Launcher Updates", "Check Now", enabled: isSupportedMacOS) { self.checkForUpdates() }, updates,
              ]),
              logging,
              .init(id: "tools", title: "Installation", rows: tools),
            ]),
      .init(id: "settings-launcher", title: "Launcher", symbolName: "app-window", sections: [
        .init(id: "motion", title: "Motion", rows: [
          .init(id: "animations", title: "Launcher Animations", subtitle: "Waveform, status pulse and transitions.",
                kind: .toggle(isOn: animations) { enabled in
            self.animations = enabled
          }),
        ]),
      ]),
    ])
  }
}
