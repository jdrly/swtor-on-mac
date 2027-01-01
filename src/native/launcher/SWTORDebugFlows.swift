import SwiftUI

enum SWTORDebugFlow: String, CaseIterable {
  case install = "Fresh Install", play = "Play + Shaders", repair = "Repair Engine", logs = "Collect Logs"
  case update = "Update Flow", current = "Up to Date", offline = "Update Failed"
  case reset = "Reset Prefix", uninstall = "Uninstall", rollback = "Roll Back"

  var first: SWTORPreview {
    switch self {
    case .install: .installing
    case .play: .starting
    case .repair: .blocked
    case .logs: .maintenance
    case .update: .check
    case .current: .current
    case .offline: .offline
    case .reset: .resetAsk
    case .uninstall: .uninstallAsk
    case .rollback: .rollbackAsk
    }
  }
}

@MainActor
final class SWTORDebugFlows: ObservableObject {
  @Published var slow = false
  @Published var failNext = false
  @Published var dock = SWTORDockIcon.republic
  @Published var wallpaper = SWTORWallpaper.revan
  var automatic = false
  var legacy = false
  var recipes = false
  private(set) var screen = SWTORPreview.ready
  private var tick = 0
  private(set) var active = false
  private var timer: Task<Void, Never>?

  private var delay: Duration { .milliseconds(screen == .running ? 1000 : slow ? 350 : 100) }

  func show(_ preview: SWTORPreview, animated: Bool, on model: SWTORLauncherModel) {
    guard model.debug === self else { return }
    timer?.cancel()
    screen = preview
    tick = 0
    active = animated && duration > 0
    model.loadPreview(preview)
    guard active else { return }
    timer = Task { [weak model, weak self] in
      while !Task.isCancelled, let delay = self?.delay {
        do { try await Task.sleep(for: delay) } catch { return }
        guard !Task.isCancelled, let model, let self else { return }
        self.advance(on: model)
      }
    }
  }

  private var duration: Int {
    switch screen {
    case .starting, .blocked, .check, .fixed: 14
    case .shaders: 78
    case .installing, .update, .upgrade: 60
    case .reset, .rollback, .remove, .repair: 42
    case .collecting: 24
    case .running: Int.max
    default: 0
    }
  }

  func advance(on model: SWTORLauncherModel) {
    guard active, model.debug === self else { return }
    tick += 1
    if screen == .running {
      model.sessionChanged(.init(elapsedText: SWTORMotion.elapsed(Double(tick))))
      return
    }
    if failNext && tick >= duration / 2 && screen != .blocked && screen != .fixed && screen != .starting {
      failNext = false
      let failure: SWTORPreview
      switch screen {
      case .installing, .upgrade: failure = .installError
      case .check, .update: failure = .offline
      case .shaders: failure = .blocked
      case .repair: failure = .broken
      default: failure = .maintenance
      }
      show(failure, animated: false, on: model)
      if failure == .maintenance { model.showError("The simulated operation failed. Try again.") }
      return
    }
    if tick <= duration {
      model.updateDebugProgress(screen, fraction: Double(tick) / Double(duration))
      return
    }
    let next: SWTORPreview
    switch screen {
    case .starting: next = .shaders
    case .shaders: next = .running
    case .blocked: next = .repair
    case .repair: next = .fixed
    case .check: next = .offer
    case .update: next = .restart
    case .remove: next = .install
    case .rollback: next = .legacy
    case .collecting: next = .maintenance
    default: next = .ready
    }
    let logs = screen == .collecting
    show(next, animated: true, on: model)
    if logs { model.finishDebugLogs() }
  }
}

extension SWTORPreview {
  enum Group: String, CaseIterable {
    case stage = "Stages", updates = "Updates", settings = "Settings & Modals", errors = "Errors & Edge States"
  }

  var entry: (group: Group, title: String) {
    switch self {
    case .ready: (.stage, "Ready")
    case .readyDX9: (.stage, "Ready DX9")
    case .readyDX12: (.stage, "Ready DX12")
    case .scan: (.stage, "Checking setup")
    case .install: (.stage, "Install")
    case .installing: (.stage, "Installing")
    case .legacy: (.stage, "Previous version")
    case .upgrade: (.stage, "Upgrading")
    case .starting: (.stage, "Starting")
    case .shaders: (.stage, "Shaders")
    case .running: (.stage, "Running")
    case .repair: (.stage, "Repairing")
    case .fixed: (.stage, "Repaired")
    case .reset: (.stage, "Resetting")
    case .rollback: (.stage, "Rolling back")
    case .remove: (.stage, "Uninstalling")
    case .check: (.updates, "Checking")
    case .offer: (.updates, "Offer")
    case .update: (.updates, "Updating")
    case .restart: (.updates, "Restart")
    case .later: (.updates, "Restart pending")
    case .updated: (.updates, "Updated")
    case .current: (.updates, "Up to date")
    case .offline: (.updates, "Update failed")
    case .graphics: (.settings, "Graphics")
    case .input: (.settings, "Game & Input")
    case .maintenance: (.settings, "Maintenance")
    case .launcher: (.settings, "Launcher")
    case .legacyTools: (.settings, "Legacy tools")
    case .runningSettings: (.settings, "While running")
    case .collecting: (.settings, "Collecting logs")
    case .resetAsk: (.settings, "Confirm reset")
    case .rollbackAsk: (.settings, "Confirm rollback")
    case .uninstallAsk: (.settings, "Confirm removal")
    case .social: (.settings, "Social")
    case .legal: (.settings, "Legal info")
    case .patch: (.settings, "Patch notes")
    case .license: (.settings, "License")
    case .missing: (.errors, "Missing app")
    case .retry: (.errors, "Retry setup")
    case .installError: (.errors, "Install failed")
    case .broken: (.errors, "Repair failed")
    case .blocked: (.errors, "Play blocked")
    case .unsupported: (.errors, "Unsupported OS")
    case .minimum: (.errors, "Small · Ready")
    case .minimumShaders: (.errors, "Small · Shaders")
    case .minimumGraphics: (.errors, "Small · Graphics")
    }
  }
}


enum SWTORDebugLayout {
  static let width: CGFloat = 294
  static let gap: CGFloat = 12

  static func panelFrame(beside frame: CGRect, in bounds: CGRect) -> CGRect? {
    let x: CGFloat
    if frame.maxX + gap + width <= bounds.maxX { x = frame.maxX + gap }
    else if frame.minX - gap - width >= bounds.minX { x = frame.minX - gap - width }
    else { return nil }
    let height = min(620, bounds.height)
    let top = min(bounds.maxY, max(bounds.minY + height, frame.maxY))
    return CGRect(x: x, y: top - height, width: width, height: height)
  }
}
