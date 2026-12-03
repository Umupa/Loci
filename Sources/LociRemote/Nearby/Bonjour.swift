import Foundation
import LociModel
import Network
import os

/// Finding Macs on the same network, being found, and connecting straight to them.
public protocol NearbyDiscovery: Sendable {
  /// Announces this Mac and takes direct connections, each handed to `serving`, until the calling task is
  /// cancelled.
  func advertise(_ mac: NearbyMac, serving: @escaping @Sendable (any WebSocket) async -> Void) async
  /// The Macs announcing themselves, again whenever the list changes, for as long as the stream is held.
  func browse() -> AsyncStream<[Sighting]>
  /// A direct connection to a Mac that was just seen, once it has answered. A Mac that does not answer leaves the
  /// dial waiting: the caller decides how long to wait.
  func dial(_ sighting: Sighting) async throws(SocketError) -> any WebSocket
}

/// Bonjour through the Network framework. The announced service is the listener for direct connections: TCP
/// with type-length-value frames (`DirectSocket`).
public struct BonjourDiscovery: NearbyDiscovery {
  private static let log = Logger(subsystem: "com.loci.native.dev", category: "nearby")

  public init() {}

  public func advertise(_ mac: NearbyMac, serving: @escaping @Sendable (any WebSocket) async -> Void) async {
    do {
      let listener = try NetworkListener(
        for: .bonjour(
          name: mac.name, type: NearbyRecord.serviceType, txtRecord: NWTXTRecord(NearbyRecord.entries(of: mac)))
      ) {
        TLV { TCP() }
      }
      try await DirectSocket.serve(listener, serving: serving)
    } catch is CancellationError {
      return
    } catch {
      Self.log.error("could not announce this Mac: \(error.localizedDescription, privacy: .public)")
    }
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
    guard case .bonjour(let endpoint) = sighting.endpoint, sighting.acceptsDirect else {
      throw .failed("not announced for direct connections")
    }
    return try await DirectSocket.open(NetworkConnection(to: endpoint) { TLV { TCP() } })
  }
}
