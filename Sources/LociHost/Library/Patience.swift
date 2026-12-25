import LociModel

/// The lines of a batch that came back, by their place in it, and why the rest did not.
struct PartialAnswer: Sendable {
  var lines: [Int: String] = [:]
  var reason: String?
}

/// Lets a long piece of work go on when one batch of it fails, and gives up when a service fails over and over:
/// what did come back is kept, and only what is missing is asked for again.
struct Patience {
  private static let limit = 4
  private var inARow = 0
  /// Why the latest batch that failed did.
  private(set) var reason: String?

  mutating func note(_ answer: PartialAnswer) throws(StageStop) {
    guard let failed = answer.reason else {
      inARow = 0
      return
    }
    reason = failed
    inARow = answer.lines.isEmpty ? inARow + 1 : 0
    if inARow >= Self.limit { throw .failed(failed) }
  }
}

extension TranscriptWork {
  /// Translates `input`; when that fails, each half once more on its own, so one passage a model stumbles over does
  /// not take the others with it.
  func translateInParts(
    _ input: [String], using prompt: TranslationPrompt, foreground: Bool = false
  ) async -> PartialAnswer {
    let whole = await answer(input, from: 0, using: prompt, foreground: foreground)
    guard whole.reason != nil, input.count > 1, !Task.isCancelled else { return whole }
    let middle = input.count / 2
    let first = await answer(Array(input[..<middle]), from: 0, using: prompt, foreground: foreground)
    let second = await answer(Array(input[middle...]), from: middle, using: prompt, foreground: foreground)
    return PartialAnswer(
      lines: first.lines.merging(second.lines) { line, _ in line }, reason: second.reason ?? first.reason)
  }

  private func answer(_ input: [String], from start: Int, using prompt: TranslationPrompt, foreground: Bool) async
    -> PartialAnswer
  {
    do throws(HostError) {
      let lines = try await translate(input, using: prompt, foreground: foreground)
      return PartialAnswer(
        lines: Dictionary(uniqueKeysWithValues: lines.enumerated().map { (start + $0.offset, $0.element) }))
    } catch {
      return PartialAnswer(reason: JobRun.describe(error))
    }
  }
}

extension Task where Failure == Never {
  /// What the task made, when it is done within `limit`; `nil` leaves it going, to be asked again later.
  func value(within limit: Duration) async -> Success? {
    let (answers, answer) = AsyncStream<Success?>.makeStream()
    let made = Task<Void, Never> { answer.yield(await self.value) }
    let late = Task<Void, Never> {
      try? await Task<Never, Never>.sleep(for: limit)
      answer.yield(nil)
    }
    defer {
      made.cancel()
      late.cancel()
    }
    for await value in answers { return value }
    return nil
  }
}
