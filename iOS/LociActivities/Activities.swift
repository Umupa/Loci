import ActivityKit
import Foundation
import LociModel

/// The countdown to a next-up card's deadline. Everything it shows is fixed when it starts; the countdown and
/// its bar move by themselves.
struct DeadlineActivity: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    let what: String
    let deadline: Timestamp
    /// When the card came up; the bar fills from here.
    let since: Timestamp
  }

  let card: EntityID
  let companion: String
}

/// The companion answering something asked on the phone. The app starts it; the Mac's pushes change the kind of
/// work it shows and end it with the turn, as `ReplyActivityState` says on both sides.
struct ReplyActivity: ActivityAttributes {
  typealias ContentState = ReplyActivityState

  let companion: String
}
