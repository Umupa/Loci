import Foundation
import LociModel

/// Who is calling: a Mac, which can also be called back, or a phone, which only calls.
public enum Caller: Hashable, Sendable {
  case mac(Machine, PeerAddress)
  case phone(Phone, publicKey: Data)

  public var id: CallerID {
    switch self {
    case .mac(let machine, _): .mac(machine.id)
    case .phone(let phone, _): .phone(phone.id)
    }
  }

  public var publicKey: Data {
    switch self {
    case .mac(_, let address): address.publicKey
    case .phone(_, let key): key
    }
  }

  /// Whether the caller's id is the fingerprint of its key, so the two cannot disagree.
  var isConsistent: Bool {
    switch self {
    case .mac(let machine, let address): machine.id == MachineID(publicKey: address.publicKey)
    case .phone(let phone, let key): key.count == 32 && phone.id == PhoneID(publicKey: key)
    }
  }
}

/// A caller's id, whichever kind it is.
public enum CallerID: Hashable, Sendable {
  case mac(MachineID)
  case phone(PhoneID)
}

/// The first message, inside the handshake: who is calling, how to reach it back, why, and what it
/// understands.
///
/// A Mac's hello is the same JSON every Loci has sent, `from` and `address`, so an older Mac still reads it;
/// a phone's names the `phone` and its `publicKey` instead.
public struct Hello: Hashable, Sendable {
  public let caller: Caller
  public let purpose: Purpose
  /// `nil` from a Loci older than the exchange of capabilities.
  public let capabilities: WireCapabilities?

  public init(caller: Caller, purpose: Purpose, capabilities: WireCapabilities?) {
    self.caller = caller
    self.purpose = purpose
    self.capabilities = capabilities
  }
}

extension Hello: Codable {
  private enum CodingKeys: String, CodingKey { case from, address, phone, publicKey, purpose, capabilities }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    if let phone = try container.decodeIfPresent(Phone.self, forKey: .phone) {
      guard let key = Base64URL.decode(try container.decode(String.self, forKey: .publicKey)) else {
        throw DecodingError.dataCorruptedError(forKey: .publicKey, in: container, debugDescription: "Not a key")
      }
      caller = .phone(phone, publicKey: key)
    } else {
      caller = .mac(
        try container.decode(Machine.self, forKey: .from), try container.decode(PeerAddress.self, forKey: .address))
    }
    purpose = try container.decode(Purpose.self, forKey: .purpose)
    capabilities = try container.decodeIfPresent(WireCapabilities.self, forKey: .capabilities)
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch caller {
    case .mac(let machine, let address):
      try container.encode(machine, forKey: .from)
      try container.encode(address, forKey: .address)
    case .phone(let phone, let key):
      try container.encode(phone, forKey: .phone)
      try container.encode(Base64URL.encode(key), forKey: .publicKey)
    }
    try container.encode(purpose, forKey: .purpose)
    try container.encodeIfPresent(capabilities, forKey: .capabilities)
  }
}
