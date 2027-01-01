import SwiftUI

enum SWTORWallpaper: String, CaseIterable, Identifiable {
  case revan, nihilus, jadus, lana, theron, rikan, sahar, nul

  static let key = "LauncherWallpaper"
  var id: String { rawValue }

  static func resolved(_ rawValue: String?) -> Self {
    rawValue.flatMap(Self.init(rawValue:)) ?? .revan
  }

  var title: String {
    switch self {
    case .revan: "Darth Revan"
    case .nihilus: "Darth Nihilus"
    case .jadus: "Darth Jadus"
    case .lana: "Lana Beniko"
    case .theron: "Theron Shan"
    case .rikan: "Ri'kan"
    case .sahar: "Sa'har Kateen"
    case .nul: "Darth Nul"
    }
  }

  var resourceName: String {
    self == .revan ? "swtor-background.jpg" : "wallpaper-\(rawValue).jpg"
  }

  var previewFocus: UnitPoint {
    switch self {
    case .revan: .init(x: 0.70, y: 0.25)
    case .nihilus: .init(x: 0.72, y: 0.22)
    case .jadus: .init(x: 0.70, y: 0.20)
    case .lana, .nul: .init(x: 0.74, y: 0.18)
    case .theron, .sahar: .init(x: 0.72, y: 0.18)
    case .rikan: .init(x: 0.70, y: 0.18)
    }
  }

  @MainActor var image: NSImage? { Kit.art(resourceName) ?? Kit.art(Self.revan.resourceName) }
}

struct SWTORStoredWallpaperPicker: View {
  @AppStorage(SWTORWallpaper.key) private var selection = SWTORWallpaper.revan

  var body: some View { SWTORWallpaperPicker(selection: $selection) }
}

struct DebugWallpaperPicker: View {
  @ObservedObject var debug: SWTORDebugFlows

  var body: some View { SWTORWallpaperPicker(selection: $debug.wallpaper) }
}

private struct SWTORWallpaperPicker: View {
  @Binding var selection: SWTORWallpaper
  @Environment(\.colorSchemeContrast) private var contrast
  @FocusState private var focus: SWTORWallpaper?
  private let palette = LauncherPalette.swtor

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      LauncherDrawerSectionHeader(title: "Wallpapers")
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
        ForEach(SWTORWallpaper.allCases) { wallpaper in
          let current = selection == wallpaper
          let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
          SWTORFocusableButton {
            selection = wallpaper
          } label: {
            Color(rgba: 0x161217FF)
              .frame(height: 100)
              .overlay { thumbnail(wallpaper) }
              .overlay(LinearGradient(stops: [
                .init(color: Color(rgba: 0x09080B00), location: 0.38),
                .init(color: Color(rgba: 0x09080BFF).opacity(0.9), location: 1),
              ], startPoint: .top, endPoint: .bottom))
              .overlay(alignment: .bottomLeading) {
                Text(wallpaper.title).font(.inter(13.5, .semibold)).tracking(-0.25)
                  .foregroundStyle(palette.textPrimary).lineLimit(1)
                  .padding(.leading, 12).padding(.bottom, 9)
              }
              .overlay(alignment: .topTrailing) { badge(current).padding(10) }
              .clipShape(shape)
              .overlay(shape.strokeBorder(current ? Color(rgba: 0xFF5749FF) : .white.opacity(contrast == .increased ? 0.4 : 0.12),
                                          lineWidth: current ? 1.5 : 1))
              .overlay {
                if focus == wallpaper {
                  shape.inset(by: 3).strokeBorder(palette.accent, lineWidth: 2).allowsHitTesting(false)
                }
              }
              .contentShape(shape)
          }
          .buttonStyle(.plain).pointerStyle(.link)
          .focused($focus, equals: wallpaper)
          .accessibilityLabel(wallpaper.title)
          .accessibilityAddTraits(current ? .isSelected : [])
        }
      }
      Text("Choose the artwork shown behind the launcher.")
        .font(.inter(12.5)).tracking(-0.16).foregroundStyle(palette.textMuted).frame(height: 18)
    }
  }

  private func thumbnail(_ wallpaper: SWTORWallpaper) -> some View {
    GeometryReader { proxy in
      if let image = wallpaper.image {
        let size = proxy.size
        let scale = max(size.width / image.size.width, size.height / image.size.height)
        let width = image.size.width * scale
        let height = image.size.height * scale
        let focus = wallpaper.previewFocus
        Image(nsImage: image).resizable()
          .frame(width: width, height: height)
          .offset(x: (size.width - width) * focus.x, y: (size.height - height) * focus.y)
          .accessibilityHidden(true)
      }
    }
  }

  private func badge(_ current: Bool) -> some View {
    ZStack {
      Circle().fill(Color(rgba: current ? 0xD82D21FF : 0x09080B66))
      Circle().strokeBorder(current ? Color(rgba: 0xFF756B77) : .white.opacity(contrast == .increased ? 0.55 : 0.28))
      if current { SWTORIcon("check", 13).foregroundStyle(.white) }
    }
    .frame(width: 20, height: 20)
  }
}
