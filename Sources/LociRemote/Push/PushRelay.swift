import Foundation
import LociModel

/// Where Apple's push service delivers one push: a phone's device token, or one of its live activities' tokens.
/// Which app it is for the relay decides, by the topic it holds Apple's key for.
public struct PushTarget: Hashable, Sendable {
  public let token: Data
  public let environment: PushRegistration.Environment

  public init(token: Data, environment: PushRegistration.Environment) {
    self.token = token
    self.environment = environment
  }
}

/// One push as Apple's service takes it: the JSON payload and how it is to be delivered.
public struct PushEnvelope: Hashable, Sendable {
  public enum Kind: String, Hashable, Sendable {
    /// Shown to the person, after the phone's service extension opened it.
    case alert
    /// Wakes the app without showing anything.
    case background
    /// Changes or ends a live activity.
    case liveActivity
  }

  public enum ActivityEvent: String, Sendable {
    case update, end
  }

  public let kind: Kind
  /// Pushes with the same collapse id replace one another on the phone.
  public let collapse: String?
  /// 10 is delivered at once; 5 when it suits the phone's battery, and is the only one Apple takes for a push
  /// that wakes the app, and spares a live activity's budget for its updates.
  public let priority: Int
  public let payload: Data

  /// A sealed message to show. The alert itself only names words the phone looks up in its own language, so all
  /// that travels readable is that Loci has something to say.
  public static func alert(_ sealed: Data, category: String, thread: MachineID, collapse: String? = nil) -> Self {
    PushEnvelope(
      kind: .alert, collapse: collapse, priority: 10,
      payload: json([
        "aps": [
          "alert": ["title-loc-key": "push.title", "loc-key": "push.placeholder"], "mutable-content": 1,
          "category": category, "thread-id": thread.fingerprint,
        ] as [String: Any],
        "l": sealed.base64EncodedString(),
      ]))
  }

  /// A sealed message for the app alone, such as a card's notification being taken back.
  public static func background(_ sealed: Data, thread: MachineID) -> Self {
    PushEnvelope(
      kind: .background, collapse: nil, priority: 5,
      payload: json(["aps": ["content-available": 1], "l": sealed.base64EncodedString(), "t": thread.fingerprint]))
  }

  /// A live activity's new state, or its end. Apple's service cannot pass anything sealed to an activity, so its
  /// state is readable by the relay and by Apple: only times and kinds go in it, never words.
  /// An end may leave the state as it was.
  public static func activity(event: ActivityEvent, state: Data?, at time: Timestamp, dismissal: Timestamp? = nil)
    -> Self
  {
    var aps: [String: Any] = ["event": event.rawValue, "timestamp": time.millisecondsSince1970 / 1000]
    if let state, let content = try? JSONSerialization.jsonObject(with: state) { aps["content-state"] = content }
    if let dismissal { aps["dismissal-date"] = dismissal.millisecondsSince1970 / 1000 }
    return PushEnvelope(
      kind: .liveActivity, collapse: nil, priority: event == .end ? 10 : 5, payload: json(["aps": aps]))
  }

  private static func json(_ object: [String: Any]) -> Data {
    (try? JSONSerialization.data(withJSONObject: object, options: .sortedKeys)) ?? Data()
  }
}

public enum PushOutcome: Hashable, Sendable {
  case sent
  /// The phone no longer takes pushes at this token: forget it.
  case tokenGone
  /// The relay does not forward pushes.
  case unsupported
  case failed(String)
}

/// Hands pushes to Apple's service: through the relay, which holds the credentials Apple asks for.
public protocol PushRelay: Sendable {
  func push(_ envelope: PushEnvelope, to target: PushTarget) async -> PushOutcome
}
