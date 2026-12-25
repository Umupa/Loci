import Foundation
import LociModel
import SwiftUI
import Testing

@testable import LociUI

@MainActor
struct LibraryPresentationTests {
  /// G-S3: cards fill the gallery row by row in library order, every row lined up.
  @Test func cardsFillRowsInLibraryOrder() {
    let frames = GalleryPlacement.frames(width: 644, count: 5) { width in width }

    #expect(frames.map(\.width) == [200, 200, 200, 200, 200])
    #expect(
      frames.map(\.origin) == [
        CGPoint(x: 0, y: 0), CGPoint(x: 222, y: 0), CGPoint(x: 444, y: 0),
        CGPoint(x: 0, y: 226), CGPoint(x: 222, y: 226),
      ])
  }

  @Test func aNarrowGalleryKeepsOneColumnInLibraryOrder() {
    let frames = GalleryPlacement.frames(width: 185, count: 3) { width in width }

    #expect(frames.map(\.width) == [185, 185, 185])
    #expect(frames.map(\.minX) == [0, 0, 0])
    #expect(frames.map(\.minY) == [0, 211, 422])
  }

  /// G-S5: only cards that arrive or leave land or fade; a gallery that only changes order moves them in place.
  @Test func cardsLandOnlyWhenTheyArriveOrLeave() {
    var entropy = Sample.Seeded()
    let tiles = (0..<3).map { index in
      GalleryPlacement.Tile(id: EntityID(at: Date(timeIntervalSince1970: Double(index)), entropy: &entropy))
    }

    #expect(GalleryPlacement.lands(from: tiles, to: tiles) == false)
    #expect(GalleryPlacement.lands(from: tiles, to: tiles.reversed()) == false)
    #expect(GalleryPlacement.lands(from: Array(tiles.prefix(2)), to: tiles))
    #expect(GalleryPlacement.lands(from: tiles, to: Array(tiles.dropFirst())))
  }

  /// Scrolling back over a screen just left finds its cards still made.
  @MainActor @Test func cardsAScreenAwayStayMade() {
    let shown = CGRect(x: 0, y: 1200, width: 900, height: 700)
    #expect(GalleryPlacement.kept(around: shown) == 500...2600)
    #expect(GalleryPlacement.kept(around: CGRect(x: 0, y: 0, width: 900, height: 100)) == -256...356)
  }

  @Test func aListShowsTheSavedPlaceInEachKindOfMaterial() throws {
    let item = try SampleLibrary().video.id
    let updatedAt = Timestamp(millisecondsSince1970: 1_763_337_600_000)
    func text(_ anchor: ItemAnchor, finished: Bool = false) -> Text? {
      LibraryRow.readingPosition(ReadingState(position: .item(item, anchor), finished: finished, updatedAt: updatedAt))
    }
    let time = ItemAnchor.time(try TimeSpan(start: .seconds(680)))
    let commit = try #require(CommitID(String(repeating: "a", count: 40)))
    let code = try CodeLines(path: "Sources/Layout.swift", lines: 24...24, commit: commit)

    #expect(LibraryRow.readingPosition(nil) == nil)
    #expect(text(.whole) == nil)
    #expect(text(time) == Text(verbatim: "11:20"))
    #expect(text(time, finished: true) == Text(.loci("talk.finished")))
    #expect(
      text(.quote(try TextQuote("Scaled Dot-Product Attention"))) == Text(verbatim: "Scaled Dot-Product Attention"))
    #expect(text(.page(try PageRegion(page: 6))) == Text(.loci("library.page \(6)")))
    #expect(text(.lines(code)) == Text(verbatim: "Layout.swift:24"))
  }

  @Test func cardBylinesNameTheKindOnlyWhereKindsAreMixed() throws {
    var entropy = Sample.Seeded()
    func item(_ kind: Item.Kind) throws -> Item {
      try Item(id: EntityID(at: Date(), entropy: &entropy), kind: kind, title: "A", language: "en")
    }
    let short = try item(.video(duration: .seconds(60)))
    let long = try item(.video(duration: .seconds(3600)))
    let article = try item(.article)

    #expect(LibraryEntries.mixesKinds([short, long]) == false)
    #expect(LibraryEntries.mixesKinds([short, article]))
    #expect(LibraryEntries.mixesKinds([]) == false)
  }
}
