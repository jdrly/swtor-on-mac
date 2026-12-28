import SwiftUI

enum SWTORDockIcon: String, CaseIterable {
  case republic, revan, malgus, jadus

  static let key = "LauncherDockIcon"

  var title: String {
    switch self {
    case .republic: "Old Republic"
    case .revan: "Revan"
    case .malgus: "Darth Malgus"
    case .jadus: "Darth Jadus"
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

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      LauncherDrawerSectionHeader(title: "App Icon")
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
        ForEach(SWTORDockIcon.allCases, id: \.self) { icon in
          let current = icon == selection
          let shape = RoundedRectangle(cornerRadius: 16)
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
            .background(current ? LauncherPalette.swtor.toggleOn.opacity(0.16) : .white.opacity(0.06), in: shape)
            .overlay(shape.strokeBorder(current ? LauncherPalette.swtor.accent : .white.opacity(contrast == .increased ? 0.4 : 0.12)))
            .overlay(alignment: .topTrailing) {
              ZStack {
                Circle().fill(current ? LauncherPalette.swtor.toggleOn : .black.opacity(0.16))
                Circle().strokeBorder(.white.opacity(0.25))
                if current { SWTORIcon("check", 14) }
              }.frame(width: 20, height: 20).padding(14)
            }
            .contentShape(shape)
          }
          .buttonStyle(.plain).accessibilityAddTraits(current ? .isSelected : [])
        }
      }
      Text("Choose which icon appears in the Dock.").font(.inter(12.5)).foregroundStyle(LauncherPalette.swtor.textMuted)
    }
  }
}
