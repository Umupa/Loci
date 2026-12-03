import CryptoKit
import Foundation

/// A Mac's identity: the fingerprint of its device key, stable for as long as the key is.
public struct MachineID: Hashable, Sendable, TextCodable {
  /// Lowercase hex of the first 16 bytes of the SHA-256 of the device's public key.
  public let fingerprint: String

  public init(publicKey: Data) {
    fingerprint = Self.fingerprint(of: publicKey)
  }

  static func fingerprint(of publicKey: Data) -> String {
    SHA256.hash(data: publicKey).prefix(16).map { String(format: "%02x", $0) }.joined()
  }

  /// Parses a fingerprint as `description` writes it: exactly 32 lowercase hex digits.
  public init?(_ fingerprint: String) {
    guard fingerprint.wholeMatch(of: /[0-9a-f]{32}/) != nil else { return nil }
    self.fingerprint = fingerprint
  }

  public var description: String { fingerprint }
}

/// What kind of Mac it is, which decides its icon.
public enum MachineModel: String, Hashable, Codable, Sendable, CaseIterable {
  case laptop, mini, iMac, studio, pro, other
}

/// A Mac whose Loci and library the window can show.
public struct Machine: Hashable, Codable, Sendable, Identifiable {
  public let id: MachineID
  public let name: String
  public let model: MachineModel

  public init(id: MachineID, name: String, model: MachineModel) {
    self.id = id
    self.name = name
    self.model = model
  }
}

/// The way a connection to a Mac goes right now.
public enum Route: String, Hashable, Codable, Sendable {
  /// Straight to the Mac on the same network, not through the relay.
  case direct
  /// Straight to the Mac but from another network, through a tunnel such as Tailscale or a VPN.
  case tunnel
  case relay
}

/// The ways a Mac may be reached, chosen by the device that opens it and kept in that device's roster.
public enum Reach: String, Hashable, Codable, Sendable, CaseIterable {
  /// Directly when the Mac answers there, through the relay otherwise.
  case automatic
  /// Only directly, on the same network or through a tunnel; never through the relay.
  case localOnly
}

/// How a paired Mac can be reached right now.
public enum Link: Hashable, Sendable {
  case connected(Route)
  /// It was reachable a moment ago and is being dialed again.
  case reconnecting
  /// It cannot be reached: asleep, quit, or this device has no network.
  case offline
  /// Its reach is local only and it answers on none of its direct addresses, or its Loci predates direct
  /// connections.
  case away

  /// The way the connection goes; `nil` unless connected.
  public var route: Route? {
    guard case .connected(let route) = self else { return nil }
    return route
  }

  public var isConnected: Bool { route != nil }
}

/// A Mac in the roster with how it can be reached.
public struct PairedMachine: Hashable, Sendable, Identifiable {
  public let machine: Machine
  public let link: Link
  public let reach: Reach

  public init(machine: Machine, link: Link, reach: Reach = .automatic) {
    self.machine = machine
    self.link = link
    self.reach = reach
  }

  public var id: MachineID { machine.id }
}

/// A phone in the roster with the way it is connected to this Mac now.
public struct RosterPhone: Hashable, Sendable, Identifiable {
  public let phone: Phone
  /// `nil` while the phone has no connection open.
  public let route: Route?

  public init(phone: Phone, route: Route?) {
    self.phone = phone
    self.route = route
  }

  public var id: PhoneID { phone.id }
  public var name: String { phone.name }
}

/// This Mac, the Macs paired with it in menu order, and the phones that may open it.
public struct Roster: Hashable, Sendable {
  public let this: Machine
  public let paired: [PairedMachine]
  /// In the order they were paired. A phone only opens this Mac; it is never opened.
  public let phones: [RosterPhone]

  public init(this: Machine, paired: [PairedMachine], phones: [RosterPhone] = []) {
    self.this = this
    self.paired = paired
    self.phones = phones
  }
}

/// How another Mac is reached through the relay and recognized when it answers.
public struct PeerAddress: Hashable, Sendable {
  /// The relay routes `/c/<routeToken>/…` to the Mac; 43 base64url characters.
  public let routeToken: String
  /// The Mac's Curve25519 public key, 32 bytes.
  public let publicKey: Data

  public init?(routeToken: String, publicKey: Data) {
    guard routeToken.wholeMatch(of: /[A-Za-z0-9_-]{43}/) != nil, publicKey.count == 32 else { return nil }
    self.routeToken = routeToken
    self.publicKey = publicKey
  }
}

extension PeerAddress: Codable {
  private enum CodingKeys: String, CodingKey { case routeToken, publicKey }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let token = try container.decode(String.self, forKey: .routeToken)
    guard let key = Base64URL.decode(try container.decode(String.self, forKey: .publicKey)),
      let address = PeerAddress(routeToken: token, publicKey: key)
    else {
      throw DecodingError.dataCorruptedError(
        forKey: .routeToken, in: container, debugDescription: "Not a relay address")
    }
    self = address
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(routeToken, forKey: .routeToken)
    try container.encode(Base64URL.encode(publicKey), forKey: .publicKey)
  }
}

/// A Mac on the same network running Loci, not yet paired.
public struct NearbyMac: Hashable, Sendable, Identifiable {
  public let machine: Machine
  public let address: PeerAddress

  /// The Mac's id is the fingerprint of the address's key, so the two cannot disagree.
  public init(name: String, model: MachineModel, address: PeerAddress) {
    machine = Machine(id: MachineID(publicKey: address.publicKey), name: name, model: model)
    self.address = address
  }

  public var id: MachineID { machine.id }
  public var name: String { machine.name }
  public var model: MachineModel { machine.model }
}
