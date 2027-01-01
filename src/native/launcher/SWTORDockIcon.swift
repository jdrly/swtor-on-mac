import SwiftUI

enum SWTORDockIcon: String, CaseIterable {
  case republic, revan, malgus, jadus, nihilus, lana, theron, rikan, sahar, nul

  static let key = "LauncherDockIcon"

  var title: String {
    switch self {
    case .republic: "Old Republic"
    case .revan: "Revan"
    case .malgus: "Darth Malgus"
    case .jadus: "Darth Jadus"
    case .nihilus: "Darth Nihilus"
    case .lana: "Lana Beniko"
    case .theron: "Theron Shan"
    case .rikan: "Ri'kan"
    case .sahar: "Sa'har Kateen"
    case .nul: "Darth Nul"
    }
  }

  @MainActor var image: NSImage? { Kit.art("dock-" + rawValue + ".icns") }

  @MainActor func apply() {
    NSApp.applicationIconImage = self == .republic ? nil : image
  }
}

struct SWTORStoredDockPicker: View {
  @AppStorage(SWTORDockIcon.key) private var selection = SWTORDockIcon.republic

  var body: some View {
    SWTORDockPicker(selection: $selection, apply: { $0.apply() })
  }
}

struct SWTORDockPicker: View {
  @Binding var selection: SWTORDockIcon
  let apply: (SWTORDockIcon) -> Void
  @Environment(\.colorSchemeContrast) private var contrast
  @FocusState private var focus: SWTORDockIcon?
  @State private var hovered: SWTORDockIcon?

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      LauncherDrawerSectionHeader(title: "App Icon")
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
        ForEach(SWTORDockIcon.allCases, id: \.self) { icon in
          let current = icon == selection
          let hovering = hovered == icon
          let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
          SWTORFocusableButton {
            selection = icon
            apply(icon)
          } label: {
            VStack(spacing: 2) {
              if let image = icon.image {
                Image(nsImage: image).resizable().frame(width: 112, height: 112).accessibilityHidden(true)
              }
              Text(icon.title).font(.inter(15, .medium))
            }
            .frame(maxWidth: .infinity, minHeight: 148)
            .background(current
              ? LauncherPalette.swtor.toggleOn.opacity(hovering ? 0.22 : 0.16)
              : .white.opacity(hovering ? 0.10 : 0.06), in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(
              current ? Color(rgba: 0xFF5749FF) : .white.opacity(contrast == .increased ? (hovering ? 0.5 : 0.4) : hovering ? 0.26 : 0.12),
              lineWidth: current ? 1.5 : 1
            ))
            .overlay(alignment: .topTrailing) { badge(current).padding(10) }
            .swtorFocusRing(focus == icon, in: shape, inset: 3)
            .contentShape(shape)
          }
          .buttonStyle(.plain).pointerStyle(.link)
          .focused($focus, equals: icon)
          .onHover { inside in
            if inside { hovered = icon }
            else if hovered == icon { hovered = nil }
          }
          .accessibilityLabel(icon.title)
          .accessibilityAddTraits(current ? .isSelected : [])
        }
      }
      Text("Choose which icon appears in the Dock.").font(.inter(12.5)).foregroundStyle(LauncherPalette.swtor.textMuted)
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
