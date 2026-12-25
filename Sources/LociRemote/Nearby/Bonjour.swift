import Foundation
import LociModel
import Network
import os

/// Finding Macs on the same network, being found, and connecting straight to them.
public protocol NearbyDiscovery: Sendable {
  /// Announces this Mac and takes direct connections, each handed to `serving` with the way it came, until the
  /// calling task is cancelled. `listening` is told the port the connections are taken on, again if it changes.
  func advertise(
    _ mac: NearbyMac, listening: @escaping @Sendable (UInt16) async -> Void,
    serving: @escaping @Sendable (any WebSocket, Route) async -> Void
  ) async
  /// The Macs announcing themselves, again whenever the list changes, for as long as the stream is held.
  func browse() -> AsyncStream<[Sighting]>
  /// A direct connection to a Mac that was just seen or to one of its addresses, once it has answered. A Mac that
  /// does not answer leaves the dial waiting: the caller decides how long to wait.
  func dial(_ sighting: Sighting) async throws(SocketError) -> any WebSocket
}

/// Bonjour through the Network framework. The announced service is the listener for direct connections: TCP
/// with type-length-value frames (`DirectSocket`).
public struct BonjourDiscovery: NearbyDiscovery {
  private static let log = Logger(subsystem: "com.loci.native.dev", category: "nearby")

  public init() {}

  public func advertise(
    _ mac: NearbyMac, listening: @escaping @Sendable (UInt16) async -> Void,
    serving: @escaping @Sendable (any WebSocket, Route) async -> Void
  ) async {
    for port in [DirectAddress.preferredPort, nil] {
      do {
        let listener = try Self.listener(announcing: mac, on: port)
        listener.onStateUpdate { listener, state in
          guard state == .ready, let port = listener.port?.rawValue else { return }
          Task { await listening(port) }
        }
        try await DirectSocket.serve(listener, serving: serving)
        return
      } catch is CancellationError {
        return
      } catch {
        Self.log.error("could not announce this Mac: \(error.localizedDescription, privacy: .public)")
      }
    }
  }

  /// On `port` when it is given, which fails when another program has it; on any free port otherwise.
  private static func listener(announcing mac: NearbyMac, on port: UInt16?) throws -> NetworkListener<TLV> {
    let service = BonjourListenerProvider.bonjour(
      name: mac.name, type: NearbyRecord.serviceType, txtRecord: NWTXTRecord(NearbyRecord.entries(of: mac)))
    let parameters = NWParametersBuilder.parameters { TLV { DirectSocket.tcp } }
    guard let port = port.flatMap(NWEndpoint.Port.init(rawValue:)) else {
      return try NetworkListener(for: service, using: parameters)
    }
    return try NetworkListener(for: service, using: parameters.localPort(port))
  }

  public func browse() -> AsyncStream<[Sighting]> {
    let (macs, continuation) = AsyncStream.makeStream(of: [Sighting].self, bufferingPolicy: .bufferingNewest(1))
    let browsing = Task {
      let browser = NetworkBrowser(for: .bonjour(NearbyRecord.serviceType, includeTxtRecord: true))
      do {
        try await browser.run { endpoints in
          continuation.yield(
            endpoints.compactMap { endpoint in
              let entries = endpoint.txtRecord.dictionary
              return NearbyRecord.mac(from: entries).map {
                Sighting(mac: $0, acceptsDirect: NearbyRecord.acceptsDirect(entries), endpoint: .bonjour(endpoint))
              }
            })
        }
      } catch {
        Self.log.error("could not look for nearby Macs: \(error.localizedDescription, privacy: .public)")
      }
      continuation.finish()
    }
    continuation.onTermination = { _ in browsing.cancel() }
    return macs
  }

  public func dial(_ sighting: Sighting) async throws(SocketError) -> any WebSocket {
    guard sighting.acceptsDirect else { throw .failed("not announced for direct connections") }
    switch sighting.endpoint {
    case .bonjour(let endpoint):
      return try await DirectSocket.open(NetworkConnection(to: endpoint) { TLV { DirectSocket.tcp } })
    case .address(let address):
      guard let port = NWEndpoint.Port(rawValue: address.port) else { throw .failed("no port") }
      let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(address.host), port: port)
      return try await DirectSocket.open(NetworkConnection(to: endpoint) { TLV { DirectSocket.tcp } })
    case .loopback:
      throw .failed("not on this network")
    }
  }
}
