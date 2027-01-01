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
  @Environment(\.openURL) private var openURL
  @FocusState private var tabFocus: String?
  @FocusState private var socialFocus: String?
  @State private var hoveredTab: String?
  @Environment(\.colorSchemeContrast) private var contrast
  private let palette = LauncherPalette.swtor

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(social ? "Social" : "Settings").font(.custom(Kit.displayFont, fixedSize: 30))
          .accessibilityAddTraits(.isHeader)
        Spacer()
        SWTORDrawerCloseButton(focused: focus.wrappedValue == .drawerClose, action: close)
          .focused(focus, equals: .drawerClose)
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

  static func tabStripOffset(selection: String, in tabs: [String], width: CGFloat) -> CGFloat {
    guard width > 0, let index = tabs.firstIndex(of: selection) else { return 0 }
    return -CGFloat(index) * width
  }

  static func spinnerAnimating(active: Bool, moving: Bool, blocked: Bool, reducedMotion: Bool) -> Bool {
    !reducedMotion && active && moving && !blocked
  }

  private func slider(selection: String) -> some View {
    let ids = settings.tabs.map(\.id)
    let selectedIndex = ids.firstIndex(of: selection) ?? 0
    return GeometryReader { proxy in
      HStack(spacing: 0) {
        ForEach(settings.tabs) { tab in
          let active = tab.id == selection
          pane(tab, active: active)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .geometryGroup()
            .allowsHitTesting(active)
            .accessibilityHidden(!active)
            .environment(\.launcherMoving, moving && active)
            .environment(\.launcherInteractionBlocked, !active)
        }
      }
      .geometryGroup()
      .offset(x: Self.tabStripOffset(selection: selection, in: ids, width: proxy.size.width))
      .animation(tabAnimation, value: selectedIndex)
      .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
      .clipped()
    }
    .onChange(of: selection) { _, id in
      navigation.settingsMenuID = nil
      returnAction = nil
      if tabFocus != nil { tabFocus = id }
    }
  }

  private func pane(_ tab: LauncherSettingsTab?, active: Bool = true) -> some View {
    let actionWidth = tab.map {
      LauncherButtonWidthMeasurer.uniformWidth(for: $0.allActionMeasurements, minimum: 148)
    } ?? 148
    return ScrollView {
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
                    control(row, actionWidth: actionWidth, active: active)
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
        let hovering = !active && hoveredTab == tab.id
        SWTORFocusableButton {
          navigation.selectedSettingsTabID = tab.id
          tabFocus = tab.id
        } label: {
          VStack(spacing: 6) {
            SWTORIcon(tab.symbolName, 19)
            Text(tab.title).font(.inter(13, active ? .medium : .regular))
          }
          .foregroundStyle(active ? palette.textPrimary : hovering ? palette.textPrimary.opacity(0.85) : palette.textMuted)
          .frame(maxWidth: .infinity, minHeight: 63)
          .background {
            if active {
              LinearGradient(colors: [palette.accent.opacity(0.04), palette.accent.opacity(0.18)],
                             startPoint: .top, endPoint: .bottom)
                .overlay(alignment: .bottom) { palette.accent.frame(height: 2) }
                .matchedGeometryEffect(id: "selection", in: tabIndicator)
                .transition(.identity)
            } else if hovering {
              Color.white.opacity(0.05)
            }
          }
          .swtorFocusRing(tabFocus == tab.id, in: RoundedRectangle(cornerRadius: 8, style: .continuous), inset: 2)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focused($tabFocus, equals: tab.id)
        .onHover { inside in
          if inside { hoveredTab = tab.id }
          else if hoveredTab == tab.id { hoveredTab = nil }
        }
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
  private func control(_ row: LauncherSettingsRow, actionWidth: CGFloat, active: Bool) -> some View {
    switch row.kind {
    case .toggle(let on, let enabled, let change):
      Toggle(row.title, isOn: Binding(get: { on }, set: { change($0) }))
        .toggleStyle(SWTORSwitchToggleStyle()).disabled(!enabled).accessibilityLabel(row.title)
    case .menu(let options, let selection, let enabled, let select):
      SWTORDropdown(id: row.id, title: row.title, options: options, selection: selection, enabled: enabled, select: select)
    case .action(let labels, let phase, let tap):
      SWTORFocusableButton {
        returnAction = row.id
        tap()
      } label: {
        if phase == .busy {
          HStack(spacing: 6) {
            SWTORBusySpinner(size: 13, active: active)
            Text(labels.busy ?? labels.idle)
          }
        } else {
          Text(labels.idle)
        }
      }
      .buttonStyle(SWTORDrawerPillButtonStyle(
        width: actionWidth,
        destructive: row.id == "Uninstall",
        busy: phase == .busy,
        focused: actionFocus.wrappedValue == row.id
      ))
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
            SWTORFocusableButton { openURL(link.url) } label: {
              HStack(spacing: 5) { Text(link.actionLabel); SWTORIcon("arrow-up-right", 13) }
            }
            .buttonStyle(SWTORDrawerPillButtonStyle(width: 92, focused: socialFocus == link.id))
            .focused($socialFocus, equals: link.id)
            .accessibilityLabel(link.actionLabel + " " + link.title)
          }
          .padding(.horizontal, 16).frame(height: 54)
        }
      }
    }
  }
}

private struct SWTORDrawerCloseButton: View {
  let focused: Bool
  let action: @MainActor () -> Void

  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isEnabled) private var enabled
  @State private var hovered = false

  var body: some View {
    let hovering = hovered && enabled
    SWTORFocusableButton(action: action) {
      Image(systemName: "xmark")
        .font(.system(size: 11.5, weight: .semibold))
        .frame(width: 30, height: 30)
        .background(.white.opacity(hovering ? 0.14 : 0.07), in: Circle())
        .overlay(Circle().strokeBorder(.white.opacity(contrast == .increased ? (hovering ? 0.5 : 0.4) : hovering ? 0.28 : 0.16)))
        .swtorFocusRing(focused, in: Circle())
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 }
    .help("Close")
    .accessibilityLabel("Close drawer")
  }
}

private struct SWTORBusySpinner: View {
  let size: CGFloat
  let active: Bool

  @Environment(\.launcherMoving) private var moving
  @Environment(\.launcherReducedMotion) private var reducedMotion
  @Environment(\.launcherInteractionBlocked) private var blocked
  private let palette = LauncherPalette.swtor

  var body: some View {
    if reducedMotion {
      ZStack {
        Circle().fill(palette.accent.opacity(0.22))
        Circle().strokeBorder(palette.accent, lineWidth: 1.4)
        Circle().fill(palette.accent).frame(width: max(4, size * 0.36), height: max(4, size * 0.36))
      }
      .frame(width: size, height: size)
      .accessibilityHidden(true)
    } else if SWTORDrawer.spinnerAnimating(active: active, moving: moving, blocked: blocked, reducedMotion: reducedMotion) {
      TimelineView(.animation(minimumInterval: 1 / 24, paused: false)) { context in
        let time = context.date.timeIntervalSinceReferenceDate
        SWTORIcon("loader-circle", size).foregroundStyle(palette.accent)
          .rotationEffect(.degrees(time.truncatingRemainder(dividingBy: 1) * 360))
      }
      .accessibilityHidden(true)
    } else {
      SWTORIcon("loader-circle", size).foregroundStyle(palette.accent)
        .accessibilityHidden(true)
    }
  }
}

private struct SWTORDrawerPillButtonStyle: ButtonStyle {
  var width: CGFloat? = nil
  var destructive = false
  var busy = false
  var focused = false

  @Environment(\.isEnabled) private var enabled
  @Environment(\.launcherInteractionBlocked) private var blocked
  @Environment(\.colorSchemeContrast) private var contrast
  private let palette = LauncherPalette.swtor

  func makeBody(configuration: Configuration) -> some View {
    let interactive = enabled && !blocked
    SWTORHoverBox { hovered in
      let hovering = hovered && interactive
      let fill: Color = destructive
        ? palette.danger.opacity(configuration.isPressed ? 0.26 : hovering ? 0.20 : 0.12)
        : Color.white.opacity(configuration.isPressed ? 0.16 : hovering ? 0.12 : 0.065)
      let stroke: Color = destructive
        ? palette.danger.opacity(contrast == .increased ? 0.72 : hovering ? 0.58 : 0.42)
        : Color.white.opacity(contrast == .increased ? 0.36 : hovering ? 0.28 : 0.16)
      configuration.label
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(destructive ? palette.danger : palette.textPrimary)
        .lineLimit(1)
        .padding(.horizontal, LauncherShellMetrics.settingsButtonHorizontalInset)
        .frame(width: width, height: LauncherShellMetrics.settingsButtonHeight, alignment: .center)
        .background(Capsule().fill(fill))
        .overlay(Capsule().strokeBorder(stroke, lineWidth: 1))
        .swtorFocusRing(focused, in: Capsule())
        .opacity(enabled ? 1 : busy ? 0.85 : 0.45)
        .contentShape(Capsule())
    }
  }
}

private struct SWTORSwitchToggleStyle: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View {
    SwitchControl(configuration: configuration)
  }

  private struct SwitchControl: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.launcherMoving) private var moving
    @Environment(\.isEnabled) private var enabled
    @Environment(\.launcherInteractionBlocked) private var blocked
    @FocusState private var focused: Bool
    @State private var hovered = false
    private let palette = LauncherPalette.swtor

    var body: some View {
      let interactive = enabled && !blocked
      let hovering = hovered && interactive
      SWTORFocusableButton { configuration.isOn.toggle() } label: {
        Capsule()
          .fill(configuration.isOn
            ? palette.toggleOn
            : Color(.sRGB, red: 1, green: 1, blue: 1, opacity: hovering ? 0.25 : 0.18))
          .brightness(configuration.isOn && hovering ? 0.06 : 0)
          .frame(width: 40, height: 22)
          .overlay(alignment: configuration.isOn ? .trailing : .leading) {
            Circle()
              .fill(Color.white)
              .frame(width: 18, height: 18)
              .shadow(color: Color(rgba: 0x0000004D), radius: 1.5, x: 0, y: 1)
              .padding(2)
          }
          .swtorFocusRing(focused, in: Capsule(), inset: -3)
          .opacity(enabled ? 1 : 0.45)
          .contentShape(Capsule())
      }
      .buttonStyle(.plain)
      .focused($focused)
      .onHover { hovered = $0 }
      .animation(moving ? .easeOut(duration: 0.12) : nil, value: configuration.isOn)
      .accessibilityRepresentation {
        Toggle(isOn: configuration.$isOn) { configuration.label }
          .toggleStyle(.switch)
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
    @Environment(\.launcherInteractionBlocked) private var blocked
    @Environment(\.colorSchemeContrast) private var contrast
    @FocusState private var focused: Bool
    @State private var hovered = false

    var body: some View {
      let interactive = enabled && !blocked
      let box = RoundedRectangle(cornerRadius: 4.5, style: .continuous)
      let border = contrast == .increased ? 0.55 : 0.18
      SWTORFocusableButton { configuration.isOn.toggle() } label: {
        HStack(alignment: .top, spacing: 7) {
          box.fill(configuration.isOn ? LauncherPalette.swtor.toggleOn : Color.white.opacity(0.10))
            .overlay(box.strokeBorder(.white.opacity(interactive && hovered ? 0.7 : border)))
            .overlay {
              if configuration.isOn {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
              }
            }
            .frame(width: 16, height: 16)
          configuration.label.font(.inter(13)).multilineTextAlignment(.leading)
        }
        .swtorFocusRing(focused, in: RoundedRectangle(cornerRadius: 6, style: .continuous), inset: -3)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .focused($focused)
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
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.launcherInteractionBlocked) private var blocked
  @Environment(\.colorSchemeContrast) private var contrast
  @FocusState private var focused: Bool
  @State private var hovered = false

  var body: some View {
    let open = navigation.settingsMenuID == id
    let available = isEnabled && enabled && !blocked
    let hovering = hovered && available
    let label = options.first { $0.id == selection }?.label ?? selection
    let width = LauncherButtonWidthMeasurer.uniformWidth(
      for: options.map { LauncherButtonMeasurement(label: $0.label, extraContentWidth: 48) },
      minimum: 160
    )
    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
    let border = Color.white.opacity(contrast == .increased ? 0.4 : hovering ? 0.28 : 0.14)
    SWTORFocusableButton { navigation.settingsMenuID = id } label: {
      HStack(spacing: 8) {
        Text(label).lineLimit(1)
        Spacer(minLength: 0)
        Image(systemName: "chevron.down").font(.system(size: 11, weight: .medium))
      }
      .font(.inter(14, .medium)).padding(.horizontal, 12).frame(width: width, height: 32)
      .background(.white.opacity(hovering || open ? 0.12 : 0.06), in: shape)
      .overlay(shape.strokeBorder(open ? LauncherPalette.swtor.accent : border))
      .swtorFocusRing(focused, in: shape)
      .contentShape(shape)
    }
    .buttonStyle(.plain).focused($focused)
    .disabled(!enabled).opacity(enabled ? 1 : 0.45)
    .onHover { hovered = $0 }
    .accessibilityLabel(title).accessibilityValue(label)
    .anchorPreference(key: LauncherMenuAnchor.self, value: .bounds) { bounds in
      open && available ? .init(id: id, bounds: bounds, options: options, selectionID: selection, onSelect: select) : nil
    }
    .onChange(of: open) { _, isOpen in
      if !isOpen && available { focused = true }
    }
    .onChange(of: available) { _, isAvailable in
      if open && !isAvailable { navigation.settingsMenuID = nil }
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
  @State private var hovered: String?
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isEnabled) private var enabled
  @Environment(\.launcherInteractionBlocked) private var blocked

  var body: some View {
    let interactive = enabled && !blocked
    HStack(spacing: 2) {
      ForEach(options) { option in
        let active = option.id == selection
        let hovering = interactive && hovered == option.id
        SWTORFocusableButton { select(option.id) } label: {
          Text(option.label).font(.inter(14, active ? .medium : .regular))
            .foregroundStyle(active ? .white : hovering ? LauncherPalette.swtor.textPrimary.opacity(0.88) : LauncherPalette.swtor.textMuted)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background {
              if active {
                Capsule().fill(LauncherPalette.swtor.toggleOn.opacity(hovering ? 0.6 : 0.5))
                  .overlay(Capsule().strokeBorder(LauncherPalette.swtor.buttonStroke))
                  .matchedGeometryEffect(id: "selection", in: pill)
                  .transition(.identity)
              } else if hovering {
                Capsule().fill(.white.opacity(0.07))
              }
            }
            .swtorFocusRing(focus == option.id, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).focused($focus, equals: option.id)
        .onHover { inside in
          if inside { hovered = option.id }
          else if hovered == option.id { hovered = nil }
        }
        .accessibilityAddTraits(active ? .isSelected : [])
      }
    }
    .animation(moving ? .easeInOut(duration: 0.18) : nil, value: selection)
    .padding(3).background(.black.opacity(0.32), in: Capsule())
    .overlay(Capsule().strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.14))).opacity(enabled ? 1 : 0.45)
    .accessibilityElement(children: .contain).accessibilityLabel(label)
    .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
      guard interactive, let i = options.firstIndex(where: { $0.id == (focus ?? selection) }) else { return .ignored }
      let next = i + (press.key == .leftArrow ? -1 : 1)
      if options.indices.contains(next) {
        focus = options[next].id
        select(options[next].id)
      }
      return .handled
    }
  }
}
