import Foundation

struct SWTORHandoff: Sendable {
  enum Owner: Sendable { case launcher, official, game, other, unknown }
  enum Receipt: Equatable, Sendable {
    case passed(pid_t)
    case failed(String?)

    var isFailed: Bool {
      if case .failed = self { return true }
      return false
    }

    var failureReason: String? {
      if case .failed(let reason) = self { return reason }
      return nil
    }

    static func read(_ file: URL, since start: Date) -> Self? {
      readWithDate(file, since: start)?.receipt
    }

    static func readWithDate(_ file: URL, since start: Date) -> (receipt: Self, modified: Date)? {
      guard let info = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey, .fileSizeKey]),
            info.isRegularFile == true, let date = info.contentModificationDate, date >= start,
            let size = info.fileSize, size < 65536, let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
      let lines = text.split(whereSeparator: \.isNewline)
      guard let first = lines.first, first.hasPrefix("wine_pid="), let pid = pid_t(first.dropFirst(9)), pid > 0 else { return nil }
      if let last = lines.last {
        if last == "verification=failed" { return (.failed(nil), date) }
        if last.hasPrefix("verification=failed:") {
          let raw = String(last.dropFirst("verification=failed:".count))
          let cleaned = raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
          let detail = String(String.UnicodeScalarView(cleaned)).trimmingCharacters(in: .whitespacesAndNewlines)
          return (.failed(detail.isEmpty ? nil : detail), date)
        }
      }
      guard lines.last == "verification=passed", lines.contains("generation=arm64"),
            lines.contains("exe=swtor.exe") || lines.contains("exe=swtor_RC2.exe") else { return nil }
      return (.passed(pid), date)
    }
  }

  static func failureMessage(for reason: String?) -> String {
    guard let reason = reason?.trimmingCharacters(in: .whitespacesAndNewlines), !reason.isEmpty else {
      return "Launch verification failed. Repair the engine or collect logs in Maintenance."
    }
    if reason == "components" {
      return "Repair the engine before trying again (launch verification failed: components)."
    }
    return "Launch verification failed (\(reason)). Repair the engine or collect logs in Maintenance."
  }

  let began: Date
  private var deadline: Date?
  private(set) var focusPending = true
  private var request: (pid: pid_t, matches: Bool)?

  init(now: Date) { began = now }

  mutating func activated(_ owner: Owner) {
    if owner == .game || owner == .other { focusPending = false }
  }

  mutating func requested(pid: pid_t, prefix: String, expected: URL) {
    guard pid > 0 else { return }
    request = (pid, Self.matches(prefix, expected))
  }

  private static func matches(_ path: String, _ expected: URL) -> Bool {
    path.hasPrefix("/") && URL(fileURLWithPath: path).resolvingSymlinksInPath().path == expected.resolvingSymlinksInPath().path
  }

  mutating func waiting(now: Date, official: Bool, receipt: Receipt?, live: Bool) -> Bool {
    if receipt?.isFailed == true { return false }
    if case .passed = receipt {
      deadline = nil
      return live
    }
    if official {
      deadline = nil
      return true
    }
    let limit = deadline ?? now.addingTimeInterval(20)
    deadline = limit
    return now < limit
  }

  mutating func takeFocus(pid: pid_t, regularGame: Bool, prefix: String?, expected: URL,
                          owner: Owner, active: Bool) -> Bool {
    activated(owner)
    guard focusPending, active, owner == .launcher, regularGame, pid > 0 else { return false }
    let notified = request?.pid == pid
    if notified && request?.matches == false { return false }
    guard prefix.map({ Self.matches($0, expected) }) ?? notified else { return false }
    focusPending = false
    return true
  }
}

struct SWTORSessionState: Sendable {
  enum Game: Equatable, Sendable { case accessory, regular }
  enum Action: Equatable, Sendable { case keep, official, game, failed(String?) }

  var handoff: SWTORHandoff?
  private var officialSince: Date?
  var finishOnShow: Bool { handoff != nil && officialSince == nil }
  var receiptSince: Date? { officialSince ?? handoff?.began }

  init(handoff: SWTORHandoff? = nil) { self.handoff = handoff }

  mutating func refresh(now: Date, official: Date?, receipt: SWTORHandoff.Receipt?,
                        live: Bool, game: Game?) -> Action? {
    if handoff == nil, officialSince != nil, official == nil, game == nil {
      // I can observe an existing session without having permission to take focus.
      handoff = SWTORHandoff(now: now)
      handoff?.activated(.other)
    }
    if case .failed(let reason) = receipt, game == nil, handoff != nil || officialSince != nil {
      handoff = nil
      officialSince = nil
      return .failed(reason)
    }
    if handoff?.waiting(now: now, official: official != nil && game == nil,
                        receipt: receipt, live: live || game != nil) == true {
      if game == nil, officialSince != nil, let official {
        officialSince = official
        return .official
      }
      if game != .regular { return .keep }
    } else {
      handoff = nil
    }
    officialSince = game == nil ? official : nil
    if game != nil { return .game }
    return official == nil ? nil : .official
  }
}

struct SWTORSessionTracker: Equatable, Sendable {
  enum TargetKind: Equatable, Sendable { case official, game }
  enum Event: Equatable, Sendable {
    case starting
    case running(start: Date, targetTitle: String?)
    case ended
    case failed(String)
  }

  struct ActiveTarget: Equatable, Sendable {
    let pid: pid_t
    let kind: TargetKind
    let start: Date
    let title: String?
  }

  private(set) var active: ActiveTarget?
  private(set) var starting = false
  private var hasSession = false

  mutating func beginStarting() -> Event? {
    active = nil
    hasSession = true
    if starting { return nil }
    starting = true
    return .starting
  }

  mutating func clearDeadTargetIfNeeded(alive: Bool) {
    if !alive, active != nil {
      active = nil
    }
  }

  mutating func apply(action: SWTORSessionState.Action?, pid: pid_t?, kind: TargetKind?,
                      launchDate: Date?, title: String?, now: Date) -> Event? {
    switch action {
    case .keep:
      return nil
    case .official, .game:
      guard let pid, let kind else { return nil }
      if let current = active, current.pid == pid, current.kind == kind {
        return nil
      }
      let start = launchDate ?? now
      active = ActiveTarget(pid: pid, kind: kind, start: start, title: title)
      starting = false
      hasSession = true
      return .running(start: start, targetTitle: title)
    case .failed(let reason):
      active = nil
      starting = false
      hasSession = false
      return .failed(SWTORHandoff.failureMessage(for: reason))
    case nil:
      let hadSession = hasSession || active != nil || starting
      active = nil
      starting = false
      hasSession = false
      return hadSession ? .ended : nil
    }
  }
}
