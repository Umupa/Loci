import LociModel

/// The lines of a batch that came back, by their place in it, and why the rest did not.
struct PartialAnswer: Sendable {
  var lines: [Int: String] = [:]
  var reason: String?
}

/// Coalesces high-frequency streamed translations onto disk and notifications: the very first arrival flushes in 0ms
/// for instant first-screen paint, while rapid subsequent arrivals coalesce over `interval` (~90ms) so hundreds of
/// streamed sentences do not rewrite translation JSON files hundreds of times synchronously.
actor ProgressiveFlusher<Key: Hashable & Sendable> {
  private let interval: Duration
  private let write: @Sendable ([(Key, String)]) async throws(StageStop) -> Void
  private var buffered: [Key: String] = [:]
  private var order: [Key] = []
  private var hasPaintedFirst = false
  private var scheduled: Task<Void, Never>?
  private var flushing = false
  private var failure: StageStop?

  init(
    interval: Duration = .milliseconds(90),
    write: @escaping @Sendable ([(Key, String)]) async throws(StageStop) -> Void
  ) {
    self.interval = interval
    self.write = write
  }

  func emit(_ key: Key, _ value: String) async {
    await emit([(key, value)])
  }

  func emit(_ pairs: [(Key, String)]) async {
    guard !pairs.isEmpty, !Task.isCancelled, failure == nil else { return }
    for (key, value) in pairs {
      if buffered[key] == nil { order.append(key) }
      buffered[key] = value
    }
    if !hasPaintedFirst && !flushing {
      hasPaintedFirst = true
      await flushBuffered()
      return
    }
    scheduleIfNeeded()
  }

  func drain() async throws(StageStop) {
    scheduled?.cancel()
    scheduled = nil
    while flushing {
      await Task.yield()
    }
    if !buffered.isEmpty {
      await flushBuffered()
    }
    if let failure { throw failure }
  }

  private func scheduleIfNeeded() {
    guard scheduled == nil, !buffered.isEmpty, failure == nil else { return }
    let wait = interval
    scheduled = Task {
      try? await Task.sleep(for: wait)
      guard !Task.isCancelled else { return }
      await self.timerFired()
    }
  }

  private func timerFired() async {
    scheduled = nil
    guard !flushing, !buffered.isEmpty, failure == nil else {
      if flushing { scheduleIfNeeded() }
      return
    }
    await flushBuffered()
  }

  private func flushBuffered() async {
    guard !buffered.isEmpty else { return }
    flushing = true
    let keys = order
    let snapshot = buffered
    order.removeAll(keepingCapacity: true)
    buffered.removeAll(keepingCapacity: true)
    let pairs = keys.compactMap { key in snapshot[key].map { (key, $0) } }
    do throws(StageStop) {
      try await write(pairs)
    } catch {
      failure = error
    }
    flushing = false
    if !buffered.isEmpty, failure == nil, !Task.isCancelled {
      scheduleIfNeeded()
    }
  }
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

private actor StreamedItems {
  private var collected: [Int: String] = [:]

  func record(_ index: Int, _ text: String) {
    collected[index] = text
  }

  func snapshot() -> [Int: String] {
    collected
  }
}

extension TranscriptWork {
  /// Translates `input` with live item streaming; when an attempt fails or times out partway through, preserves
  /// every item already streamed and splits only the remaining untranslated items into two parallel halves.
  func translateInParts(
    _ input: [String], using prompt: TranslationPrompt, foreground: Bool = false,
    timeout: Duration? = nil,
    onItem: (@Sendable (Int, String) async -> Void)? = nil
  ) async -> PartialAnswer {
    let streamed = StreamedItems()
    let capture: @Sendable (Int, String) async -> Void = { index, text in
      await streamed.record(index, text)
      await onItem?(index, text)
    }
    let whole = await answer(
      input, indices: Array(input.indices), using: prompt, foreground: foreground,
      timeout: timeout, onItem: capture)
    guard whole.reason != nil, !Task.isCancelled else { return whole }

    var merged = await streamed.snapshot().merging(whole.lines) { _, latest in latest }
    if !merged.isEmpty {
      let cachedPairs = merged.compactMap { index, text -> (String, String)? in
        guard input.indices.contains(index) else { return nil }
        return (input[index], text)
      }
      await cachePartial(cachedPairs, using: prompt)
    }

    let missingIndices = input.indices.filter { merged[$0] == nil }
    guard !missingIndices.isEmpty else { return PartialAnswer(lines: merged) }
    guard missingIndices.count > 1 || !merged.isEmpty else { return whole }

    if missingIndices.count == 1 {
      let only = missingIndices[0]
      let retried = await answer(
        [input[only]], indices: [only], using: prompt, foreground: foreground,
        timeout: timeout, onItem: onItem)
      merged.merge(retried.lines) { _, latest in latest }
      return PartialAnswer(lines: merged, reason: retried.reason)
    }

    let middle = missingIndices.count / 2
    let leftIndices = Array(missingIndices[..<middle])
    let rightIndices = Array(missingIndices[middle...])
    let leftInput = leftIndices.map { input[$0] }
    let rightInput = rightIndices.map { input[$0] }

    async let first = answer(
      leftInput, indices: leftIndices, using: prompt, foreground: foreground,
      timeout: timeout, onItem: onItem)
    async let second = answer(
      rightInput, indices: rightIndices, using: prompt, foreground: foreground,
      timeout: timeout, onItem: onItem)
    let (leftAnswer, rightAnswer) = await (first, second)
    merged.merge(leftAnswer.lines) { _, latest in latest }
    merged.merge(rightAnswer.lines) { _, latest in latest }
    return PartialAnswer(lines: merged, reason: rightAnswer.reason ?? leftAnswer.reason)
  }

  private func answer(
    _ slice: [String], indices: [Int], using prompt: TranslationPrompt, foreground: Bool,
    timeout: Duration?, onItem: (@Sendable (Int, String) async -> Void)?
  ) async -> PartialAnswer {
    let mappedOnItem: (@Sendable (Int, String) async -> Void)?
    if let onItem {
      mappedOnItem = { offset, text in
        guard indices.indices.contains(offset) else { return }
        await onItem(indices[offset], text)
      }
    } else {
      mappedOnItem = nil
    }
    do throws(HostError) {
      let lines: [String]
      if let timeout {
        lines = try await withBatchTimeout(timeout) { () async throws(HostError) -> [String] in
          try await translate(slice, using: prompt, foreground: foreground, onItem: mappedOnItem)
        }
      } else {
        lines = try await translate(slice, using: prompt, foreground: foreground, onItem: mappedOnItem)
      }
      var mapped: [Int: String] = Dictionary(minimumCapacity: lines.count)
      for (offset, text) in lines.enumerated() where indices.indices.contains(offset) {
        mapped[indices[offset]] = text
      }
      return PartialAnswer(lines: mapped)
    } catch {
      return PartialAnswer(reason: JobRun.describe(error))
    }
  }

  private func withBatchTimeout<Value: Sendable>(
    _ limit: Duration, _ operation: @escaping @Sendable () async throws(HostError) -> Value
  ) async throws(HostError) -> Value {
    let outcome = await withTaskGroup(of: Result<Value, HostError>?.self) { group in
      group.addTask {
        do throws(HostError) {
          return .success(try await operation())
        } catch {
          return .failure(error)
        }
      }
      group.addTask {
        try? await Task.sleep(for: limit)
        guard !Task.isCancelled else { return nil }
        return .failure(.invalidRequest("The translation batch timed out."))
      }
      while let next = await group.next() {
        if let result = next {
          group.cancelAll()
          return result
        }
      }
      return .failure(.invalidRequest("The translation batch timed out."))
    }
    return try outcome.get()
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
