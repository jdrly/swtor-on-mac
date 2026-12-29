import Foundation

struct SWTORFailure: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

extension LauncherProgressBlock {
  var distinctDetail: String? {
    guard let detail, !detail.isEmpty else { return nil }
    let suffix = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".…"))
    let text = detail.trimmingCharacters(in: suffix)
    if text.isEmpty || steps.contains(where: { $0.state == .current && $0.title.trimmingCharacters(in: suffix) == text }) {
      return nil
    }
    return detail
  }
}

struct SWTORFrames {
  private var started = false
  private var done = false
  private var failure: String?
  private(set) var ready: (String, URL)?
  private(set) var values = [String: String]()
  private(set) var progress = LauncherProgressBlock()

  mutating func receive(_ line: String) {
    guard line.hasPrefix("@") else { return }
    guard started else {
      if line == "@protocol 1" { started = true }
      else { failure = "Expected backend protocol 1." }
      return
    }
    let parts = line.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
    let payload = parts.count == 2 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
    if parts.first == "@error" {
      failure = failure ?? (payload.isEmpty ? "Backend operation failed." : payload)
      return
    }
    guard !done else { failure = failure ?? "Unexpected output after completion."; return }
    let fields = payload.split(separator: " ", maxSplits: 1).map(String.init)
    switch parts.first {
    case "@protocol":
      failure = "Unexpected protocol version."
    case "@kv" where fields.count == 2:
      values[fields[0]] = fields[1]
    case "@step":
      let step = payload.split(separator: " ", maxSplits: 2).map(String.init)
      guard step.count == 3 else { return }
      let states: [String: StepState] = ["active": .current, "done": .done, "failed": .failed, "pending": .pending]
      guard let state = states[step[1]] else { return }
      var steps = progress.steps
      let item = LauncherProgressStep(id: step[0], title: step[2], state: state)
      if let i = steps.firstIndex(where: { $0.id == item.id }) { steps[i] = item }
      else { steps.append(item) }
      if item.id == "shaders", state == .current, !progress.steps.contains(where: { $0.id == item.id && $0.state == .current }) {
        progress = .init(fraction: 0, steps: steps)
      } else {
        progress = .init(fraction: progress.fraction, detail: progress.detail, steps: steps)
      }
    case "@progress" where fields.count == 2:
      guard let fraction = Double(fields[0]), (0...1).contains(fraction) else { return }
      progress = .init(fraction: fraction, detail: fields[1], steps: progress.steps)
    case "@notice":
      switch payload.split(whereSeparator: { $0.isWhitespace }).first {
      case "busy": failure = "Another operation is in progress."
      case "changing": failure = "The launcher is updating. Try again shortly."
      case "dry-run": failure = "Dry run. No changes were made."
      default: break
      }
    case "@ready":
      guard ready == nil, line == "@ready " + payload, fields.count == 2,
            fields[0] == "broadsword-mac", fields[1].hasPrefix("/"), fields[1].hasSuffix(".app"),
            !payload.contains(where: { $0.isNewline || $0 == "\0" }) else {
        failure = "Invalid launcher target."
        return
      }
      ready = (fields[0], URL(fileURLWithPath: fields[1]))
    case "@done" where line == "@done": done = true
    default: break
    }
  }

  func validate() throws {
    if let failure { throw SWTORFailure(failure) }
    guard started else { throw SWTORFailure("Missing backend protocol 1.") }
    guard done else { throw SWTORFailure("The backend did not finish.") }
  }
}

struct SWTORBackendClient: Sendable {
  enum Play: Equatable {
    case ready(String, URL)
    case blocked(String)
  }

  let resources: URL

  private func stream(
    _ script: String, _ arguments: [String], timeout: Duration,
    lines: AsyncStream<String>.Continuation, environment: [String: String]? = nil
  ) async throws -> BackendRunner.Outcome {
    defer { lines.finish() }
    let result = try await BackendRunner.run(
      executableURL: URL(fileURLWithPath: "/bin/bash"),
      arguments: [resources.appendingPathComponent(script).path] + arguments,
      environment: environment,
      timeout: timeout, onLine: { lines.yield($0) }
    )
    return result.outcome
  }

  func run(
    _ command: String, _ arguments: [String] = [],
    progress: @MainActor @Sendable (LauncherProgressBlock) -> Void = { _ in }
  ) async throws -> [String: String] {
    try await request(command, arguments, progress: progress).values
  }

  private func request(
    _ command: String, _ arguments: [String], environment: [String: String]? = nil,
    progress: @MainActor @Sendable (LauncherProgressBlock) -> Void
  ) async throws -> SWTORFrames {
    let (lines, sink) = AsyncStream<String>.makeStream()
    let timeout: Duration = ["status", "settings-get", "settings-set"].contains(command) ? .seconds(30) : .seconds(1800)
    async let outcome = stream("backend/main.sh", [command] + arguments, timeout: timeout, lines: sink, environment: environment)
    var frames = SWTORFrames()
    for await line in lines {
      let previous = frames.progress
      frames.receive(line)
      if previous != frames.progress { await progress(frames.progress) }
    }
    let result = try await outcome
    try Task.checkCancellation()
    if result == .timedOut { throw SWTORFailure("The operation timed out.") }
    try frames.validate()
    guard result == .exited(0) else { throw SWTORFailure("The backend stopped unexpectedly.") }
    return frames
  }

  func preparePlay(
    skip: URL? = nil, progress: @MainActor @Sendable (LauncherProgressBlock) -> Void = { _ in }
  ) async -> Play {
    do {
      var environment = ProcessInfo.processInfo.environment
      environment["SWTOR_PREWARM_SKIP"] = skip?.path
      let frames = try await request("prepare-play", [], environment: environment, progress: progress)
      guard let (route, url) = frames.ready else { return .blocked("The launcher is not ready.") }
      return .ready(route, url)
    } catch { return .blocked(error.localizedDescription) }
  }

  func collectLogs(screenLimit: String?, includeRecipes: Bool) async throws -> URL {
    var environment = ProcessInfo.processInfo.environment
    environment["SWTOR_SCREEN_LIMIT"] = screenLimit
    let (lines, sink) = AsyncStream<String>.makeStream()
    let arguments = includeRecipes ? ["--include-recipes"] : []
    async let outcome = stream("collect-logs.sh", arguments, timeout: .seconds(300), lines: sink, environment: environment)
    var path = ""
    for await line in lines { path = line }
    guard try await outcome == .exited(0), path.hasPrefix("/"), path.hasSuffix(".zip") else {
      throw SWTORFailure("Could not collect logs.")
    }
    return URL(fileURLWithPath: path)
  }
}
