import Foundation

/// AIMD concurrency and `Retry-After` pacing controller that scales up to `ceiling` (16–24 on fast providers)
/// and halves concurrency on HTTP 429/529 without cancelling unrelated in-flight batches.
actor AdaptiveWindow {
  static let defaultCeiling = 24

  private struct Waiter {
    let id: UUID
    let priority: Gate.Priority
    let continuation: CheckedContinuation<Void, any Error>
  }

  let ceiling: Int
  private var currentLimit: Int
  private var active = 0
  private var successStreak = 0
  private var cooldownUntil: ContinuousClock.Instant?
  private var waiters: [Waiter] = []
  private let clock = ContinuousClock()

  init(initial: Int, ceiling: Int = AdaptiveWindow.defaultCeiling) {
    let maxAllowed = max(1, ceiling)
    self.ceiling = maxAllowed
    self.currentLimit = min(max(1, initial), maxAllowed)
  }

  var limit: Int { currentLimit }
  var inFlight: Int { active }

  func waitCooldown() async throws {
    while let deadline = cooldownUntil {
      let now = clock.now
      guard now < deadline else {
        cooldownUntil = nil
        return
      }
      try await Task.sleep(for: now.duration(to: deadline))
    }
  }

  func enter(priority: Gate.Priority = .background) async throws {
    try Task.checkCancellation()
    try await waitCooldown()
    try Task.checkCancellation()
    if active < currentLimit {
      active += 1
      return
    }
    let id = UUID()
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
        if Task.isCancelled {
          continuation.resume(throwing: CancellationError())
          return
        }
        if active < currentLimit {
          active += 1
          continuation.resume()
          return
        }
        let waiter = Waiter(id: id, priority: priority, continuation: continuation)
        if let index = waiters.firstIndex(where: { $0.priority < priority }) {
          waiters.insert(waiter, at: index)
        } else {
          waiters.append(waiter)
        }
      }
    } onCancel: {
      Task { await self.cancel(id) }
    }
    try await waitCooldown()
  }

  func leave() {
    active = max(0, active - 1)
    drain()
  }

  func recordSuccess() {
    successStreak += 1
    let threshold = min(4, max(2, currentLimit / 4))
    if currentLimit < ceiling, successStreak >= threshold {
      let step = currentLimit < 12 ? 2 : 1
      currentLimit = min(ceiling, currentLimit + step)
      successStreak = 0
      drain()
    }
  }

  func recordRateLimit(retryAfter: Duration?) {
    currentLimit = max(1, currentLimit / 2)
    successStreak = 0
    let pause = retryAfter ?? .milliseconds(350)
    let target = clock.now.advanced(by: pause)
    if let existing = cooldownUntil, existing > target {
      return
    }
    cooldownUntil = target
  }

  nonisolated func through<Value: Sendable>(
    priority: Gate.Priority = .background, _ body: () async throws -> Value
  ) async throws -> Value {
    try await enter(priority: priority)
    do {
      let value = try await body()
      await leave()
      return value
    } catch {
      await leave()
      throw error
    }
  }

  private func cancel(_ id: UUID) {
    guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
    let waiter = waiters.remove(at: index)
    waiter.continuation.resume(throwing: CancellationError())
  }

  private func drain() {
    while active < currentLimit, !waiters.isEmpty {
      active += 1
      waiters.removeFirst().continuation.resume()
    }
  }
}

enum Batches {
  static func pieces<Value>(of values: [Value], size: Int) -> [[Value]] {
    stride(from: 0, to: values.count, by: size).map { Array(values[$0..<min($0 + size, values.count)]) }
  }

  /// Pieces of `size` after a first one of `first`, which comes back sooner.
  static func pieces<Value>(of values: [Value], first: Int, size: Int) -> [[Value]] {
    guard values.count > first else { return values.isEmpty ? [] : [values] }
    return [Array(values.prefix(first))] + pieces(of: Array(values.dropFirst(first)), size: size)
  }

  /// Like `pieces(of:first:size:)`, closing a piece early once it holds `characters`, so none takes much longer than
  /// the others to come back.
  static func pieces(of texts: [String], first: Int, size: Int, characters: Int) -> [[String]] {
    pieces(of: texts, first: first, size: size).flatMap { piece in
      var split: [[String]] = []
      var held = 0
      for text in piece {
        if let last = split.indices.last, held + text.count <= characters {
          split[last].append(text)
          held += text.count
        } else {
          split.append([text])
          held = text.count
        }
      }
      return split
    }
  }

  static func run<Input: Sendable, Output: Sendable, Failure: Error>(
    _ inputs: [Input], parallelism: Int, isolation: isolated (any Actor)? = #isolation,
    work: @escaping @Sendable (Int, Input) async throws(Failure) -> Output,
    keep: (Output) async throws(Failure) -> Void
  ) async throws(Failure) {
    if parallelism <= 1 {
      for (index, input) in inputs.enumerated() {
        if Task.isCancelled { return }
        try await keep(work(index, input))
      }
      return
    }
    let failure: Failure? = await withTaskGroup(
      of: (Int, Result<Output, Failure>).self, isolation: isolation
    ) { group in
      var next = 0
      var finished: [Int: Result<Output, Failure>] = [:]
      for index in 0..<min(parallelism, inputs.count) {
        let input = inputs[index]
        group.addTask { (index, await result { () async throws(Failure) in try await work(index, input) }) }
      }
      while let (index, answer) = await group.next() {
        if Task.isCancelled {
          group.cancelAll()
          return nil
        }
        finished[index] = answer
        while let answer = finished.removeValue(forKey: next) {
          do throws(Failure) {
            try await keep(answer.get())
          } catch {
            group.cancelAll()
            return error
          }
          let following = next + parallelism
          if following < inputs.count {
            let input = inputs[following]
            group.addTask { (following, await result { () async throws(Failure) in try await work(following, input) }) }
          }
          next += 1
        }
      }
      return nil
    }
    if let failure { throw failure }
  }

  /// Runs up to `parallelism` pieces at once without head-of-line blocking: as soon as any piece finishes,
  /// `keep` receives its index and result and the next waiting piece is launched immediately.
  static func runUnordered<Input: Sendable, Output: Sendable, Failure: Error>(
    _ inputs: [Input], parallelism: Int, isolation: isolated (any Actor)? = #isolation,
    work: @escaping @Sendable (Int, Input) async throws(Failure) -> Output,
    keep: (Int, Output) async throws(Failure) -> Void
  ) async throws(Failure) {
    guard !inputs.isEmpty else { return }
    let width = max(1, parallelism)
    if width == 1 {
      for (index, input) in inputs.enumerated() {
        if Task.isCancelled { return }
        try await keep(index, work(index, input))
      }
      return
    }
    let failure: Failure? = await withTaskGroup(
      of: (Int, Result<Output, Failure>).self, isolation: isolation
    ) { group in
      var nextToStart = min(width, inputs.count)
      for index in 0..<nextToStart {
        let input = inputs[index]
        group.addTask { (index, await result { () async throws(Failure) in try await work(index, input) }) }
      }
      while let (index, answer) = await group.next() {
        if Task.isCancelled {
          group.cancelAll()
          return nil
        }
        let value: Output
        do throws(Failure) {
          value = try answer.get()
        } catch {
          group.cancelAll()
          return error
        }
        if nextToStart < inputs.count {
          let launch = nextToStart
          nextToStart += 1
          let input = inputs[launch]
          group.addTask { (launch, await result { () async throws(Failure) in try await work(launch, input) }) }
        }
        do throws(Failure) {
          try await keep(index, value)
        } catch {
          group.cancelAll()
          return error
        }
      }
      return nil
    }
    if let failure { throw failure }
  }

  /// Runs all `inputs` through an `AdaptiveWindow`, dynamically scaling active workers up to `window.ceiling`
  /// while backing off cleanly on rate-limit signals without head-of-line blocking.
  static func runAdaptive<Input: Sendable, Output: Sendable, Failure: Error>(
    _ inputs: [Input], window: AdaptiveWindow, isolation: isolated (any Actor)? = #isolation,
    work: @escaping @Sendable (Int, Input) async throws(Failure) -> Output,
    keep: (Int, Output) async throws(Failure) -> Void
  ) async throws(Failure) {
    guard !inputs.isEmpty else { return }
    let maxWorkers = min(inputs.count, window.ceiling)
    let cursor = IndexCursor(total: inputs.count)
    let failure: Failure? = await withTaskGroup(
      of: (Int, Result<Output, Failure>)?.self, isolation: isolation
    ) { group in
      func spawnWorker() {
        group.addTask {
          guard let index = await cursor.next() else { return nil }
          let input = inputs[index]
          let outcome = await result { () async throws(Failure) in
            do {
              try await window.enter()
            } catch {
              return try await work(index, input)
            }
            do throws(Failure) {
              let value = try await work(index, input)
              await window.leave()
              return value
            } catch {
              await window.leave()
              throw error
            }
          }
          return (index, outcome)
        }
      }

      for _ in 0..<maxWorkers {
        spawnWorker()
      }
      while let completed = await group.next() {
        guard let (index, answer) = completed else { continue }
        if Task.isCancelled {
          group.cancelAll()
          return nil
        }
        spawnWorker()
        do throws(Failure) {
          try await keep(index, answer.get())
        } catch {
          group.cancelAll()
          return error
        }
      }
      return nil
    }
    if let failure { throw failure }
  }

  private static func result<Value: Sendable, Failure: Error>(
    _ body: () async throws(Failure) -> Value
  ) async -> Result<Value, Failure> {
    do {
      return .success(try await body())
    } catch {
      return .failure(error)
    }
  }
}

private actor IndexCursor {
  private let total: Int
  private var current = 0

  init(total: Int) {
    self.total = total
  }

  func next() -> Int? {
    guard !Task.isCancelled, current < total else { return nil }
    let index = current
    current += 1
    return index
  }
}
