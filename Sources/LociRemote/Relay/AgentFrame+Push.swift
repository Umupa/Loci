import Foundation

/// One notification of an agent's `push` frame, as alma-relay forwards it to Apple: which app it is for is the
/// relay's topic.
struct PushNotification: Hashable, Sendable {
  /// Lowercase hex, as Apple's URL takes it.
  let token: String
  /// `development` for Apple's sandbox; anything else is production.
  let environment: String
  /// `alert`, `background` or `liveactivity`.
  let pushType: String
  let priority: Int
  let collapseId: String?
  /// A JSON object.
  let payload: Data

  init(_ envelope: PushEnvelope, to target: PushTarget) {
    token = target.token.map { String(format: "%02x", $0) }.joined()
    environment =
      switch target.environment {
      case .sandbox: "development"
      case .production: "production"
      }
    pushType =
      switch envelope.kind {
      case .alert: "alert"
      case .background: "background"
      case .liveActivity: "liveactivity"
      }
    priority = envelope.priority
    collapseId = envelope.collapse
    payload = envelope.payload
  }

  init?(json frame: [String: Any]) {
    guard let token = frame["token"] as? String, let payload = frame["payload"],
      let data = try? JSONSerialization.data(withJSONObject: payload, options: .sortedKeys)
    else { return nil }
    self.token = token
    environment = frame["environment"] as? String ?? "production"
    pushType = frame["pushType"] as? String ?? "alert"
    priority = frame["priority"] as? Int ?? 10
    collapseId = frame["collapseId"] as? String
    self.payload = data
  }

  var json: [String: Any] {
    var frame: [String: Any] = [
      "token": token, "environment": environment, "pushType": pushType, "priority": priority,
      "payload": (try? JSONSerialization.jsonObject(with: payload)) ?? [:],
    ]
    if let collapseId { frame["collapseId"] = collapseId }
    return frame
  }

  /// The push as Apple's service received it.
  var recorded: RecordedPush? {
    guard let bytes = Self.bytes(of: token) else { return nil }
    let kind: PushEnvelope.Kind =
      switch pushType {
      case "background": .background
      case "liveactivity": .liveActivity
      default: .alert
      }
    return RecordedPush(
      target: PushTarget(token: bytes, environment: environment == "development" ? .sandbox : .production),
      envelope: PushEnvelope(kind: kind, collapse: collapseId, priority: priority, payload: payload))
  }

  private static func bytes(of hex: String) -> Data? {
    let digits = Array(hex.utf8)
    guard digits.count.isMultiple(of: 2) else { return nil }
    var bytes: [UInt8] = []
    for index in stride(from: 0, to: digits.count, by: 2) {
      guard let byte = UInt8(String(decoding: digits[index...index + 1], as: UTF8.self), radix: 16) else { return nil }
      bytes.append(byte)
    }
    return Data(bytes)
  }
}

/// The relay's answer to a `push` frame.
enum PushAnswer: Hashable, Sendable {
  /// Apple's status for each notification, in the order sent; status 0 when it never reached Apple.
  case results([PushResult])
  /// The relay holds no key to push with.
  case unsupported

  init(json frame: [String: Any]) {
    if frame["unsupported"] as? Bool == true {
      self = .unsupported
      return
    }
    let results = frame["results"] as? [[String: Any]] ?? []
    self = .results(
      results.map {
        PushResult(
          token: $0["token"] as? String ?? "", status: $0["status"] as? Int ?? 0, reason: $0["reason"] as? String)
      })
  }

  var json: [String: Any] {
    switch self {
    case .unsupported: return ["unsupported": true]
    case .results(let results):
      return [
        "results": results.map { result -> [String: Any] in
          var entry: [String: Any] = ["token": result.token, "status": result.status]
          if let reason = result.reason { entry["reason"] = reason }
          return entry
        }
      ]
    }
  }

  /// What the push of one notification came to.
  var outcome: PushOutcome {
    switch self {
    case .unsupported: return .unsupported
    case .results(let results):
      guard let result = results.first else { return .failed("the relay answered nothing") }
      return result.outcome
    }
  }
}

struct PushResult: Hashable, Sendable {
  let token: String
  let status: Int
  let reason: String?

  /// Apple answers 410 for an app that was deleted and `BadDeviceToken` for a token it never issued; alma-relay
  /// answers `ApnsUnsupported` when it holds a key for other phones only.
  var outcome: PushOutcome {
    switch (status, reason) {
    case (200, _): .sent
    case (410, _), (_, "Unregistered"), (_, "BadDeviceToken"): .tokenGone
    case (0, "ApnsUnsupported"): .unsupported
    default: .failed([String(status), reason].compactMap { $0 }.joined(separator: " "))
    }
  }
}
