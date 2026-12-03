import Foundation
import LociModel
import LociRemote

extension MachinesService {
  /// Where this Mac can be dialed straight now, then again whenever that changes: each address it answers on, at
  /// the port it listens on. None until it listens.
  nonisolated func directAddresses() -> AsyncStream<[DirectAddress]> {
    let (addresses, continuation) = AsyncStream.makeStream(
      of: [DirectAddress].self, bufferingPolicy: .bufferingNewest(1))
    Task { await self.watchAddresses(continuation) }
    return addresses
  }

  func listen(on port: UInt16) {
    listeningPort = port
    publishAddresses()
  }

  func answer(on addresses: [LocalAddress]) {
    answersOn = addresses
    publishAddresses()
  }

  private var currentAddresses: [DirectAddress] {
    guard let listeningPort else { return [] }
    return answersOn.map { $0.on(port: listeningPort) }
  }

  private func publishAddresses() {
    let addresses = currentAddresses
    for watcher in addressWatchers.values { watcher.yield(addresses) }
  }

  private func watchAddresses(_ continuation: AsyncStream<[DirectAddress]>.Continuation) {
    let id = allocateWatcher()
    addressWatchers[id] = continuation
    continuation.yield(currentAddresses)
    continuation.onTermination = { _ in Task { await self.dropAddressWatcher(id) } }
  }

  private func dropAddressWatcher(_ id: Int) {
    addressWatchers[id] = nil
  }
}
