import Foundation
import LociModel

/// Which deadline the lock screen counts down to.
public enum DeadlinePick {
  /// How far ahead a deadline is counted down.
  public static let reach: Int64 = 24 * 3_600_000

  /// The soonest deadline still ahead and at most `reach` away; `deadlines` are soonest first.
  public static func next(_ deadlines: [GlanceDeadline], at now: Timestamp) -> GlanceDeadline? {
    deadlines.sorted { $0.deadline < $1.deadline }.first {
      $0.deadline > now && $0.deadline.millisecondsSince1970 - now.millisecondsSince1970 <= reach
    }
  }
}

/// When the activity that says the companion is answering starts and ends. Only the app moves it: without push
/// it can neither change nor end it once the app is suspended, so it says nothing that could go stale.
public enum ReplyActivityRule {
  public enum Step: Hashable, Sendable {
    case start(Timestamp)
    case end
    case none
  }

  /// How long it is shown at most.
  public static let longest: Int64 = 10 * 60_000

  /// What to do, given the start of the turn the activity shows (`nil` when none is shown), the turn running now,
  /// and whether the app is open. A turn that starts while the app is open is shown; the activity ends with its
  /// turn, or once it has been shown for `longest`.
  public static func step(shown: Timestamp?, turn: Timestamp?, active: Bool, at now: Timestamp) -> Step {
    if let shown, turn != shown || now >= ends(startedAt: shown) {
      guard let turn, turn != shown, active else { return .end }
      return .start(turn)
    }
    guard shown == nil, let turn, active, now < ends(startedAt: turn) else { return .none }
    return .start(turn)
  }

  public static func ends(startedAt start: Timestamp) -> Timestamp {
    Timestamp(millisecondsSince1970: start.millisecondsSince1970 + longest)
  }
}
