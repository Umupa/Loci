import Foundation

/// A push the loopback relay took, as Apple's service would have received it.
public struct RecordedPush: Hashable, Sendable {
  public let target: PushTarget
  public let envelope: PushEnvelope
}

extension LoopbackRelay: PushRelay {
  public func push(_ envelope: PushEnvelope, to target: PushTarget) async -> PushOutcome {
    guard !goneTokens.contains(target.token) else { return .tokenGone }
    record(RecordedPush(target: target, envelope: envelope))
    return .sent
  }

  /// From now on the token is answered as gone, as Apple answers for an app that was deleted.
  public func forget(token: Data) {
    goneTokens.insert(token)
  }

  private func record(_ push: RecordedPush) {
    pushes.append(push)
  }
}
