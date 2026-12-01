import CryptoKit
import Foundation
import LociModel

/// Why a Mac or a phone dials a Mac.
public enum Purpose: Hashable, Codable, Sendable {
  /// A paired Mac or phone opens one of the two connections.
  case open(Lane)
  /// A nearby Mac asks to pair; both show the code derived from the handshake. Only Macs ask this way.
  case pair
  /// A pasted or scanned invite link; the link's secret is the handshake's pre-shared key.
  case invite(EntityID)
}

public enum Refusal: String, Error, Hashable, Codable, Sendable {
  /// The calling key is not in the roster: it was removed, or never paired.
  case unknown
  case inviteExpired
  case inviteUsed
}

/// The responder's answer in the second message. The capabilities are `nil` from a Loci older than their
/// exchange, which also ignores them.
enum Answer: Hashable, Codable, Sendable {
  case welcome(Machine, WireCapabilities?)
  case refused(Refusal)
}

/// What the responder does with a `Hello`. A refusal to a known key is sent inside the handshake, so the
/// caller can trust it; an invite that cannot be checked is refused in the clear.
public enum Decision: Sendable {
  case welcome(Machine, preSharedKey: Data?)
  case refuse(Refusal)
  /// Hang up without answering, for a caller not worth an answer right now, closing with `Greeting.hungUp`.
  case drop
}

public enum GreetingError: Error, Hashable, Sendable {
  case refused(Refusal)
  case channel(ChannelError)
  /// The key that answered is not the key of the Mac that was dialed, or the hello's key and Mac disagree.
  case impostor
  /// The Mac ended the handshake before answering: it could not read the hello. A Loci from before phones does
  /// this to a phone's hello. A Loci that reads the hello always answers it, if only to refuse.
  case notUnderstood
}

/// A finished handshake, on the side that dialed a Mac.
public struct Greeted: Sendable {
  public let channel: SecureChannel
  /// The Mac on the other end, as it named itself.
  public let peer: Machine
  public let peerAddress: PeerAddress
  public let purpose: Purpose
  /// The same on both ends only if nobody sits in between.
  public let code: PairingCode
  /// What the Mac answering understands; `nil` when its Loci is older than the exchange.
  public let peerCapabilities: WireCapabilities?
}

/// A finished handshake, on the Mac that answered.
public struct Answered: Sendable {
  public let channel: SecureChannel
  public let caller: Caller
  public let purpose: Purpose
  /// The same on both ends only if nobody sits in between.
  public let code: PairingCode
  /// What the caller understands; `nil` when its Loci is older than the exchange.
  public let callerCapabilities: WireCapabilities?
}

/// The Noise handshake between a caller and a Mac, with the hello and answer as its payloads. The first byte of the
/// first message names the pattern, which the responder must know before it can read anything.
public enum Greeting {
  /// A Mac dials another Mac.
  public static func dial(
    _ socket: any MessageSocket, as key: DeviceKey, me: Machine, to remote: PeerAddress, purpose: Purpose,
    preSharedKey: Data? = nil, capabilities: WireCapabilities? = Wire.capabilities
  ) async throws(GreetingError) -> Greeted {
    try await dial(
      socket, as: key, hello: Hello(caller: .mac(me, key.address), purpose: purpose, capabilities: capabilities),
      to: remote, preSharedKey: preSharedKey)
  }

  /// A phone dials a Mac. A phone has no address of its own: it is never dialed back.
  public static func dial(
    _ socket: any MessageSocket, as key: DeviceKey, phone: Phone, to remote: PeerAddress, purpose: Purpose,
    preSharedKey: Data? = nil, capabilities: WireCapabilities? = Wire.capabilities
  ) async throws(GreetingError) -> Greeted {
    try await dial(
      socket, as: key,
      hello: Hello(caller: .phone(phone, publicKey: key.publicKey), purpose: purpose, capabilities: capabilities),
      to: remote, preSharedKey: preSharedKey)
  }

  private static func dial(
    _ socket: any MessageSocket, as key: DeviceKey, hello: Hello, to remote: PeerAddress, preSharedKey: Data?
  ) async throws(GreetingError) -> Greeted {
    let pattern: HandshakePattern = preSharedKey == nil ? .ik : .ikpsk2
    guard let remoteKey = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: remote.publicKey) else {
      throw .impostor
    }
    var handshake = Handshake(
      pattern, role: .initiator, prologue: prologue, localStatic: key.privateKey, remoteStatic: remoteKey,
      preSharedKey: preSharedKey)
    do {
      try await socket.send(.binary(Data([pattern.marker]) + handshake.write(payload: JSONEncoder().encode(hello))))
      let reply: SocketMessage
      do {
        reply = try await socket.receive()
      } catch .closed(let code) where Self.unreadHello.contains(code) {
        throw GreetingError.notUnderstood
      }
      guard case .binary(let message) = reply else {
        if case .text(let text) = reply, let refusal = Refusal(rawValue: text) { throw GreetingError.refused(refusal) }
        throw GreetingError.channel(.malformed)
      }
      switch try JSONDecoder().decode(Answer.self, from: handshake.read(message)) {
      case .refused(let refusal):
        await socket.close(code: 1000)
        throw GreetingError.refused(refusal)
      case .welcome(let peer, let capabilities):
        guard peer.id == MachineID(publicKey: remote.publicKey) else { throw GreetingError.impostor }
        let channel = SecureChannel(socket: socket, keys: try handshake.transport())
        return Greeted(
          channel: channel, peer: peer, peerAddress: remote, purpose: hello.purpose,
          code: PairingCode(handshakeHash: handshake.hash), peerCapabilities: capabilities)
      }
    } catch {
      await socket.close(code: Self.protocolError)
      throw GreetingError(error)
    }
  }

  /// `nil` when the caller was refused; the socket is closed then.
  public static func answer(
    _ socket: any MessageSocket, as key: DeviceKey, capabilities: WireCapabilities? = Wire.capabilities,
    decide: @Sendable (Hello) async -> Decision
  ) async throws(GreetingError) -> Answered? {
    do {
      guard case .binary(let first) = try await socket.receive(), let marker = first.first,
        let pattern = HandshakePattern(marker: marker)
      else { throw GreetingError.channel(.malformed) }
      var handshake = Handshake(pattern, role: .responder, prologue: prologue, localStatic: key.privateKey)
      let hello = try JSONDecoder().decode(Hello.self, from: handshake.read(first.dropFirst()))
      guard let caller = handshake.remoteStatic?.rawRepresentation, hello.caller.publicKey == caller,
        hello.caller.isConsistent
      else { throw GreetingError.impostor }
      switch await decide(hello) {
      case .drop:
        await socket.close(code: Self.hungUp)
        return nil
      case .refuse(let refusal) where pattern == .ikpsk2:
        try await socket.send(.text(refusal.rawValue))
        await socket.close(code: 1000)
        return nil
      case .refuse(let refusal):
        try await socket.send(.binary(handshake.write(payload: JSONEncoder().encode(Answer.refused(refusal)))))
        await socket.close(code: 1000)
        return nil
      case .welcome(let me, let preSharedKey):
        if let preSharedKey { handshake.providePreSharedKey(preSharedKey) }
        let answer = Answer.welcome(me, capabilities)
        try await socket.send(.binary(handshake.write(payload: JSONEncoder().encode(answer))))
        let channel = SecureChannel(socket: socket, keys: try handshake.transport())
        return Answered(
          channel: channel, caller: hello.caller, purpose: hello.purpose,
          code: PairingCode(handshakeHash: handshake.hash), callerCapabilities: hello.capabilities)
      }
    } catch {
      await socket.close(code: Self.protocolError)
      throw GreetingError(error)
    }
  }

  static let prologue = Data("loci/1".utf8)
  /// The WebSocket close code for a message that breaks the protocol, which every Loci sends when it cannot
  /// read a hello.
  static let protocolError = 1002
  /// The close code for hanging up on a caller without answering: one the relay passes on, so the caller can
  /// tell it from a hello that could not be read.
  static let hungUp = 4100
  /// The close codes a caller sees for a hello the Mac could not read: the protocol error, and the normal
  /// close the relay turns it into (`Relay.closeCodeSeen`).
  static let unreadHello: Set<Int> = [protocolError, Relay.closeCodeSeen(protocolError)]
}

extension GreetingError {
  init(_ error: any Error) {
    switch error {
    case let error as GreetingError: self = error
    case let error as SocketError: self = .channel(.socket(error))
    case let error as NoiseError: self = .channel(.noise(error))
    case let error as ChannelError: self = .channel(error)
    default: self = .channel(.malformed)
    }
  }
}

extension HandshakePattern {
  var marker: UInt8 { self == .ik ? 1 : 2 }

  init?(marker: UInt8) {
    switch marker {
    case 1: self = .ik
    case 2: self = .ikpsk2
    default: return nil
    }
  }
}

extension PairingCode {
  /// Two bytes of a hash of the handshake, as four digits.
  init(handshakeHash: Data) {
    let digest = SHA256.hash(data: Data("loci pairing code".utf8) + handshakeHash)
    let bytes = Array(digest.prefix(2))
    self.init(UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
  }
}
