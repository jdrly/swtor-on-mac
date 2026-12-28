import SwiftUI

struct SWTORDrawer: View {
  let social: Bool
  let settings: LauncherSettingsModel
  @ObservedObject var navigation: LauncherNavigationState
  let focus: FocusState<LauncherFocusTarget?>.Binding
  let actionFocus: FocusState<String?>.Binding
  @Binding var returnAction: String?
  let close: @MainActor () -> Void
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
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if social {
            links("Discord", LauncherProfile.swtor.discordLinks)
            links("Websites", LauncherProfile.swtor.websiteLinks)
          } else if let tab = selected {
            if tab.id == "settings-launcher" { SWTORDockPicker() }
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
      .id(selected?.id)
      Divider()
      Text(social ? "Links open in your browser" : selected?.id == "settings-launcher" ? "Changes apply immediately" : settings.footerCaption)
        .font(.inter(12.5)).foregroundStyle(palette.textMuted)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).frame(height: 44)
    }
  }

  private var selected: LauncherSettingsTab? {
    settings.tabs.first { $0.id == navigation.selectedSettingsTabID } ?? settings.tabs.first
  }

  private var tabs: some View {
    HStack(spacing: 0) {
      ForEach(settings.tabs) { tab in
        let active = tab.id == selected?.id
        Button {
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
            }
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable().focused($tabFocus, equals: tab.id)
        .onKeyPress(.space) {
          navigation.selectedSettingsTabID = tab.id
          return .handled
        }
        .accessibilityAddTraits(active ? .isSelected : [])
      }
    }
    .padding(.horizontal, 10)
    .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
      guard let i = settings.tabs.firstIndex(where: { $0.id == (tabFocus ?? selected?.id) }) else { return .ignored }
      let next = i + (press.key == .leftArrow ? -1 : 1)
      if settings.tabs.indices.contains(next) {
        tabFocus = settings.tabs[next].id
        navigation.selectedSettingsTabID = tabFocus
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
      Picker(row.title, selection: Binding(get: { selection }, set: { select($0) })) {
        ForEach(options) { option in Text(option.label).tag(option.id) }
      }
      .labelsHidden().frame(width: 160).disabled(!enabled).accessibilityLabel(row.title)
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
            Button { NSWorkspace.shared.open(link.url) } label: {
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

struct SWTORSegments: View {
  let label: String
  let options: [LauncherSegment<String>]
  let selection: String
  let select: @MainActor (String) -> Void
  @FocusState private var focus: String?
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isEnabled) private var enabled

  var body: some View {
    HStack(spacing: 2) {
      ForEach(options) { option in
        let active = option.id == selection
        Button { select(option.id) } label: {
          Text(option.label).font(.inter(14, active ? .medium : .regular))
            .foregroundStyle(active ? .white : LauncherPalette.swtor.textMuted)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(active ? LauncherPalette.swtor.toggleOn.opacity(0.5) : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(active ? LauncherPalette.swtor.buttonStroke : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).focusable(enabled).focused($focus, equals: option.id)
        .onKeyPress(.space) {
          guard enabled else { return .ignored }
          select(option.id)
          return .handled
        }
        .accessibilityAddTraits(active ? .isSelected : [])
      }
    }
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
