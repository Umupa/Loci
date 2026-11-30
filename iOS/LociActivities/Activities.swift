import ActivityKit
import Foundation
import LociModel

/// The App Group the app and its widgets share their folder through.
enum SharedGroup {
  static let id = "group.com.loci.mobile.dev"
}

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

/// The companion answering something asked on the phone. It never changes once started: without push the app
/// cannot change it after it is suspended.
struct ReplyActivity: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    let startedAt: Timestamp
  }

  let companion: String
}
