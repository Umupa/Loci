import Foundation
import LociModel
import Testing

@testable import LociUI

@MainActor
struct LibraryShelfTests {
  private var entropy = Sample.Seeded()

  private mutating func item(_ title: String, _ kind: Item.Kind = .article, at second: Double) throws -> Item {
    try Item(
      id: EntityID(at: Date(timeIntervalSince1970: second), entropy: &entropy), kind: kind, title: title,
      language: "en")
  }

  private func state(_ item: Item, at milliseconds: Int64, finished: Bool = false) throws -> ReadingState {
    ReadingState(
      position: .item(item.id, .quote(try TextQuote("Here"))), finished: finished,
      updatedAt: Timestamp(millisecondsSince1970: milliseconds))
  }

  /// SH-S1: what is under way leads, the one touched last first, then what has not been opened, newest first;
  /// finished items stay in the list only.
  @Test mutating func underWayLeadsThenTheNewestUnopened() throws {
    let older = try item("Older", at: 1)
    let finished = try item("Finished", at: 2)
    let readEarlier = try item("Read earlier", at: 3)
    let readLast = try item("Read last", at: 4)
    let newest = try item("Newest", at: 5)
    let states = [
      finished.id: try state(finished, at: 900, finished: true),
      readEarlier.id: try state(readEarlier, at: 100),
      readLast.id: try state(readLast, at: 200),
    ]

    let shelf = LibraryShelf.picks(
      from: [newest, readLast, readEarlier, finished, older], category: nil, progress: Progress(states: states))

    #expect(shelf.map(\.title) == ["Read last", "Read earlier", "Newest", "Older"])
  }

  /// SH-S2: each page's shelf holds only its own kind.
  @Test mutating func aCategoryShelfHoldsOnlyItsKind() throws {
    let article = try item("Article", at: 1)
    let video = try item("Video", .video(duration: .seconds(60)), at: 2)

    let shelf = LibraryShelf.picks(from: [video, article], category: .video, progress: Progress())

    #expect(shelf.map(\.title) == ["Video"])
  }

  /// SH-S3: the shelf shows only while the list under it holds more than one row of cards.
  @Test func theShelfShowsOnlyAboveALongerList() {
    #expect(LibraryShelf.shows(picks: 4, total: 12, columns: 4))
    #expect(LibraryShelf.shows(picks: 4, total: 4, columns: 4) == false)
    #expect(LibraryShelf.shows(picks: 0, total: 12, columns: 4) == false)
  }
}
