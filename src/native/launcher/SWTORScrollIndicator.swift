import SwiftUI

struct SWTORScrollIndicator: ViewModifier {
  var trailing: CGFloat = 8
  var footer: CGFloat = 0
  @State private var thumb: SWTORScrollThumb?
  @Environment(\.launcherMoving) private var moving
  @Environment(\.colorSchemeContrast) private var contrast

  func body(content: Content) -> some View {
    content
      .scrollIndicators(.never)
      .onScrollGeometryChange(for: SWTORScrollThumb?.self) { geometry in
        let insets = geometry.contentInsets
        return SWTORScrollThumb(viewport: geometry.containerSize.height,
                                content: geometry.contentSize.height + insets.top + insets.bottom,
                                offset: geometry.contentOffset.y + insets.top)
      } action: { _, value in
        thumb = value
      }
      .overlay(alignment: .bottomTrailing) {
        ZStack(alignment: .bottomTrailing) {
          if let thumb {
            Capsule().fill(.white.opacity(contrast == .increased ? 0.6 : 0.28))
              .frame(width: 4, height: thumb.height)
              .offset(y: thumb.top)
              .frame(height: thumb.viewport, alignment: .top)
              .padding(.trailing, trailing).padding(.bottom, footer)
              .transaction { $0.animation = nil }
              .transition(.opacity)
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .allowsHitTesting(false).accessibilityHidden(true)
        .animation(moving ? .easeOut(duration: 0.14) : nil, value: thumb != nil)
      }
  }
}
