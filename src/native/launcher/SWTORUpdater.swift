import Foundation
import Sparkle

@MainActor
final class SWTORUpdater: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
  private var controller: SPUStandardUpdaterController?
  private var pending: (() -> Void)?
  private let defaults: UserDefaults?
  private(set) var waitingVersion: String? {
    didSet {
      if oldValue != waitingVersion { onWaitingVersionChanged(waitingVersion) }
    }
  }
  var shouldPostponeRelaunch = false {
    didSet {
      guard !shouldPostponeRelaunch, let resume = pending else { return }
      pending = nil
      waitingVersion = nil
      resume()
    }
  }
  var offer: (String?) -> Void = { _ in }
  var onWaitingVersionChanged: (String?) -> Void = { _ in }
  let development: Bool
  let releaseCandidate: Bool

  static func isDevelopmentBuild(version: String?, channel: String?) -> Bool {
    if let version, version.contains("-rc.") { return false }
    if let version, version.contains("-dev.") { return true }
    return channel == "dev"
  }

  static func isReleaseCandidate(version: String?) -> Bool {
    version?.contains("-rc.") == true
  }

  init(
    version: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
    channel: String? = Bundle.main.object(forInfoDictionaryKey: "SWTORChannel") as? String,
    defaults: UserDefaults? = .standard
  ) {
    self.development = Self.isDevelopmentBuild(version: version, channel: channel)
    self.releaseCandidate = Self.isReleaseCandidate(version: version)
    self.defaults = defaults
    super.init()
  }

  func start() {
    let targetDefaults = defaults ?? .standard
    if development {
      // Sparkle persists its setter in the shared release preferences.
      var arguments = targetDefaults.volatileDomain(forName: UserDefaults.argumentDomain)
      arguments["SUEnableAutomaticChecks"] = false
      targetDefaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    } else if releaseCandidate {
      targetDefaults.register(defaults: ["SUEnableAutomaticChecks": true])
    }
    controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
    controller?.startUpdater()
  }

  var automatic: Bool {
    get { !development && (controller?.updater.automaticallyChecksForUpdates ?? false) }
    set { if !development { controller?.updater.automaticallyChecksForUpdates = newValue } }
  }

  func check() { controller?.checkForUpdates(nil) }

  func feedURLString(for updater: SPUUpdater) -> String? {
    defaults?.string(forKey: "SWTORUpdateFeedURL")
  }

  nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

  nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
    _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
  ) -> Bool { false }

  func handleShowingUpdate(_ handleShowingUpdate: Bool, version: String) {
    guard !handleShowingUpdate else { return }
    offer(version)
  }

  nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate item: SUAppcastItem,
                                                           state: SPUUserUpdateState) {
    let version = item.displayVersionString
    MainActor.assumeIsolated { self.handleShowingUpdate(handleShowingUpdate, version: version) }
  }

  nonisolated func standardUserDriverWillFinishUpdateSession() { MainActor.assumeIsolated { offer(nil) } }

  func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
               untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
    postpone(version: item.displayVersionString, installHandler)
  }

  func postpone(version: String? = nil, _ resume: @escaping () -> Void) -> Bool {
    guard shouldPostponeRelaunch else { return false }
    waitingVersion = version
    pending = resume
    return true
  }
}
