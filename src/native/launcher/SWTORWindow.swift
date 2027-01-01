import SwiftUI

private enum LauncherMovingKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  var launcherMoving: Bool {
    get { self[LauncherMovingKey.self] }
    set { self[LauncherMovingKey.self] = newValue }
  }
}

extension Font {
  enum InterWeight: Int { case regular = 400, medium = 500, semibold = 600, bold = 700 }

  @MainActor private static let interDescriptor: CTFontDescriptor = {
    let url = Kit.resources.appendingPathComponent("Fonts/Inter.ttf")
    let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
    guard let descriptor = descriptors?.first else { preconditionFailure("Missing Inter") }
    return descriptor
  }()

  @MainActor static func inter(_ size: CGFloat, _ weight: InterWeight = .regular) -> Font {
    let wght = 0x77676874 as NSNumber
    let descriptor = CTFontDescriptorCreateCopyWithVariation(interDescriptor, wght, CGFloat(weight.rawValue))
    return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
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

  var body: some View {
    Button(action: action, label: label)
      .focusable(enabled).focusEffectDisabled()
      .onKeyPress(keys: [.space, .return], phases: .down) { _ in
        guard enabled else { return .ignored }
        action()
        return .handled
      }
  }
}

private struct DebugBackdrop: View {
  @ObservedObject var debug: SWTORDebugFlows
  let animations: Bool
  let model: SWTORLauncherModel

  var body: some View { WallpaperImage(wallpaper: debug.wallpaper, animations: animations, model: model) }
}

private struct WallpaperImage: View {
  let wallpaper: SWTORWallpaper
  let animations: Bool
  let model: SWTORLauncherModel
  @Environment(\.kitChrome) private var chrome
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ZStack {
      if let image = wallpaper.image {
        Image(nsImage: image).resizable().scaledToFill()
      }
      if chrome == .window && animations && !reduceMotion {
        SWTORWallpaperVideoView(wallpaper: wallpaper, model: model, reduceMotion: reduceMotion)
          .id(wallpaper).transition(.identity).allowsHitTesting(false)
      }
    }
  }
}

struct SWTORWindow: View {
  @AppStorage(SWTORWallpaper.key) private var storedWallpaper = SWTORWallpaper.revan
  @Environment(\.kitChrome) private var chrome
  @Environment(\.colorSchemeContrast) private var contrast
  @ObservedObject var model: SWTORLauncherModel
  @ObservedObject var navigation: LauncherNavigationState
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var opaque
  @FocusState private var focus: LauncherFocusTarget?
  @FocusState private var actionFocus: String?
  @State private var returnAction: String?
  private let palette = LauncherPalette.swtor

  var body: some View {
    let snapshot = model.snapshot
    let moving = SWTORMotion.active(visible: model.windowVisible, enabled: model.animations, reduceMotion: reduceMotion)
    let covered = navigation.activeDrawer != nil || snapshot.modal != nil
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
          SWTORStage(stage: snapshot.stage, actions: snapshot.actions, moving: moving, compact: size.height < 640)
            .disabled(model.collectingLogs)
            .frame(width: 364)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 60)
          footer.padding(.horizontal, 60).padding(.top, 31).padding(.bottom, 20)
        }
        .disabled(covered).accessibilityHidden(covered).allowsHitTesting(!covered)
        if let kind = navigation.activeDrawer {
          Color(rgba: 0x00000035).contentShape(Rectangle()).onTapGesture { close() }
            .accessibilityHidden(true).zIndex(1)
          drawer(kind, snapshot, height: size.height - 24)
            .frame(width: 512, height: size.height - 24)
            .background {
              if !opaque { Rectangle().fill(.regularMaterial) }
              LinearGradient(colors: [Color(rgba: opaque ? 0x161217FF : 0x161217F5),
                                      Color(rgba: opaque ? 0x0B090DFF : 0x0B090DF5)],
                             startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28))
            .overlay(RoundedRectangle(cornerRadius: 28).strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.13)))
            .shadow(color: .black.opacity(0.55), radius: 36, x: -12)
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
        }
      }
      .frame(width: size.width, height: size.height)
      .overlayPreferenceValue(LauncherMenuAnchor.self) { menu in
        if let menu, navigation.settingsMenuID == menu.id, snapshot.modal == nil {
          GeometryReader { proxy in
            Color.clear.contentShape(Rectangle()).onTapGesture { navigation.settingsMenuID = nil }
            LauncherSettingsMenuPanel(menu: menu, trigger: proxy[menu.bounds], height: proxy.size.height)
              .accessibilityAddTraits(.isModal)
          }
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 16))
    }
    .focusEffectDisabled()
    .scrollIndicators(.never)
    .environment(\.launcherMoving, moving)
    .environmentObject(navigation)
    .environment(\.launcherPalette, palette)
    .foregroundStyle(palette.textPrimary)
    .preferredColorScheme(.dark)
    .animation(moving ? .interpolatingSpring(stiffness: 480, damping: 43) : nil, value: navigation.activeDrawer)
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
      } else if navigation.activeDrawer != nil, let action = returnAction {
        actionFocus = action
        returnAction = nil
      }
    }
  }

  private func backdrop(_ size: CGSize) -> some View {
    let scale = max(size.width / 1100, size.height / 700)
    return palette.base
      .overlay(alignment: .topLeading) {
        Group {
          if let debug = model.debug { DebugBackdrop(debug: debug, animations: model.animations, model: model) }
          else { WallpaperImage(wallpaper: storedWallpaper, animations: model.animations, model: model) }
        }
        .frame(width: 1120 * scale, height: 700 * scale).clipped()
        .offset(x: -20 * scale)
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
      .focused($focus, equals: .stagePatchNotes)
      SWTORFocusableButton { navigation.openDrawer(.social, from: .topSocial) } label: {
        SWTORIcon("brand-discord-filled", 22).frame(width: 40)
      }
      .accessibilityLabel("Social").help("Social").focused($focus, equals: .topSocial)
      SWTORFocusableButton { model.openSettings() } label: {
        SWTORIcon("sliders-horizontal", 18).frame(width: 40)
      }
      .accessibilityLabel("Settings").help("Settings").focused($focus, equals: .topSettings)
    }
    .buttonStyle(UtilityStyle()).layoutPriority(1)
  }

  private var footer: some View {
    HStack(spacing: 12) {
      Link("swonmac.com", destination: LauncherProfile.swtor.websiteLinks[0].url)
      Divider().frame(height: 13)
      Link("onmac.io", destination: URL(string: "https://onmac.io")!)
      Divider().frame(height: 13)
      SWTORFocusableButton { navigation.openDrawer(.legal, from: .footerLegal) } label: {
        HStack(spacing: 6) { SWTORIcon("info", 14); Text("Legal info") }
      }
      .focused($focus, equals: .footerLegal)
      Spacer()
      Text("v" + SWTORApp.version).foregroundStyle(palette.textMuted)
    }
    .buttonStyle(FooterLinkStyle()).font(.inter(13, .medium)).frame(height: 32)
  }

  private func close() { focus = navigation.closeDrawer() }

  @ViewBuilder
  private func drawer(_ kind: LauncherDrawerKind, _ snapshot: LauncherSnapshot, height: CGFloat) -> some View {
    let footer = max(44, LauncherShellMetrics.drawerHeight - LauncherShellMetrics.drawerFooterDividerY) + 1
    switch kind {
    case .settings, .social:
      SWTORDrawer(social: kind == .social, debug: model.debug, settings: snapshot.settings, navigation: navigation,
                  focus: $focus, actionFocus: $actionFocus, returnAction: $returnAction, close: close)
    case .legal:
      LauncherLegalDrawerView(profile: .swtor, model: snapshot.legal, selectedLicenseID: Binding(
        get: { navigation.selectedLicenseID },
        set: { if let id = $0 { navigation.openLicense(id) } else { focus = navigation.closeLicense() } }
      ), returnScrollID: navigation.legalReturnScrollID, width: 512, height: height, focus: $focus,
         onClose: close, onOpenSettings: { model.openSettings() })
        .modifier(SWTORScrollIndicator(footer: footer))
    case .patchNotes:
      LauncherReleasesDrawerView(profile: .swtor, model: snapshot.releases, width: 512, height: height,
                                 focus: $focus, onOpenURL: { if model.debug == nil { NSWorkspace.shared.open($0) } }, onClose: close)
        .modifier(SWTORScrollIndicator(footer: footer))
        .id(snapshot.releases.offeredVersion)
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
    .background(Color(rgba: 0x1C181CFF), in: RoundedRectangle(cornerRadius: 22))
    .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.16)))
    .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
  }
}

private struct FooterLinkStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
      .modifier(FooterHover())
  }
}

private struct FooterHover: ViewModifier {
  @Environment(\.launcherMoving) private var moving
  @Environment(\.isEnabled) private var enabled
  @Environment(\.isFocused) private var focused
  @State private var hovered = false

  func body(content: Content) -> some View {
    content
      .foregroundStyle(hovered || focused ? LauncherPalette.swtor.accent : LauncherPalette.swtor.textPrimary)
      .contentShape(Rectangle())
      .background { if enabled { LinkCursor() } }
      .onHover { hovered = $0 }
      .animation(moving ? .easeOut(duration: 0.14) : nil, value: hovered)
  }
}

private struct LinkCursor: NSViewRepresentable {
  final class CursorView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func resetCursorRects() {
      addCursorRect(bounds, cursor: NSCursor.pointingHand)
    }
  }

  func makeNSView(context: Context) -> CursorView { CursorView() }
  func updateNSView(_ view: CursorView, context: Context) {}
}

private struct UtilityStyle: ButtonStyle {
  @Environment(\.colorSchemeContrast) private var contrast

  func makeBody(configuration: Configuration) -> some View {
    configuration.label.frame(height: 40)
      .background(Color(rgba: configuration.isPressed ? 0x302724EE : 0x161210B3), in: Capsule())
      .overlay(Capsule().strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.16))).contentShape(Capsule())
  }
}

private struct DialogStyle: ButtonStyle {
  let primary: Bool
  let focused: Bool

  @Environment(\.colorSchemeContrast) private var contrast

  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.inter(14, .medium)).frame(maxWidth: .infinity, minHeight: 38)
      .background(primary ? LauncherPalette.swtor.toggleOn : Color.white.opacity(0.08), in: Capsule())
      .overlay(Capsule().strokeBorder(.white.opacity(contrast == .increased ? 0.4 : 0.14))).contentShape(Capsule())
      .overlay {
        if focused {
          Capsule().strokeBorder(LauncherPalette.swtor.accent, lineWidth: 2).padding(-3).allowsHitTesting(false)
        }
      }
      .opacity(configuration.isPressed ? 0.75 : 1)
  }
}
