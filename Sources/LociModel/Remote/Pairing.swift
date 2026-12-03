/// Four digits both Macs derive from the same handshake. Equal codes on both screens mean nobody sits in
/// between.
public struct PairingCode: Hashable, Sendable, CustomStringConvertible {
  /// Always four decimal digits.
  public let digits: String

  /// Takes the value modulo 10 000, padded with leading zeros.
  public init(_ value: UInt16) {
    let number = String(value % 10_000)
    digits = String(repeating: "0", count: 4 - number.count) + number
  }

  public var description: String { digits }
}

/// What the device asking to pair sees, in order. The stream ends after `paired` or `failed`; dropping it
/// cancels the pairing on both ends.
public enum PairingStep: Hashable, Sendable {
  /// Show the code and wait for the other Mac to allow.
  case code(PairingCode)
  case paired(Machine)
  case failed(PairingFailure)
}

/// A device that asks a Mac to pair.
public enum Device: Hashable, Sendable {
  case mac(Machine)
  case phone(Phone)

  public var name: String {
    switch self {
    case .mac(let machine): machine.name
    case .phone(let phone): phone.name
    }
  }
}

/// Another Mac or a phone asking to pair with this one, waiting for an answer.
public struct PairingRequest: Hashable, Sendable, Identifiable {
  public let id: EntityID
  public let from: Device
  public let code: PairingCode

  public init(id: EntityID, from: Device, code: PairingCode) {
    self.id = id
    self.from = from
    self.code = code
  }
}

public enum RemoteAvailability: Hashable, Sendable {
  case available
  /// This build has no relay address or registration key.
  case missingRelay
  /// Remote access could not start on this Mac.
  case unavailable
}

public enum PairingFailure: Error, Hashable, Sendable {
  /// The invite link's time ran out.
  case expired
  /// The invite link was already used.
  case used
  /// The invite link belongs to this Mac.
  case selfInvite
  /// The other Mac said no, or let the request go unanswered.
  case declined
  /// The other Mac or the relay could not be reached.
  case unreachable
  /// The other Mac answered but could not read this device's hello, or cannot pair by code over a direct
  /// connection: its Loci needs updating.
  case olderMac
  /// The task waiting for it was cancelled; neither Mac paired.
  case cancelled
}
