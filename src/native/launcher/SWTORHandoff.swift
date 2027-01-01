import Foundation

struct SWTORHandoff {
  enum Owner { case launcher, official, game, other, unknown }
  enum Receipt: Equatable {
    case passed(pid_t), failed

    static func read(_ file: URL, since start: Date) -> Self? {
      guard let info = try? file.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey, .fileSizeKey]),
            info.isRegularFile == true, let date = info.contentModificationDate, date >= start,
            let size = info.fileSize, size < 65536, let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
      let lines = text.split(separator: "\n")
      guard let first = lines.first, first.hasPrefix("wine_pid="), let pid = pid_t(first.dropFirst(9)), pid > 0 else { return nil }
      if lines.last?.hasPrefix("verification=failed") == true { return .failed }
      guard lines.last == "verification=passed", lines.contains("generation=arm64"),
            lines.contains("exe=swtor.exe") || lines.contains("exe=swtor_RC2.exe") else { return nil }
      return .passed(pid)
    }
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
    guard now.timeIntervalSince(began) < 1800, receipt != .failed else { return false }
    if case .passed = receipt { return live }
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

struct SWTORSessionState {
  enum Game { case accessory, regular }
  enum Action { case keep, official, game }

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
