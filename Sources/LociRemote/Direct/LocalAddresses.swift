import Foundation
import LociModel

/// An address this Mac answers on, without the port: what it gives to the devices that open it, once it knows
/// where it listens.
public struct LocalAddress: Hashable, Sendable {
  public let host: String
  public let kind: DirectAddress.Kind

  public init(host: String, kind: DirectAddress.Kind) {
    self.host = host
    self.kind = kind
  }

  public func on(port: UInt16) -> DirectAddress {
    DirectAddress(host: host, port: port, kind: kind)
  }
}

/// The addresses this Mac answers on now, again whenever they change.
public protocol LocalAddresses: Sendable {
  /// The current addresses first, then each new list for as long as the stream is held.
  func watch() -> AsyncStream<[LocalAddress]>
}

/// A Mac that gives no addresses: it is reached through the relay, or found nearby.
public struct NoLocalAddresses: LocalAddresses {
  public init() {}

  public func watch() -> AsyncStream<[LocalAddress]> {
    AsyncStream { $0.yield([]) }
  }
}

/// Addresses changed by hand, for a Mac in a test that moves between networks.
public actor FixedAddresses: LocalAddresses {
  private var current: [LocalAddress]
  private var watchers: [AsyncStream<[LocalAddress]>.Continuation] = []

  public init(_ addresses: [LocalAddress]) {
    current = addresses
  }

  public nonisolated func watch() -> AsyncStream<[LocalAddress]> {
    let (addresses, continuation) = AsyncStream.makeStream(of: [LocalAddress].self)
    Task { await self.add(continuation) }
    return addresses
  }

  public func change(to addresses: [LocalAddress]) {
    current = addresses
    for watcher in watchers { watcher.yield(addresses) }
  }

  private func add(_ continuation: AsyncStream<[LocalAddress]>.Continuation) {
    watchers.append(continuation)
    continuation.yield(current)
  }
}
