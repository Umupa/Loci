import Foundation
import LociModel
import LociRemote

/// What a subscription receives on the wire.
package enum FeedFrame: Sendable {
  case whole(JSONValue)
  case delta(JSONDelta)
  case refused(HostError)
}

/// This device's end of one connection to a Mac: calls wait for their replies by id, subscriptions get
/// their frames, and everything still waiting fails with `offline` when the connection ends. What the Mac
/// said it does not understand is not sent: it fails with `olderMac` at once.
package actor CallerSession {
  private let channel: SecureChannel
  /// What the Mac said it understands; `nil` from a Mac older than the exchange, which is asked everything.
  private let capabilities: WireCapabilities?
  private let unpaired: @Sendable () async -> Void
  private var nextID: UInt32 = 0
  private var pending: [UInt32: CheckedContinuation<Result<Data, HostError>, Never>] = [:]
  private var feeds: [UInt32: AsyncStream<FeedFrame>.Continuation] = [:]
  private var isEnded = false
  private var endWaiters: [UInt64: CheckedContinuation<Void, Never>] = [:]
  private var waiterSerial: UInt64 = 0
  private var isRetiring = false
  private let deltaDecoder = JSONDecoder()

  /// `unpaired` runs when the other Mac says it removed this one.
  package init(
    channel: SecureChannel, capabilities: WireCapabilities?, unpaired: @escaping @Sendable () async -> Void
  ) {
    self.channel = channel
    self.capabilities = capabilities
    self.unpaired = unpaired
  }

  package func start() {
    Task { await self.read() }
  }

  /// Returns once the connection has ended, or the task waiting for it is cancelled.
  package func ended() async {
    guard !isEnded, !Task.isCancelled else { return }
    waiterSerial += 1
    let waiter = waiterSerial
    await withTaskCancellationHandler {
      await withCheckedContinuation { endWaiters[waiter] = $0 }
    } onCancel: {
      Task { await self.stopWaiting(waiter) }
    }
  }

  private func stopWaiting(_ waiter: UInt64) {
    endWaiters.removeValue(forKey: waiter)?.resume()
  }

  /// How many are waiting for the connection to end.
  package var waitingForEnd: Int { endWaiters.count }

  /// A call, an upload or a subscription is still waiting on this connection.
  package var isBusy: Bool { !pending.isEmpty || !feeds.isEmpty }

  /// Whether the remote Mac explicitly advertised support for `subscription` during capability exchange.
  package func knows(subscription name: String) -> Bool {
    capabilities?.knows(subscription: name) == true
  }

  package func close() async {
    await channel.close()
  }

  /// Lets the connection go once another has taken its place: every subscription ends at once, so its follower
  /// subscribes again on the new connection, and the connection closes when the last call in flight is answered.
  package func retire() async {
    isRetiring = true
    let ending = feeds
    feeds = [:]
    for (id, feed) in ending {
      feed.finish()
      await send(.unsubscribe(id: id))
    }
    await closeIfRetired()
  }

  private func closeIfRetired() async {
    guard isRetiring, pending.isEmpty else { return }
    await close()
  }

  func send(_ frame: Frame) async {
    try? await channel.send(frame.encoded)
  }

  package func call(_ name: String, body: Data) async -> Result<Data, HostError> {
    guard !isEnded else { return .failure(.offline) }
    guard capabilities?.knows(command: name) != false else { return .failure(.olderMac) }
    let id = allocate()
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        pending[id] = continuation
        Task { await self.sendOrFail(.call(id: id, name: name, body: body), id: id) }
      }
    } onCancel: {
      Task { await self.cancel(id) }
    }
  }

  /// Sends a file in pieces and returns the host's name for it.
  func upload(_ pieces: AsyncThrowingStream<Data, any Error>, named name: String) async -> Result<Data, HostError> {
    guard !isEnded else { return .failure(.offline) }
    let id = allocate()
    return await withCheckedContinuation { continuation in
      pending[id] = continuation
      Task { await self.stream(pieces, named: name, id: id) }
    }
  }

  package func subscribe(_ name: String, body: Data) -> (UInt32, AsyncStream<FeedFrame>) {
    let id = allocate()
    let (frames, continuation) = AsyncStream.makeStream(of: FeedFrame.self)
    if isEnded {
      continuation.finish()
    } else if capabilities?.knows(subscription: name) == false {
      continuation.yield(.refused(.olderMac))
      continuation.finish()
    } else {
      feeds[id] = continuation
      Task { await self.send(.subscribe(id: id, name: name, body: body)) }
    }
    return (id, frames)
  }

  func unsubscribe(_ id: UInt32) async {
    guard feeds.removeValue(forKey: id) != nil else { return }
    await send(.unsubscribe(id: id))
  }

  private func allocate() -> UInt32 {
    nextID &+= 1
    return nextID
  }

  private func cancel(_ id: UInt32) async {
    guard let waiting = pending.removeValue(forKey: id) else { return }
    waiting.resume(returning: .failure(.offline))
    await send(.cancel(id: id))
    await closeIfRetired()
  }

  private func sendOrFail(_ frame: Frame, id: UInt32) async {
    do {
      try await channel.send(frame.encoded)
    } catch {
      pending.removeValue(forKey: id)?.resume(returning: .failure(.offline))
    }
  }

  private func stream(_ pieces: AsyncThrowingStream<Data, any Error>, named name: String, id: UInt32) async {
    do {
      for try await piece in pieces { try await channel.send(Frame.uploadPart(id: id, bytes: piece).encoded) }
      try await channel.send(Frame.uploadEnd(id: id, fileName: name).encoded)
    } catch is ChannelError {
      pending.removeValue(forKey: id)?.resume(returning: .failure(.offline))
    } catch {
      pending.removeValue(forKey: id)?.resume(returning: .failure(.storage(error.localizedDescription)))
    }
  }

  private func read() async {
    while let message = try? await channel.receive() {
      guard let frame = Frame(message) else { continue }
      await handle(frame)
    }
    isEnded = true
    for waiting in pending.values { waiting.resume(returning: .failure(.offline)) }
    pending = [:]
    for feed in feeds.values { feed.finish() }
    feeds = [:]
    for waiter in endWaiters.values { waiter.resume() }
    endWaiters = [:]
  }

  private func handle(_ frame: Frame) async {
    switch frame {
    case .reply(let id, let body):
      pending.removeValue(forKey: id)?.resume(returning: .success(body))
      await closeIfRetired()
    case .failure(let id, let error):
      if let waiting = pending.removeValue(forKey: id) {
        waiting.resume(returning: .failure(error))
        await closeIfRetired()
      } else {
        feeds.removeValue(forKey: id).map {
          $0.yield(.refused(error))
          $0.finish()
        }
      }
    case .feed(let id, let body):
      guard let json = try? JSONValue(decoding: body) else { return }
      feeds[id]?.yield(.whole(json))
    case .delta(let id, let body):
      guard let delta = try? deltaDecoder.decode(JSONDelta.self, from: body) else { return }
      feeds[id]?.yield(.delta(delta))
    case .unpaired:
      await unpaired()
    case .call, .cancel, .subscribe, .unsubscribe, .resend, .uploadPart, .uploadEnd:
      return
    }
  }

  func resend(_ id: UInt32) async {
    await send(.resend(id: id))
  }
}
