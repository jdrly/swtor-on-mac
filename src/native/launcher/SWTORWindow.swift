import SwiftUI

private enum LauncherMovingKey: EnvironmentKey {
  static let defaultValue = false
}

private enum LauncherReducedMotionKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  var launcherMoving: Bool {
    get { self[LauncherMovingKey.self] }
    set { self[LauncherMovingKey.self] = newValue }
  }

  var launcherReducedMotion: Bool {
    get { self[LauncherReducedMotionKey.self] }
    set { self[LauncherReducedMotionKey.self] = newValue }
  }
}

extension Font {
  enum InterWeight: Int, Hashable { case regular = 400, medium = 500, semibold = 600, bold = 700 }

  private struct InterKey: Hashable {
    let size: CGFloat
    let weight: InterWeight
  }

  @MainActor private static let interDescriptor: CTFontDescriptor = {
    let url = Kit.resources.appendingPathComponent("Fonts/Inter.ttf")
    let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
    guard let descriptor = descriptors?.first else { preconditionFailure("Missing Inter") }
    return descriptor
  }()

  @MainActor private static var interCache = [InterKey: Font]()

  @MainActor static func inter(_ size: CGFloat, _ weight: InterWeight = .regular) -> Font {
    let key = InterKey(size: size, weight: weight)
    if let cached = interCache[key] { return cached }
    let variations: [NSNumber: CGFloat] = [
      0x77676874 as NSNumber: CGFloat(weight.rawValue),
      0x6f70737a as NSNumber: 14,
    ]
    let attributes = [kCTFontVariationAttribute: variations] as CFDictionary
    let descriptor = CTFontDescriptorCreateCopyWithAttributes(interDescriptor, attributes)
    let font = Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
    interCache[key] = font
    return font
  }
}

struct SWTORIcon: View {
  let name: String
  let size: CGFloat

  init(_ name: String, _ size: CGFloat = 17) {
    self.name = name
    self.size = size
  }

  var body: some View {
    if let image = Kit.art(name + ".svg") {
      Image(nsImage: image).renderingMode(.template).resizable()
        .frame(width: size, height: size).accessibilityHidden(true)
    }
  }
}

struct SWTORFocusableButton<Label: View>: View {
  let action: @MainActor () -> Void
  @ViewBuilder let label: () -> Label
  @Environment(\.isEnabled) private var enabled
  @Environment(\.launcherInteractionBlocked) private var blocked

  var body: some View {
    let interactive = enabled && !blocked
    Button(action: action, label: label)
      .focusable(interactive).focusEffectDisabled()
      .onKeyPress(keys: [.space, .return], phases: .down) { _ in
        guard interactive else { return .ignored }
        action()
        return .handled
      }
  }
}

private struct DebugBackdrop: View {
  @ObservedObject var debug: SWTORDebugFlows
  let size: CGSize
  let animations: Bool
  let model: SWTORLauncherModel

  var body: some View {
    WallpaperBackdrop(wallpaper: debug.wallpaper, size: size, animations: animations, model: model)
  }
}

private struct WallpaperBackdrop: View {
  let wallpaper: SWTORWallpaper
  let size: CGSize
  let animations: Bool
  let model: SWTORLauncherModel
  @Environment(\.kitChrome) private var chrome
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let scale = max(size.width / 1100, size.height / 700)
    let artWidth = 1120 * scale
    let artHeight = 700 * scale
    let extraX = max(0, artWidth - 20 * scale - size.width)
    let offsetX = -20 * scale - extraX * wallpaper.previewFocus.x
    ZStack {
      if let image = wallpaper.image {
        Image(nsImage: image).resizable().scaledToFill()
      }
      if chrome == .window && animations && !reduceMotion {
        SWTORWallpaperVideoView(wallpaper: wallpaper, model: model, reduceMotion: reduceMotion)
          .id(wallpaper).transition(.identity).allowsHitTesting(false)
      }
    }
    .frame(width: artWidth, height: artHeight).clipped()
    .offset(x: offsetX)
  }
}

struct SWTORWindow: View {
  @AppStorage(SWTORWallpaper.key) private var storedWallpaper = SWTORWallpaper.revan
  @Environment(\.kitChrome) private var chrome
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.openURL) private var openURL
  @ObservedObject var model: SWTORLauncherModel
  @ObservedObject var navigation: LauncherNavigationState
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @ObservedObject private var focusMonitor = SWTORFocusMonitor.shared
  @FocusState private var focus: LauncherFocusTarget?
  @FocusState private var footerFocus: String?
  @FocusState private var actionFocus: String?
  @State private var returnAction: String?
  private let palette = LauncherPalette.swtor

  var body: some View {
    let snapshot = model.snapshot
    let reducedMotion = !model.animations || reduceMotion
    let moving = SWTORMotion.active(visible: model.windowVisible, enabled: model.animations, reduceMotion: reduceMotion)
    let decorativeMoving = SWTORMotion.decorativeActive(
      visible: model.windowVisible, focused: model.windowFocused, enabled: model.animations, reduceMotion: reduceMotion
    )
    let covered = navigation.activeDrawer != nil || snapshot.modal != nil
    let readyPlayAction = readyPrimaryAction(in: snapshot, covered: covered)
    GeometryReader { proxy in
      let size = proxy.size
      ZStack(alignment: .topTrailing) {
        backdrop(size)
          .overlay(alignment: .topLeading) {
            if chrome == .picture { TrafficLights().padding(19) }
          }
        VStack(spacing: 0) {
          HStack {
            Color.clear.frame(minWidth: 96).contentShape(Rectangle()).gesture(WindowDragGesture())
            utilities(snapshot.releases.offeredVersion)
          }
          .frame(height: 40).padding(.top, 20).padding(.trailing, 24)
          SWTORStage(stage: snapshot.stage, actions: snapshot.actions, sessionStart: model.sessionStart,
                     windowVisible: chrome == .window && model.windowVisible, moving: moving,
                     decorativeMoving: decorativeMoving, reducedMotion: reducedMotion, compact: size.height < 640)
            .disabled(model.collectingLogs)
            .frame(width: 364)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 60)
          footer.padding(.horizontal, 60).padding(.top, 31).padding(.bottom, 20)
        }
        .environment(\.launcherInteractionBlocked, covered)
        .accessibilityHidden(covered).allowsHitTesting(!covered)
        if let kind = navigation.activeDrawer {
          Color(rgba: opaque ? 0x00000066 : 0x00000035).contentShape(Rectangle()).onTapGesture { close() }
            .accessibilityHidden(true).zIndex(1)
          if snapshot.modal == nil {
            Color.clear.frame(height: 52).frame(maxWidth: .infinity)
              .contentShape(Rectangle()).gesture(WindowDragGesture())
              .zIndex(1.5)
          }
          drawer(kind, snapshot, height: size.height - 24)
            .id(kind)
            .geometryGroup()
            .padding(12)
            .disabled(snapshot.modal != nil)
            .accessibilityHidden(snapshot.modal != nil || navigation.settingsMenuID != nil)
            .transition(.offset(x: 510).combined(with: .opacity)).zIndex(2)
        }
        if let modal = snapshot.modal {
          Color(rgba: 0x05030699).contentShape(Rectangle()).onTapGesture { modal.onDismiss() }.zIndex(3)
          dialog(modal).frame(maxWidth: .infinity, maxHeight: .infinity).zIndex(4)
        }
        if covered {
          Button("") { focus = model.dismiss() }
            .keyboardShortcut(.cancelAction).frame(width: 0, height: 0).opacity(0)
            .allowsHitTesting(false).accessibilityHidden(true)
        } else if let playAction = readyPlayAction,
                  !focusMonitor.keyboardNavigation || !focusMonitor.hasFocusedControl {
          Button("") { playAction() }
            .keyboardShortcut(.defaultAction).frame(width: 0, height: 0).opacity(0)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
      }
      .frame(width: size.width, height: size.height)
      .overlayPreferenceValue(LauncherMenuAnchor.self) { menu in
        if let menu, navigation.settingsMenuID == menu.id, snapshot.modal == nil {
          GeometryReader { proxy in
            Button {
              navigation.settingsMenuID = nil
            } label: {
              Color.clear.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .accessibilityLabel("Dismiss menu")
            LauncherSettingsMenuPanel(menu: menu, trigger: proxy[menu.bounds], height: proxy.size.height)
              .accessibilityAddTraits(.isModal)
          }
        }
      }
      .clipShape(chrome == .picture ? AnyShape(RoundedRectangle(cornerRadius: 16, style: .continuous)) : AnyShape(Rectangle()))
    }
    .focusEffectDisabled()
    .scrollIndicators(.never)
    .environment(\.launcherMoving, moving)
    .environment(\.launcherReducedMotion, reducedMotion)
    .environment(\.keyboardNavigation, focusMonitor.keyboardNavigation)
    .environment(\.swtorFocusMonitor, focusMonitor)
    .environmentObject(navigation)
    .environment(\.launcherPalette, palette)
    .foregroundStyle(palette.textPrimary)
    .preferredColorScheme(.dark)
    .animation(moving ? .interpolatingSpring(stiffness: 480, damping: 43) : nil, value: navigation.activeDrawer)
    .onAppear {
      if chrome == .window { focusMonitor.start() }
    }
    .onDisappear {
      if chrome == .window { focusMonitor.stop() }
    }
    .onChange(of: navigation.activeDrawer) { _, kind in
      if kind != nil { focus = .drawerClose }
      returnAction = nil
    }
    .onChange(of: navigation.selectedLicenseID) { _, id in
      if id != nil { focus = .licenseBack }
    }
    .onChange(of: snapshot.modal?.id) { _, id in
      if id != nil {
        navigation.settingsMenuID = nil
        focus = snapshot.modal?.secondaryAction == nil ? .modalPrimary : .modalSecondary
      } else if navigation.activeDrawer != nil {
        if focusMonitor.keyboardNavigation {
          if let action = returnAction, hasAvailableAction(action, in: snapshot.settings) {
            actionFocus = action
          } else {
            focus = .drawerClose
          }
        } else {
          focus = nil
          actionFocus = nil
        }
        returnAction = nil
      }
    }
  }

  private func readyPrimaryAction(in snapshot: LauncherSnapshot, covered: Bool) -> (@MainActor () -> Void)? {
    guard !covered, !model.collectingLogs, !model.showLogOptions,
          snapshot.stage.header == .logo, snapshot.stage.session == nil,
          case .button(_, _, _, true, let action) = snapshot.actions.primary.kind else { return nil }
    return action
  }

  private func hasAvailableAction(_ id: String, in settings: LauncherSettingsModel) -> Bool {
    guard navigation.activeDrawer == .settings else { return false }
    let tab = settings.tabs.first { $0.id == navigation.selectedSettingsTabID } ?? settings.tabs.first
    guard let row = tab?.sections.flatMap(\.rows).first(where: { $0.id == id }),
          case .action(_, .idle, _) = row.kind else { return false }
    return true
  }

  private func backdrop(_ size: CGSize) -> some View {
    palette.base
      .overlay(alignment: .topLeading) {
        if let debug = model.debug {
          DebugBackdrop(debug: debug, size: size, animations: model.animations, model: model)
        } else {
          WallpaperBackdrop(wallpaper: storedWallpaper, size: size, animations: model.animations, model: model)
        }
      }
      .overlay(LinearGradient(stops: palette.horizontalOverlayStops, startPoint: .leading, endPoint: .trailing))
      .overlay(LinearGradient(stops: palette.verticalOverlayStops, startPoint: .top, endPoint: .bottom))
      .accessibilityHidden(true)
  }

  private func utilities(_ version: String?) -> some View {
    HStack(spacing: 10) {
      SWTORFocusableButton { navigation.openDrawer(.patchNotes, from: .stagePatchNotes) } label: {
        Text(version.map { "What’s new in " + $0 } ?? "Patch Notes")
          .font(.inter(13, .medium)).lineLimit(1).padding(.horizontal, 16)
          .truncationMode(.tail)
      }
      .buttonStyle(UtilityStyle(focused: focus == .stagePatchNotes))
      .focused($focus, equals: .stagePatchNotes)
      SWTORFocusableButton { navigation.openDrawer(.social, from: .topSocial) } label: {
        SWTORIcon("brand-discord-filled", 22).frame(width: 40)
      }
      .buttonStyle(UtilityStyle(focused: focus == .topSocial))
      .accessibilityLabel("Social").help("Social").focused($focus, equals: .topSocial)
      SWTORFocusableButton { model.openSettings() } label: {
        SWTORIcon("sliders-horizontal", 18).frame(width: 40)
      }
      .buttonStyle(UtilityStyle(focused: focus == .topSettings))
      .accessibilityLabel("Settings").help("Settings").focused($focus, equals: .topSettings)
    }
    .layoutPriority(1)
  }

  private var footer: some View {
    HStack(spacing: 12) {
      SWTORFocusableButton { openURL(LauncherProfile.swtor.websiteLinks[0].url) } label: {
        Text("swonmac.com")
      }
      .buttonStyle(FooterLinkStyle(focused: footerFocus == "swonmac"))
      .focused($footerFocus, equals: "swonmac")
      .accessibilityAddTraits(.isLink).accessibilityRemoveTraits(.isButton)
      Divider().frame(height: 13)
      SWTORFocusableButton { openURL(URL(string: "https://onmac.io")!) } label: {
        Text("onmac.io")
      }
      .buttonStyle(FooterLinkStyle(focused: footerFocus == "onmac"))
      .focused($footerFocus, equals: "onmac")
      .accessibilityAddTraits(.isLink).accessibilityRemoveTraits(.isButton)
      Divider().frame(height: 13)
      SWTORFocusableButton { navigation.openDrawer(.legal, from: .footerLegal) } label: {
        HStack(spacing: 6) { SWTORIcon("info", 14); Text("Legal info") }
      }
      .buttonStyle(FooterLinkStyle(focused: focus == .footerLegal))
      .focused($focus, equals: .footerLegal)
      Spacer()
      Text("v" + SWTORApp.version).foregroundStyle(palette.textMuted)
    }
    .font(.inter(13, .medium)).frame(height: 32)
  }

  private func close() {
    let restored = navigation.closeDrawer()
    focus = focusMonitor.keyboardNavigation ? restored : nil
  }

  @ViewBuilder
  private func drawer(_ kind: LauncherDrawerKind, _ snapshot: LauncherSnapshot, height: CGFloat) -> some View {
    let footer = max(44, LauncherShellMetrics.drawerHeight - LauncherShellMetrics.drawerFooterDividerY) + 1
    switch kind {
    case .settings, .social:
      let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
      SWTORDrawer(social: kind == .social, debug: model.debug, settings: snapshot.settings, navigation: navigation,
                  focus: $focus, actionFocus: $actionFocus, returnAction: $returnAction, close: close)
        .frame(width: 512, height: height)
        .background {
          if !opaque { shape.fill(.regularMaterial) }
          LinearGradient(colors: [Color(rgba: opaque ? 0x161217FF : 0x161217F5),
                                  Color(rgba: opaque ? 0x0B090DFF : 0x0B090DF5)],
                         startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.13)))
        .shadow(color: .black.opacity(0.55), radius: 18, x: -12)
    case .legal:
      LauncherLegalDrawerView(profile: .swtor, model: snapshot.legal, selectedLicenseID: Binding(
        get: { navigation.selectedLicenseID },
        set: { if let id = $0 { navigation.openLicense(id) } else { focus = navigation.closeLicense() } }
      ), returnScrollID: navigation.legalReturnScrollID, width: 512, height: height, focus: $focus,
         onClose: close, onOpenSettings: { model.openSettings() })
        .modifier(SWTORScrollIndicator(footer: footer))
    case .patchNotes:
      LauncherReleasesDrawerView(profile: .swtor, model: snapshot.releases, width: 512, height: height,
                                 focus: $focus, onOpenURL: { openURL($0) }, onClose: close)
        .modifier(SWTORScrollIndicator(footer: footer))
    }
  }

  private func dialog(_ modal: LauncherModal) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(modal.title).font(.inter(20, .semibold)).accessibilityAddTraits(.isHeader)
      if case .message(let text) = modal.body {
        Text(verbatim: text).font(.inter(14)).lineSpacing(4).foregroundStyle(palette.textMuted)
          .fixedSize(horizontal: false, vertical: true)
      }
      HStack(spacing: 10) {
        if let cancel = modal.secondaryAction {
          SWTORFocusableButton(action: cancel.action) { Text(cancel.title) }
            .focused($focus, equals: .modalSecondary)
            .buttonStyle(DialogStyle(primary: false, focused: focus == .modalSecondary))
        }
        SWTORFocusableButton(action: modal.primaryAction.action) { Text(modal.primaryAction.title) }
          .focused($focus, equals: .modalPrimary)
          .buttonStyle(DialogStyle(primary: true, focused: focus == .modalPrimary))
      }.padding(.top, 10)
    }
    .padding(24).frame(width: 392)
    .background(Color(rgba: 0x1C181CFF), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.16)))
    .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
  }
}

private struct FooterLinkStyle: ButtonStyle {
  let focused: Bool

  func makeBody(configuration: Configuration) -> some View {
    configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
      .modifier(FooterHover(focused: focused))
  }
}

private struct FooterHover: ViewModifier {
  let focused: Bool

  @Environment(\.launcherMoving) private var moving
  @Environment(\.isEnabled) private var enabled
  @Environment(\.launcherInteractionBlocked) private var blocked
  @Environment(\.keyboardNavigation) private var keyboardNavigation
  @State private var hovered = false

  func body(content: Content) -> some View {
    let interactive = enabled && !blocked
    content
      .foregroundStyle((hovered && interactive) || (focused && keyboardNavigation)
        ? LauncherPalette.swtor.accent : LauncherPalette.swtor.textPrimary)
      .contentShape(Rectangle())
      .pointerStyle(interactive ? .link : .default)
      .swtorFocusRing(focused, in: RoundedRectangle(cornerRadius: 6, style: .continuous), inset: -4)
      .onHover { hovered = $0 }
      .animation(moving ? .easeOut(duration: 0.14) : nil, value: hovered)
  }
}

private struct UtilityStyle: ButtonStyle {
  let focused: Bool

  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isEnabled) private var enabled
  @Environment(\.launcherInteractionBlocked) private var blocked

  func makeBody(configuration: Configuration) -> some View {
    let interactive = enabled && !blocked
    SWTORHoverBox { hovered in
      let hovering = hovered && interactive
      let fill = configuration.isPressed ? 0x302724EE : hovering ? 0x241E1ACC : 0x161210B3
      let borderOpacity = contrast == .increased ? (hovering ? 0.5 : 0.4) : (hovering ? 0.28 : 0.16)
      configuration.label.frame(height: 40)
        .background(Color(rgba: UInt32(fill)), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(borderOpacity)))
        .swtorFocusRing(focused, in: Capsule())
        .contentShape(Capsule())
    }
  }
}

private struct DialogStyle: ButtonStyle {
  let primary: Bool
  let focused: Bool

  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isEnabled) private var enabled

  func makeBody(configuration: Configuration) -> some View {
    SWTORHoverBox { hovered in
      let hovering = hovered && enabled
      let fill = primary ? LauncherPalette.swtor.toggleOn : Color.white.opacity(hovering ? 0.14 : 0.08)
      let borderOpacity = contrast == .increased ? (hovering ? 0.5 : 0.4) : (hovering ? 0.26 : 0.14)
      configuration.label.font(.inter(14, .medium)).frame(maxWidth: .infinity, minHeight: 38)
        .background(fill, in: Capsule())
        .brightness(primary && hovering ? 0.06 : 0)
        .overlay(Capsule().strokeBorder(.white.opacity(borderOpacity)))
        .contentShape(Capsule())
        .swtorFocusRing(focused, in: Capsule(), inset: primary ? -3 : 0)
        .opacity(configuration.isPressed ? 0.75 : 1)
    }
  }
}
