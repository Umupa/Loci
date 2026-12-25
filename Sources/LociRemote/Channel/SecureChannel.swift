import Foundation

public enum ChannelError: Error, Hashable, Sendable {
  case socket(SocketError)
  case noise(NoiseError)
  /// The other side sent something that is not part of the protocol.
  case malformed
}

/// Messages of any size over a socket, each one encrypted with the session's transport keys. A message
/// larger than one Noise message goes as several, each prefixed with whether more follow, and messages
/// are sent strictly in order, since every one advances the nonce.
public actor SecureChannel {
  private let socket: any MessageSocket
  private var keys: TransportKeys
  private var isSending = false
  private var sendWaiters: [CheckedContinuation<Void, Never>] = []
  private var scratch = Data(capacity: SecureChannel.chunk + 1)

  static let chunk = CipherState.maximumMessage - CipherState.tagLength - 1

  init(socket: any MessageSocket, keys: TransportKeys) {
    self.socket = socket
    self.keys = keys
  }

  public func send(_ message: Data) async throws(ChannelError) {
    if isSending {
      await withCheckedContinuation { sendWaiters.append($0) }
    } else {
      isSending = true
    }
    defer {
      if sendWaiters.isEmpty {
        isSending = false
      } else {
        sendWaiters.removeFirst().resume()
      }
    }
    if let failure = await write(message) {
      throw failure
    }
  }

  private func write(_ message: Data) async -> ChannelError? {
    let frameCount = max(1, (message.count + Self.chunk - 1) / Self.chunk)
    var frames: [SocketMessage] = []
    frames.reserveCapacity(frameCount)
    var offset = message.startIndex
    repeat {
      let end = min(offset + Self.chunk, message.endIndex)
      let more: UInt8 = end < message.endIndex ? 1 : 0
      scratch.removeAll(keepingCapacity: true)
      scratch.append(more)
      if offset < end {
        scratch.append(message[offset..<end])
      }
      do throws(NoiseError) {
        let sealed = try keys.send.encrypt(scratch)
        frames.append(.binary(sealed))
      } catch {
        return .noise(error)
      }
      offset = end
    } while offset < message.endIndex

    do throws(SocketError) {
      if frames.count == 1 {
        try await socket.send(frames[0])
      } else {
        try await socket.sendBatch(frames)
      }
      return nil
    } catch {
      return .socket(error)
    }
  }

  /// The next whole message. Throws once the socket is closed.
  public func receive() async throws(ChannelError) -> Data {
    var message: Data?
    while true {
      let sealed: Data
      do {
        guard case .binary(let data) = try await socket.receive() else { throw ChannelError.malformed }
        sealed = data
      } catch let error as SocketError {
        throw .socket(error)
      } catch {
        throw .malformed
      }
      let opened: Data
      do throws(NoiseError) {
        opened = try keys.receive.decrypt(sealed)
      } catch {
        throw .noise(error)
      }
      guard let more = opened.first else { throw .malformed }
      let piece = opened.dropFirst()
      if message == nil {
        if more == 0 { return piece }
        var combined = Data(capacity: max(piece.count * 4, Self.chunk * 2))
        combined.append(piece)
        message = combined
      } else {
        message?.append(piece)
        if more == 0 { return message ?? Data() }
      }
    }
  }

  public func close() async {
    await socket.close(code: 1000)
  }
}
