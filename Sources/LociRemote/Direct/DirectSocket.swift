import Foundation
import LociModel
import Network

/// A connection straight to a Mac on the same network: TCP with each message in a type-length-value frame.
/// The types stand in for what a WebSocket carries, so the same handshake, channel and heartbeat run on it as
/// on a connection through the relay.
actor DirectSocket: WebSocket {
  enum Kind: Int {
    case text = 1
    case binary, ping, pong
    /// Carries the close code in two bytes, big-endian.
    case close
  }

  private var connection: NetworkConnection<TLV>?
  private let inbox = Mailbox<SocketMessage>()
  private var reading: Task<Void, Never>?
  private var pongs: [CheckedContinuation<Bool, Never>] = []
  private var closedWith: Int?
  private var endWaiters: [CheckedContinuation<Void, Never>] = []
  private var writing = 0
  private var drainWaiters: [CheckedContinuation<Void, Never>] = []

  init(_ connection: NetworkConnection<TLV>) {
    self.connection = connection
  }

  /// Starts reading; until then nothing sent to this end is taken.
  func start() {
    reading = Task { await self.read() }
  }

  /// A connection to a listening Mac, once the Mac has answered a ping.
  static func open(_ connection: NetworkConnection<TLV>) async throws(SocketError) -> DirectSocket {
    let socket = DirectSocket(connection)
    await socket.start()
    do throws(SocketError) {
      try await socket.ping()
    } catch {
      await socket.close(code: 1001)
      throw error
    }
    return socket
  }

  /// Low-latency TCP configuration with Nagle's algorithm and delayed-ACK stretching disabled.
  package static var tcp: TCP {
    TCP().noDelay(true).ackStretchingDisabled(true)
  }

  func send(_ message: SocketMessage) async throws(SocketError) {
    switch message {
    case .text(let text): try await write(Data(text.utf8), as: .text)
    case .binary(let data): try await write(data, as: .binary)
    }
  }

  func sendBatch(_ messages: [SocketMessage]) async throws(SocketError) {
    for message in messages {
      try await send(message)
    }
  }

  func receive() async throws(SocketError) -> SocketMessage {
    guard let message = await inbox.take() else { throw .closed(code: closedWith ?? 1006) }
    return message
  }

  func ping() async throws(SocketError) {
    try await write(Data(), as: .ping)
    let answered = await withCheckedContinuation { continuation in
      if closedWith != nil { return continuation.resume(returning: false) }
      pongs.append(continuation)
    }
    if !answered { throw .closed(code: closedWith ?? 1006) }
  }

  func close(code: Int) async {
    guard closedWith == nil, let connection else { return }
    let bytes = Data([UInt8(truncatingIfNeeded: code >> 8), UInt8(truncatingIfNeeded: code)])
    writing += 1
    try? await connection.send(bytes, type: Kind.close.rawValue, lastMessage: true)
    finishWriting()
    await end(code: code)
  }

  /// Returns once the socket is closed, by either end.
  func ended() async {
    guard closedWith == nil else { return }
    await withCheckedContinuation { endWaiters.append($0) }
  }

  /// Ends the socket without telling the other end, for a listener that is going away.
  func abandon() async {
    await end(code: 1001)
  }

  /// Returns once nothing uses the connection any more: the reader has stopped and no send is in flight. The
  /// listener's connection must outlive every use of it.
  func drained() async {
    await reading?.value
    while writing > 0 { await withCheckedContinuation { drainWaiters.append($0) } }
  }

  private func write(_ data: Data, as kind: Kind) async throws(SocketError) {
    guard closedWith == nil, let connection else { throw .closed(code: closedWith ?? 1006) }
    writing += 1
    defer { finishWriting() }
    do {
      try await connection.send(data, type: kind.rawValue)
    } catch {
      await end(code: 1006)
      throw .failed(error.localizedDescription)
    }
  }

  private func finishWriting() {
    writing -= 1
    guard writing == 0 else { return }
    for waiter in drainWaiters { waiter.resume() }
    drainWaiters = []
  }

  private func read() async {
    guard let connection else { return }
    var pending = Data()
    while closedWith == nil {
      let frame: TLV.Message<Data>
      do {
        frame = try await connection.receive()
      } catch {
        return await end(code: 1006)
      }
      pending.append(frame.content)
      guard frame.metadata.isComplete else { continue }
      let content = pending
      pending = Data()
      switch Kind(rawValue: frame.metadata.type) {
      case .text: await inbox.put(.text(String(decoding: content, as: UTF8.self)))
      case .binary: await inbox.put(.binary(content))
      case .ping: try? await write(Data(), as: .pong)
      case .pong: if !pongs.isEmpty { pongs.removeFirst().resume(returning: true) }
      case .close:
        let code =
          content.count == 2 ? Int(content[content.startIndex]) << 8 | Int(content[content.startIndex + 1]) : 1005
        return await end(code: code)
      case nil: return await end(code: 1002)
      }
    }
  }

  private func end(code: Int) async {
    guard closedWith == nil else { return }
    closedWith = code
    await inbox.finish()
    for waiter in pongs { waiter.resume(returning: false) }
    pongs = []
    for waiter in endWaiters { waiter.resume() }
    endWaiters = []
    reading?.cancel()
    connection = nil
  }
}

extension DirectSocket {
  /// Hands each connection to `serving` as a socket, with the way it came, and keeps it open until either end
  /// closes it.
  static func serve(
    _ listener: NetworkListener<TLV>, serving: @escaping @Sendable (any WebSocket, Route) async -> Void
  ) async throws {
    try await listener.run { connection in
      let route = TunnelSign.route(of: connection.currentPath, from: connection.remoteEndpoint)
      let socket = DirectSocket(connection)
      await socket.start()
      let handing = Task { await serving(socket, route) }
      await withTaskCancellationHandler {
        await socket.ended()
      } onCancel: {
        Task { await socket.abandon() }
      }
      handing.cancel()
      await socket.drained()
    }
  }
}
