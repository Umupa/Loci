import Foundation

/// Lets at most `limit` callers through at once; higher-priority callers skip ahead of lower-priority waiters
/// and waiting callers leave immediately when their task is cancelled.
actor Gate {
  enum Priority: Int, Comparable, Sendable {
    case background = 0
    case foreground = 1
    case interactive = 2

    static func < (lhs: Priority, rhs: Priority) -> Bool {
      lhs.rawValue < rhs.rawValue
    }
  }

  private struct Waiter {
    let id: UUID
    let priority: Priority
    let continuation: CheckedContinuation<Void, any Error>
  }

  private let limit: Int
  private var inside = 0
  private var waiting: [Waiter] = []

  init(limit: Int) {
    self.limit = max(1, limit)
  }

  var isBusy: Bool { inside > 0 }

  /// Whether a caller would enter immediately without waiting.
  var hasRoom: Bool { inside < limit && waiting.isEmpty }

  /// Enters without throwing, for callers that do not separate cancellation from entry.
  func enter() async {
    try? await enter(priority: .background)
  }

  /// Enters at `priority`, throwing `CancellationError` immediately if the task is cancelled while waiting.
  func enter(priority: Priority) async throws {
    try Task.checkCancellation()
    if inside < limit {
      inside += 1
      return
    }
    let id = UUID()
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
        if Task.isCancelled {
          continuation.resume(throwing: CancellationError())
          return
        }
        if inside < limit {
          inside += 1
          continuation.resume()
          return
        }
        let waiter = Waiter(id: id, priority: priority, continuation: continuation)
        if let index = waiting.firstIndex(where: { $0.priority < priority }) {
          waiting.insert(waiter, at: index)
        } else {
          waiting.append(waiter)
        }
      }
    } onCancel: {
      Task { await self.cancelWaiter(id) }
    }
  }

  private func cancelWaiter(_ id: UUID) {
    guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
    let waiter = waiting.remove(at: index)
    waiter.continuation.resume(throwing: CancellationError())
  }

  /// Hands the place straight to the highest-priority waiter in line, if any.
  func leave() {
    if waiting.isEmpty {
      inside = max(0, inside - 1)
    } else {
      waiting.removeFirst().continuation.resume()
    }
  }

  nonisolated func through<Value: Sendable, Failure: Error>(
    _ body: () async throws(Failure) -> Value
  ) async throws(Failure) -> Value {
    await enter()
    do {
      let value = try await body()
      await leave()
      return value
    } catch {
      await leave()
      throw error
    }
  }

  nonisolated func through<Value: Sendable>(
    priority: Priority,
    _ body: () async throws -> Value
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
}
