import AppKit
import SwiftUI

private enum KeyboardNavigationKey: EnvironmentKey {
  static let defaultValue = false
}

private enum InteractionBlockedKey: EnvironmentKey {
  static let defaultValue = false
}

private enum FocusMonitorKey: EnvironmentKey {
  static let defaultValue: SWTORFocusMonitor? = nil
}

extension EnvironmentValues {
  var keyboardNavigation: Bool {
    get { self[KeyboardNavigationKey.self] }
    set { self[KeyboardNavigationKey.self] = newValue }
  }

  var launcherInteractionBlocked: Bool {
    get { self[InteractionBlockedKey.self] }
    set { self[InteractionBlockedKey.self] = newValue }
  }

  var swtorFocusMonitor: SWTORFocusMonitor? {
    get { self[FocusMonitorKey.self] }
    set { self[FocusMonitorKey.self] = newValue }
  }
}

@MainActor
final class SWTORFocusMonitor: ObservableObject {
  static let shared = SWTORFocusMonitor()

  @Published private(set) var keyboardNavigation = false
  @Published private(set) var hasFocusedControl = false

  private var activeWindows = 0
  private var focusedIDs = Set<UUID>()
  private let token = MonitorToken()

  private struct UncheckedHandle: @unchecked Sendable {
    let value: Any
  }

  private final class MonitorToken: @unchecked Sendable {
    var handle: UncheckedHandle?

    deinit {
      guard let handle else { return }
      if Thread.isMainThread {
        NSEvent.removeMonitor(handle.value)
      } else {
        DispatchQueue.main.async { NSEvent.removeMonitor(handle.value) }
      }
    }
  }

  func start() {
    activeWindows += 1
    guard token.handle == nil else { return }
    let mask: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown]
    guard let monitor = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
      MainActor.assumeIsolated {
        guard let self else { return }
        switch event.type {
        case .leftMouseDown, .rightMouseDown:
          if self.keyboardNavigation { self.keyboardNavigation = false }
        case .keyDown:
          if !event.modifierFlags.contains(.command), Self.isNavigationKey(event.keyCode) {
            if !self.keyboardNavigation { self.keyboardNavigation = true }
          }
        default:
          break
        }
      }
      return event
    }) else { return }
    token.handle = UncheckedHandle(value: monitor)
  }

  func stop() {
    activeWindows = max(0, activeWindows - 1)
    guard activeWindows == 0, let handle = token.handle else { return }
    NSEvent.removeMonitor(handle.value)
    token.handle = nil
  }

  func setFocused(_ id: UUID, _ focused: Bool) {
    if focused {
      focusedIDs.insert(id)
    } else {
      focusedIDs.remove(id)
    }
    let any = !focusedIDs.isEmpty
    if hasFocusedControl != any {
      hasFocusedControl = any
    }
  }

  // Tab (48), Return (36), Enter (76), Space (49), Escape (53),
  // Left (123), Right (124), Down (125), Up (126).
  private static func isNavigationKey(_ keyCode: UInt16) -> Bool {
    switch keyCode {
    case 36, 48, 49, 53, 76, 123, 124, 125, 126: true
    default: false
    }
  }
}

struct SWTORFocusRingModifier<S: InsettableShape>: ViewModifier {
  let active: Bool
  let shape: S
  let inset: CGFloat

  @Environment(\.keyboardNavigation) private var keyboardNavigation
  @Environment(\.swtorFocusMonitor) private var focusMonitor
  @ObservedObject private var sharedMonitor = SWTORFocusMonitor.shared
  @State private var token = UUID()

  func body(content: Content) -> some View {
    let showRing = active && (focusMonitor != nil ? keyboardNavigation : sharedMonitor.keyboardNavigation)
    content
      .overlay {
        if showRing {
          ring.allowsHitTesting(false)
        }
      }
      .onAppear {
        if active { focusMonitor?.setFocused(token, true) }
      }
      .onChange(of: active) { _, focused in
        focusMonitor?.setFocused(token, focused)
      }
      .onDisappear {
        focusMonitor?.setFocused(token, false)
      }
  }

  @ViewBuilder
  private var ring: some View {
    if inset < 0 {
      shape.strokeBorder(LauncherPalette.swtor.accent, lineWidth: 2).padding(inset)
    } else {
      shape.inset(by: inset).strokeBorder(LauncherPalette.swtor.accent, lineWidth: 2)
    }
  }
}

struct SWTORHoverBox<Content: View>: View {
  @State private var hovered = false
  @ViewBuilder let content: (Bool) -> Content

  var body: some View {
    content(hovered).onHover { hovered = $0 }
  }
}

extension View {
  func swtorFocusRing<S: InsettableShape>(
    _ focused: Bool,
    in shape: S,
    inset: CGFloat = 0
  ) -> some View {
    modifier(SWTORFocusRingModifier(active: focused, shape: shape, inset: inset))
  }
}
