import Foundation

/// A push the loopback relay took, as Apple's service would have received it.
public struct RecordedPush: Hashable, Sendable {
  public let target: PushTarget
  public let envelope: PushEnvelope
}

extension LoopbackRelay {
  /// What the relay holds Apple's key for, and so what it does with an agent's `push` frame.
  public enum PushForwarding: Sendable {
    /// Forwards each notification to Apple, which it plays.
    case apple
    /// Holds no key and answers `unsupported`.
    case unsupported
    /// Comes from before pushes and leaves the frame unanswered.
    case unanswered
  }

  /// From now on the token is answered as gone, as Apple answers for an app that was deleted.
  public func forget(token: Data) {
    goneTokens.insert(token)
  }

  public func forwardPushes(_ forwarding: PushForwarding) {
    pushForwarding = forwarding
  }

  /// The answer to an agent's `push` frame, checked as alma-relay checks it before Apple sees it; `nil` leaves
  /// it unanswered.
  func answer(_ notifications: [PushNotification]) -> PushAnswer? {
    switch pushForwarding {
    case .unanswered: return nil
    case .unsupported: return .unsupported
    case .apple:
      return .results(
        notifications.map { notification in
          guard let push = notification.recorded, (64...200).contains(notification.token.count),
            notification.token == notification.token.lowercased()
          else { return PushResult(token: notification.token, status: 400, reason: "BadDeviceToken") }
          guard !goneTokens.contains(push.target.token) else {
            return PushResult(token: notification.token, status: 410, reason: "Unregistered")
          }
          pushes.append(push)
          return PushResult(token: notification.token, status: 200, reason: nil)
        })
    }
  }
}
