import Foundation
import LociModel

/// A device that looks for no Mac nearby and is found by none: every Mac is reached through the relay.
public struct NoNetworkNearby: NearbyDiscovery {
  public init() {}

  public func advertise(
    _ mac: NearbyMac, listening: @escaping @Sendable (UInt16) async -> Void,
    serving: @escaping @Sendable (any WebSocket, Route) async -> Void
  ) async {}

  public func browse() -> AsyncStream<[Sighting]> {
    AsyncStream { $0.yield([]) }
  }

  public func dial(_ sighting: Sighting) async throws(SocketError) -> any WebSocket {
    throw .failed("no local network")
  }
}
