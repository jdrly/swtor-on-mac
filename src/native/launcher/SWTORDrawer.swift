import SwiftUI

struct SWTORDrawer: View {
  let social: Bool
  let debug: SWTORDebugFlows?
  let settings: LauncherSettingsModel
  @ObservedObject var navigation: LauncherNavigationState
  let focus: FocusState<LauncherFocusTarget?>.Binding
  let actionFocus: FocusState<String?>.Binding
  @Binding var returnAction: String?
  let close: @MainActor () -> Void
  @Namespace private var tabIndicator
  @Environment(\.launcherMoving) private var moving
  @FocusState private var tabFocus: String?
  @Environment(\.colorSchemeContrast) private var contrast
  private let palette = LauncherPalette.swtor

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(social ? "Social" : "Settings").font(.custom(Kit.displayFont, fixedSize: 30))
          .accessibilityAddTraits(.isHeader)
        Spacer()
        Button(action: close) {
          Image(systemName: "xmark").frame(width: 30, height: 30)
            .background(.white.opacity(0.07), in: Circle()).overlay(Circle().strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.16)))
        }
        .buttonStyle(.plain).accessibilityLabel("Close drawer").focused(focus, equals: .drawerClose)
      }
      .padding(.horizontal, 22).frame(height: 65)
      if !social { tabs }
      Divider()
      if social {
        pane(nil)
      } else if let selected {
        slider(selection: selected.id)
      }
      Divider()
      Text(social ? "Links open in your browser" : selected?.id == "settings-launcher" ? "Changes apply immediately" : settings.footerCaption)
        .font(.inter(12.5)).foregroundStyle(palette.textMuted)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).frame(height: 44)
    }
  }

  private var tabAnimation: Animation? { moving ? .smooth(duration: 0.26) : nil }

  private func slider(selection: String) -> some View {
    let ids = settings.tabs.map(\.id)
    return GeometryReader { proxy in
      ZStack {
        ForEach(settings.tabs) { tab in
          let active = tab.id == selection
          let offset = SWTORMotion.tabOffset(from: selection, to: tab.id, in: ids, moving: moving)
          Color.clear
            .overlay {
              if active { pane(tab).transition(.opacity) }
            }
            .allowsHitTesting(active)
            .accessibilityHidden(!active)
            .offset(x: proxy.size.width * offset)
            .animation(tabAnimation, value: active)
        }
      }
    }
    .clipped()
    .onChange(of: selection) { _, id in
      navigation.settingsMenuID = nil
      if tabFocus != nil { tabFocus = id }
    }
  }

  private func pane(_ tab: LauncherSettingsTab?) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        if social {
          links("Discord", LauncherProfile.swtor.discordLinks)
          links("Websites", LauncherProfile.swtor.websiteLinks)
        } else if let tab {
          if tab.id == "settings-launcher" {
            if let debug {
              DebugDockPicker(debug: debug)
              DebugWallpaperPicker(debug: debug)
            } else {
              SWTORStoredDockPicker()
              SWTORStoredWallpaperPicker()
            }
          }
          ForEach(tab.sections) { section in
            VStack(alignment: .leading, spacing: 7) {
              LauncherDrawerSectionHeader(title: section.title)
              LauncherDrawerCard {
                ForEach(section.rows) { row in
                  HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                      Text(row.title).font(.inter(15, .medium))
                      if let subtitle = row.subtitle {
                        Text(subtitle).font(.inter(12)).foregroundStyle(palette.textMuted)
                          .fixedSize(horizontal: false, vertical: true)
                      }
                    }
                    Spacer(minLength: 0)
                    control(row)
                  }
                  .padding(.horizontal, 16).padding(.vertical, 8)
                  .frame(minHeight: row.subtitle == nil ? 54 : 58)
                }
              }
            }
          }
        }
      }
      .padding(.horizontal, 22).padding(.vertical, social ? 22 : 14)
    }
    .modifier(SWTORScrollIndicator())
  }

  private var selected: LauncherSettingsTab? {
    settings.tabs.first { $0.id == navigation.selectedSettingsTabID } ?? settings.tabs.first
  }

  private var tabs: some View {
    HStack(spacing: 0) {
      ForEach(settings.tabs) { tab in
        let active = tab.id == selected?.id
        SWTORFocusableButton {
          navigation.selectedSettingsTabID = tab.id
          tabFocus = tab.id
        } label: {
          VStack(spacing: 6) {
            SWTORIcon(tab.symbolName, 19)
            Text(tab.title).font(.inter(13, active ? .medium : .regular))
          }
          .foregroundStyle(active ? palette.textPrimary : palette.textMuted)
          .frame(maxWidth: .infinity, minHeight: 63)
          .background {
            if active {
              LinearGradient(colors: [palette.accent.opacity(0.04), palette.accent.opacity(0.18)],
                             startPoint: .top, endPoint: .bottom)
                .overlay(alignment: .bottom) { palette.accent.frame(height: 2) }
                .matchedGeometryEffect(id: "selection", in: tabIndicator)
                .transition(.identity)
            }
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focused($tabFocus, equals: tab.id)
        .accessibilityAddTraits(active ? .isSelected : [])
      }
    }
    .animation(tabAnimation, value: selected?.id)
    .padding(.horizontal, 10)
    .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
      guard let i = settings.tabs.firstIndex(where: { $0.id == (tabFocus ?? selected?.id) }) else { return .ignored }
      let next = i + (press.key == .leftArrow ? -1 : 1)
      if settings.tabs.indices.contains(next) {
        tabFocus = settings.tabs[next].id
        navigation.selectedSettingsTabID = settings.tabs[next].id
      }
      return .handled
    }
  }

  @ViewBuilder
  private func control(_ row: LauncherSettingsRow) -> some View {
    switch row.kind {
    case .toggle(let on, let enabled, let change):
      Toggle(row.title, isOn: Binding(get: { on }, set: { change($0) }))
        .toggleStyle(LauncherSwitchToggleStyle()).disabled(!enabled).accessibilityLabel(row.title)
    case .menu(let options, let selection, let enabled, let select):
      SWTORDropdown(id: row.id, title: row.title, options: options, selection: selection, enabled: enabled, select: select)
    case .action(let labels, let phase, let tap):
      Button {
        returnAction = row.id
        tap()
      } label: {
        Text(phase == .busy ? labels.busy ?? labels.idle : labels.idle)
      }
      .buttonStyle(LauncherDrawerPillButtonStyle(width: 148))
      .focused(actionFocus, equals: row.id).disabled(phase != .idle)
    case .custom(let view): view
    case .value(let text, _, _): Text(text ?? "")
    }
  }

  private func links(_ title: String, _ links: [LauncherSocialLink]) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      LauncherDrawerSectionHeader(title: title)
      LauncherDrawerCard {
        ForEach(links) { link in
          HStack(spacing: 12) {
            SWTORIcon(link.symbolName, 19).foregroundStyle(palette.accent)
            Text(link.title).font(.inter(15, .medium))
            Spacer()
            Button { if debug == nil { NSWorkspace.shared.open(link.url) } } label: {
              HStack(spacing: 5) { Text(link.actionLabel); SWTORIcon("arrow-up-right", 13) }
            }
            .buttonStyle(LauncherDrawerPillButtonStyle(width: 92))
            .accessibilityLabel(link.actionLabel + " " + link.title)
          }
          .padding(.horizontal, 16).frame(height: 54)
        }
      }
    }
  }
}

private struct DebugDockPicker: View {
  @ObservedObject var debug: SWTORDebugFlows
  var body: some View { SWTORDockPicker(selection: $debug.dock, apply: { _ in }) }
}

struct SWTORCheckboxStyle: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View {
    Checkbox(configuration: configuration)
  }

  private struct Checkbox: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false

    var body: some View {
      let box = RoundedRectangle(cornerRadius: 4.5)
      let border = contrast == .increased ? 0.55 : 0.18
      Button { configuration.isOn.toggle() } label: {
        HStack(alignment: .top, spacing: 7) {
          box.fill(configuration.isOn ? LauncherPalette.swtor.toggleOn : Color.white.opacity(0.10))
            .overlay(box.strokeBorder(.white.opacity(enabled && hovered ? 0.7 : border)))
            .overlay {
              if configuration.isOn {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
              }
            }
            .frame(width: 16, height: 16)
          configuration.label.font(.inter(13)).multilineTextAlignment(.leading)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain).focusEffectDisabled()
      .opacity(enabled ? 1 : 0.45)
      .onHover { hovered = $0 }
      .accessibilityRepresentation {
        Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.automatic)
      }
    }
  }
}

private struct SWTORDropdown: View {
  let id: String
  let title: String
  let options: [LauncherMenuOption]
  let selection: String
  let enabled: Bool
  let select: @MainActor (String) -> Void
  @EnvironmentObject private var navigation: LauncherNavigationState
  @Environment(\.colorSchemeContrast) private var contrast
  @FocusState private var focused: Bool
  @State private var hovered = false

  var body: some View {
    let open = navigation.settingsMenuID == id
    let label = options.first { $0.id == selection }?.label ?? selection
    let width = LauncherButtonWidthMeasurer.uniformWidth(
      for: options.map { LauncherButtonMeasurement(label: $0.label, extraContentWidth: 48) },
      minimum: 160
    )
    let shape = RoundedRectangle(cornerRadius: 10)
    let border = Color.white.opacity(contrast == .increased ? 0.4 : hovered ? 0.28 : 0.14)
    SWTORFocusableButton { navigation.settingsMenuID = id } label: {
      HStack(spacing: 8) {
        Text(label).lineLimit(1)
        Spacer(minLength: 0)
        Image(systemName: "chevron.down").font(.system(size: 11, weight: .medium))
      }
      .font(.inter(14, .medium)).padding(.horizontal, 12).frame(width: width, height: 32)
      .background(.white.opacity(hovered || open ? 0.12 : 0.06), in: shape)
      .overlay(shape.strokeBorder(open || focused ? LauncherPalette.swtor.accent : border))
      .contentShape(shape)
    }
    .buttonStyle(.plain).focused($focused)
    .disabled(!enabled).opacity(enabled ? 1 : 0.45)
    .onHover { hovered = $0 }
    .accessibilityLabel(title).accessibilityValue(label)
    .anchorPreference(key: LauncherMenuAnchor.self, value: .bounds) { bounds in
      open && enabled ? .init(id: id, bounds: bounds, options: options, selectionID: selection, onSelect: select) : nil
    }
    .onChange(of: open) { _, isOpen in
      if !isOpen && enabled { focused = true }
    }
    .onChange(of: enabled) { _, available in
      if open && !available { navigation.settingsMenuID = nil }
    }
    .onDisappear {
      if navigation.settingsMenuID == id { navigation.settingsMenuID = nil }
    }
  }
}

struct SWTORSegments: View {
  let label: String
  let options: [LauncherSegment<String>]
  let selection: String
  let select: @MainActor (String) -> Void
  @Namespace private var pill
  @Environment(\.launcherMoving) private var moving
  @FocusState private var focus: String?
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isEnabled) private var enabled

  var body: some View {
    HStack(spacing: 2) {
      ForEach(options) { option in
        let active = option.id == selection
        SWTORFocusableButton { select(option.id) } label: {
          Text(option.label).font(.inter(14, active ? .medium : .regular))
            .foregroundStyle(active ? .white : LauncherPalette.swtor.textMuted)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background {
              if active {
                Capsule().fill(LauncherPalette.swtor.toggleOn.opacity(0.5))
                  .overlay(Capsule().strokeBorder(LauncherPalette.swtor.buttonStroke))
                  .matchedGeometryEffect(id: "selection", in: pill)
                  .transition(.identity)
              }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).focused($focus, equals: option.id)
        .accessibilityAddTraits(active ? .isSelected : [])
      }
    }
    .animation(moving ? .easeInOut(duration: 0.18) : nil, value: selection)
    .padding(3).background(.black.opacity(0.32), in: Capsule())
    .overlay(Capsule().strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.14))).opacity(enabled ? 1 : 0.45)
    .accessibilityElement(children: .contain).accessibilityLabel(label)
    .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
      guard enabled, let i = options.firstIndex(where: { $0.id == (focus ?? selection) }) else { return .ignored }
      let next = i + (press.key == .leftArrow ? -1 : 1)
      if options.indices.contains(next) {
        focus = options[next].id
        select(options[next].id)
      }
      return .handled
    }
  }
}
