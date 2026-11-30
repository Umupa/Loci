import CryptoKit
import Foundation
import LociModel

public enum PushError: Error, Hashable, Sendable {
  /// A key in the pair is not a Curve25519 key.
  case unusableKey
  case cannotSeal
  /// Sealed by a format this side does not know.
  case unknownVersion
  /// Not sealed for this pair, changed on the way, or not a push at all.
  case unreadable
}

/// The key one Mac and one phone share for pushes. Nothing new is exchanged for it: each side combines its own
/// device key with the other's public key from pairing, so the relay and Apple, which only carry the sealed
/// bytes, cannot derive it.
public struct PushKey: Sendable {
  let key: SymmetricKey
  /// Binds what is sealed to this Mac and this phone.
  let binding: Data

  static let version: UInt8 = 1
  static let label = Data("loci push".utf8)

  /// The Mac's side, for sealing to a phone.
  public init(mac: DeviceKey, phone publicKey: Data) throws(PushError) {
    try self.init(own: mac, other: publicKey, macKey: mac.publicKey, phoneKey: publicKey)
  }

  /// The phone's side, for opening what a Mac sealed.
  public init(phone: DeviceKey, mac publicKey: Data) throws(PushError) {
    try self.init(own: phone, other: publicKey, macKey: publicKey, phoneKey: phone.publicKey)
  }

  private init(own: DeviceKey, other: Data, macKey: Data, phoneKey: Data) throws(PushError) {
    guard let otherKey = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: other),
      let shared = try? own.privateKey.sharedSecretFromKeyAgreement(with: otherKey)
    else { throw .unusableKey }
    binding =
      Data(MachineID(publicKey: macKey).fingerprint.utf8) + Data(PhoneID(publicKey: phoneKey).fingerprint.utf8)
    key = shared.hkdfDerivedSymmetricKey(
      using: SHA256.self, salt: Self.label, sharedInfo: Data("v\(Self.version)".utf8) + binding, outputByteCount: 32)
  }

  /// The message as the phone receives it: the format's version, then the sealed box.
  public func seal(_ message: PushMessage) throws(PushError) -> Data {
    guard let plain = try? JSONEncoder().encode(message),
      let box = try? ChaChaPoly.seal(plain, using: key, authenticating: authenticated)
    else { throw .cannotSeal }
    return Data([Self.version]) + box.combined
  }

  public func open(_ sealed: Data) throws(PushError) -> PushMessage {
    guard let version = sealed.first else { throw .unreadable }
    guard version == Self.version else { throw .unknownVersion }
    guard let box = try? ChaChaPoly.SealedBox(combined: sealed.dropFirst()),
      let plain = try? ChaChaPoly.open(box, using: key, authenticating: authenticated),
      let message = try? JSONDecoder().decode(PushMessage.self, from: plain)
    else { throw .unreadable }
    return message
  }

  private var authenticated: Data {
    Self.label + Data([Self.version]) + binding
  }
}
