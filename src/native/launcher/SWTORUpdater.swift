import Foundation
import Sparkle

@MainActor
final class SWTORUpdater: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
  private var controller: SPUStandardUpdaterController?
  private var pending: (() -> Void)?
  private(set) var waitingVersion: String?
  var shouldPostponeRelaunch = false {
    didSet {
      guard !shouldPostponeRelaunch, let resume = pending else { return }
      pending = nil
      waitingVersion = nil
      resume()
    }
  }
  var offer: (String?) -> Void = { _ in }
  let development = Bundle.main.object(forInfoDictionaryKey: "SWTORChannel") as? String == "dev"

  func start() {
    if development {
      // Sparkle persists its setter in the shared release preferences.
      let defaults = UserDefaults.standard
      var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
      arguments["SUEnableAutomaticChecks"] = false
      defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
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
    UserDefaults.standard.string(forKey: "SWTORUpdateFeedURL")
  }

  nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

  nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
    _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
  ) -> Bool { false }

  nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate item: SUAppcastItem,
                                                  state: SPUUserUpdateState) {
    let version = item.displayVersionString
    MainActor.assumeIsolated { offer(version) }
  }

  nonisolated func standardUserDriverWillFinishUpdateSession() { MainActor.assumeIsolated { offer(nil) } }

  func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
               untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
    guard postpone(installHandler) else { return false }
    waitingVersion = item.displayVersionString
    return true
  }

  func postpone(_ resume: @escaping () -> Void) -> Bool {
    guard shouldPostponeRelaunch else { return false }
    pending = resume
    return true
  }
}
