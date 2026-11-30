import Foundation
import LociModel

/// A phone paired with this Mac, as it is kept on disk.
public struct PairedPhone: Hashable, Codable, Sendable {
  public let phone: Phone
  /// The phone's Curve25519 public key, 32 bytes.
  public let publicKey: Data
  public let pairedAt: Timestamp
  /// How to reach it with pushes; `nil` until it says, and again after Apple says the token is gone.
  public var push: PushRegistration?

  public init(phone: Phone, publicKey: Data, pairedAt: Timestamp, push: PushRegistration? = nil) {
    self.phone = phone
    self.publicKey = publicKey
    self.pairedAt = pairedAt
    self.push = push
  }
}

/// The phones that may open this Mac, kept in `phones.json` beside the roster of Macs.
public struct PairedPhones: Sendable {
  public let root: URL

  public init(root: URL) {
    self.root = root
  }

  var file: URL { root.appending(path: "phones.json") }

  /// In the order they were paired. An unreadable list is empty: pairing again is the remedy.
  public func load() -> [PairedPhone] {
    (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([PairedPhone].self, from: $0) } ?? []
  }

  public func save(_ phones: [PairedPhone]) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try encoder.encode(phones).write(to: file, options: .atomic)
  }
}
