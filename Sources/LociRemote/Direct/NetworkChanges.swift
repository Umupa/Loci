import Foundation
import Network

/// Tells when the device's network changes: Wi-Fi joined or left, an interface up or down.
public protocol NetworkChanges: Sendable {
  /// One element for each change after the stream is made, for as long as it is held.
  func changes() -> AsyncStream<Void>
}

/// The system's network path, watched with `NWPathMonitor`.
public struct PathChanges: NetworkChanges {
  public init() {}

  public func changes() -> AsyncStream<Void> {
    let (changes, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    let watching = Task {
      var last: String?
      for await path in NWPathMonitor() {
        let now = "\(path.status) \(path.availableInterfaces.map(\.name).sorted())"
        if let last, last != now { continuation.yield() }
        last = now
      }
      continuation.finish()
    }
    continuation.onTermination = { _ in watching.cancel() }
    return changes
  }
}

/// A network that never changes, for a device that does not look for Macs nearby.
public struct UnchangingNetwork: NetworkChanges {
  public init() {}

  public func changes() -> AsyncStream<Void> {
    AsyncStream { _ in }
  }
}

/// A network changed by hand, for a device in a test that moves between networks.
public actor NetworkSwitch: NetworkChanges {
  private var watchers: [AsyncStream<Void>.Continuation] = []

  public init() {}

  public nonisolated func changes() -> AsyncStream<Void> {
    let (changes, continuation) = AsyncStream.makeStream(of: Void.self)
    Task { await self.watch(continuation) }
    return changes
  }

  public func change() {
    for watcher in watchers { watcher.yield() }
  }

  private func watch(_ continuation: AsyncStream<Void>.Continuation) {
    watchers.append(continuation)
  }
}
