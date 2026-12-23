import Foundation
import LociModel

/// One thing the UI test can ask the Mac: to change what it has, or to say what it has now. Commands come in
/// groups by what they touch; a new group is a new `static let` added to `all`.
struct HarnessCommand: Sendable {
  let name: String
  let run: @Sendable (HarnessMac, JSONValue) async throws -> JSONValue

  static let all: [String: HarnessCommand] = Dictionary(
    uniqueKeysWithValues: (connection + pairing + library + sharing).map {
      ($0.name, $0)
    })

  /// Makes a command whose reply is any `Encodable` value, sent as its JSON.
  static func replying<Value: Encodable & Sendable>(
    _ name: String, _ run: @escaping @Sendable (HarnessMac, JSONValue) async throws -> Value
  ) -> HarnessCommand {
    HarnessCommand(name: name) { mac, args in try JSONValue(encoding: try await run(mac, args)) }
  }

  /// Makes a command that only changes something, and replies `null` once it has.
  static func doing(_ name: String, _ run: @escaping @Sendable (HarnessMac, JSONValue) async throws -> Void)
    -> HarnessCommand
  {
    HarnessCommand(name: name) { mac, args in
      try await run(mac, args)
      return .null
    }
  }
}

extension JSONValue {
  init<Value: Encodable>(encoding value: Value) throws {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .millisecondsSince1970
    self = try JSONDecoder().decode(JSONValue.self, from: try encoder.encode(value))
  }

  /// The value as the `Decodable` type it was written as.
  func decoded<Value: Decodable>(as type: Value.Type) throws -> Value {
    try JSONDecoder().decode(type, from: try JSONEncoder().encode(self))
  }

  func required(_ key: String) throws -> JSONValue {
    guard let value = self[key] else { throw HarnessFailure("missing argument \(key)") }
    return value
  }

  func text(_ key: String) throws -> String {
    guard let text = try required(key).string else { throw HarnessFailure("argument \(key) is not text") }
    return text
  }
}

extension HarnessCommand {
  /// Taking the Mac off the relay and bringing it back, and the pairing link.
  static let connection: [HarnessCommand] = [
    replying("invite") { mac, _ in try await mac.invite().link },
    replying("phones") { mac, _ in await mac.phones().map(\.name) },
    doing("go-offline") { mac, _ in await mac.goOffline() },
    doing("go-online") { mac, _ in await mac.goOnline() },
  ]
}
