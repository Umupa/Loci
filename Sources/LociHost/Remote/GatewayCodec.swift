import Foundation
import LociClient
import LociModel

/// Running what another Mac sent against this Mac's host.
extension WireCodec {
  private static let subscriptionsByName: [String: any Subscription.Type] = Dictionary(
    uniqueKeysWithValues: Wire.subscriptions.map { ($0.name, $0) })

  /// Runs a command named on the wire against a host, for the Mac being opened.
  static func run(_ name: String, body: Data, on host: any LociModel.Host) async throws(HostError) -> Data {
    guard let route = Wire.route(named: name) else {
      throw .invalidRequest(unknown(name))
    }
    return try await run(route.command, body: body, on: host)
  }

  static func run<C: Command>(_ type: C.Type, body: Data, on host: any LociModel.Host) async throws(HostError)
    -> Data
  {
    let command = try decode(type, from: body)
    return try replyBody(try await host.run(command))
  }

  /// A subscription named on the wire, as a stream of its feeds in JSON.
  static func feeds(_ name: String, body: Data, on host: any LociModel.Host) throws(HostError) -> AsyncStream<JSONValue>
  {
    guard let type = subscriptionsByName[name] else {
      throw .invalidRequest(unfollowable(name))
    }
    return try feeds(type, body: body, on: host)
  }

  /// Values that are not the host's, such as this Mac's direct addresses, as they go on the wire.
  static func feeds<Value: Encodable & Sendable>(_ source: AsyncStream<Value>) -> AsyncStream<JSONValue> {
    AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
      let forwarding = Task {
        for await value in source {
          if let json = try? JSONValue(encoding: value) { continuation.yield(json) }
        }
        continuation.finish()
      }
      continuation.onTermination = { _ in forwarding.cancel() }
    }
  }

  private static func feeds<S: Subscription>(_ type: S.Type, body: Data, on host: any LociModel.Host) throws(HostError)
    -> AsyncStream<JSONValue>
  {
    let subscription = try decode(type, from: body)
    let source = host.subscribe(subscription)
    return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
      let forwarding = Task {
        for await feed in source {
          if let json = try? JSONValue(encoding: feed) { continuation.yield(json) }
        }
        continuation.finish()
      }
      continuation.onTermination = { _ in forwarding.cancel() }
    }
  }
}
