import SwiftUI

struct SWTORScrollIndicator: ViewModifier {
  var trailing: CGFloat = 8
  var footer: CGFloat = 0
  @State private var thumb: SWTORScrollThumb?
  @State private var lastThumb: SWTORScrollThumb?
  @Environment(\.launcherMoving) private var moving
  @Environment(\.colorSchemeContrast) private var contrast

  func body(content: Content) -> some View {
    let shown = thumb ?? lastThumb
    content
      .scrollIndicators(.never)
      .onScrollGeometryChange(for: SWTORScrollThumb?.self) { geometry in
        let insets = geometry.contentInsets
        return SWTORScrollThumb(viewport: geometry.containerSize.height,
                                content: geometry.contentSize.height + insets.top + insets.bottom,
                                offset: geometry.contentOffset.y + insets.top)
      } action: { _, value in
        thumb = value
        if let value { lastThumb = value }
      }
      .overlay {
        Capsule().fill(.white.opacity(contrast == .increased ? 0.6 : 0.28))
          .frame(width: 4, height: shown?.height ?? 0)
          .offset(y: shown?.top ?? 0)
          .frame(height: shown?.viewport ?? 0, alignment: .top)
          .padding(.trailing, trailing).padding(.bottom, footer)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
          .animation(nil, value: shown)
          .opacity(thumb == nil ? 0 : 1)
          .animation(moving ? .easeOut(duration: 0.14) : nil, value: thumb != nil)
          .allowsHitTesting(false).accessibilityHidden(true)
      }
  }
}
