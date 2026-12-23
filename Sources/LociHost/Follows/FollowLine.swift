import Foundation
import LociModel

/// Polls followed channels and shows when they are due, at most `most` at once and at most `startsPerMinute`
/// in any minute, longest-untried first. Finishing a look checks again at once so nothing waits behind others.
actor FollowLine {
  let follows: FollowKeeper
  let now: @Sendable () -> Timestamp
  /// The most looks under way at once.
  static let most = 4
  /// The most looks started in any minute, however many follows are due: the rest wait their turn.
  static let startsPerMinute = 12
  /// When each look of the last minute started.
  private var starts: [Timestamp] = []
  private var looking: Set<EntityID> = []

  init(follows: FollowKeeper, now: @escaping @Sendable () -> Timestamp) {
    self.follows = follows
    self.now = now
  }

  /// Starts looking at each due follow that is not already being looked at, longest-untried first,
  /// and returns the started tasks without waiting.
  @discardableResult
  func look() async -> [Task<Void, Never>] {
    let time = now()
    starts.removeAll { time.millisecondsSince1970 - $0.millisecondsSince1970 >= 60_000 }
    let available = min(Self.most - looking.count, Self.startsPerMinute - starts.count)
    guard available > 0 else { return [] }
    let due = follows.due(at: time)
      .filter { !looking.contains($0.follow.id) }
      .sorted { ($0.tried?.millisecondsSince1970 ?? .min) < ($1.tried?.millisecondsSince1970 ?? .min) }
    var started: [Task<Void, Never>] = []
    let follows = follows
    for each in due.prefix(available) {
      looking.insert(each.follow.id)
      starts.append(time)
      started.append(
        Task {
          await follows.look(each.follow)
          await self.finished(each.follow.id)
        })
    }
    return started
  }

  private func finished(_ id: EntityID) async {
    looking.remove(id)
    await look()
  }
}
