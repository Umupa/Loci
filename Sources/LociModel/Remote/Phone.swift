import Foundation

/// A phone's identity: the fingerprint of its device key. A different type from `MachineID`, so a phone
/// cannot be handed to anything that opens a Mac.
public struct PhoneID: Hashable, Sendable, TextCodable {
  /// Lowercase hex of the first 16 bytes of the SHA-256 of the device's public key.
  public let fingerprint: String

  public init(publicKey: Data) {
    fingerprint = MachineID.fingerprint(of: publicKey)
  }

  /// Parses a fingerprint as `description` writes it: exactly 32 lowercase hex digits.
  public init?(_ fingerprint: String) {
    guard fingerprint.wholeMatch(of: /[0-9a-f]{32}/) != nil else { return nil }
    self.fingerprint = fingerprint
  }

  public var description: String { fingerprint }
}

/// A phone paired with this Mac. It opens this Mac, directly or through the relay, and is never opened itself.
public struct Phone: Hashable, Codable, Sendable, Identifiable {
  public let id: PhoneID
  public let name: String

  public init(id: PhoneID, name: String) {
    self.id = id
    self.name = name
  }
}
