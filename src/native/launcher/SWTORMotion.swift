import Foundation

enum SWTORMotion {
  static func active(visible: Bool, enabled: Bool, reduceMotion: Bool) -> Bool {
    visible && enabled && !reduceMotion
  }

  static func videoActive(visible: Bool, focused: Bool, enabled: Bool, reduceMotion: Bool) -> Bool {
    focused && active(visible: visible, enabled: enabled, reduceMotion: reduceMotion)
  }

  static func statusMarkerAnimates(status: LauncherStageStatus, hasSession: Bool) -> Bool {
    status.indicator == .spinner || (status.tone == .good && hasSession)
  }

  static func statusTimelineActive(status: LauncherStageStatus, hasSession: Bool, moving: Bool) -> Bool {
    moving && statusMarkerAnimates(status: status, hasSession: hasSession)
  }

  static func tabOffset(from selection: String, to pane: String, in tabs: [String], moving: Bool) -> CGFloat {
    guard moving, let current = tabs.firstIndex(of: selection), let target = tabs.firstIndex(of: pane) else { return 0 }
    return CGFloat((target - current).signum())
  }

  static func elapsed(_ interval: TimeInterval) -> String {
    let seconds = max(0, Int(interval))
    return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
  }

  static let bars = [7, 12, 16, 11, 9, 14, 18, 24, 19, 13, 9, 12, 16, 12, 9, 7, 10, 15, 11, 14, 18, 12, 16,
                     21, 25, 16, 12, 9, 13, 18, 14, 11, 16, 21, 25, 17, 12, 8, 11, 16, 12, 8, 10, 16, 21, 25]
}

struct SWTORScrollThumb: Equatable {
  let viewport: CGFloat
  let height: CGFloat
  let top: CGFloat

  init?(viewport: CGFloat, content: CGFloat, offset: CGFloat) {
    guard viewport > 0, content > viewport else { return nil }
    self.viewport = viewport
    height = min(viewport, max(24, viewport * viewport / content))
    top = (viewport - height) * min(1, max(0, offset / (content - viewport)))
  }
}
