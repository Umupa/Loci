import Foundation
import LociModel

/// What each phone was pushed and has not been taken back: the cards notified, and the live activities ended. Kept
/// so a card is not pushed twice, or its notification left behind, across restarts of the app.
public struct PushLedger: Hashable, Codable, Sendable {
  /// The cards notified to each phone, by the phone's fingerprint.
  public var cards: [String: Set<EntityID>]
  /// Live activity tokens already ended.
  public var ended: Set<Data>

  public init(cards: [String: Set<EntityID>] = [:], ended: Set<Data> = []) {
    self.cards = cards
    self.ended = ended
  }
}

/// Where the ledger is kept, beside the phones.
public struct PushLedgerFile: Sendable {
  public let root: URL

  public init(root: URL) {
    self.root = root
  }

  var file: URL { root.appending(path: "push-ledger.json") }

  /// An unreadable ledger is empty: at worst a card is notified again.
  public func load() -> PushLedger {
    (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(PushLedger.self, from: $0) } ?? PushLedger()
  }

  public func save(_ ledger: PushLedger) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try JSONEncoder().encode(ledger).write(to: file, options: .atomic)
  }
}
