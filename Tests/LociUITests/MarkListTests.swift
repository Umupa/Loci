import Foundation
import LociModel
import Testing

@testable import LociUI

/// HL-S8: key points and highlights are one list, in the order they come in the item.
@MainActor
struct MarkListTests {
  static let item = EntityID()

  static func point(_ start: Int, _ title: String) throws -> KeyPoint {
    try KeyPoint(
      place: .time(try TimeSpan(start: .seconds(start), end: .seconds(start + 5))), title: title, reason: "R")
  }

  static func note(at start: Int?) throws -> PlacedNote {
    let anchor: ItemAnchor =
      if let start { .time(try TimeSpan(start: .seconds(start), end: .seconds(start + 2))) } else { .whole }
    let note = try Note(
      id: EntityID(), locator: .item(item, anchor), excerpt: "said", savedAt: Timestamp(millisecondsSince1970: 0))
    return PlacedNote(note: note, range: nil)
  }

  static func names(_ marks: [Mark]) -> [String] {
    marks.map { mark in
      switch mark {
      case .keyPoint(let number, let point): "\(number) \(point.title)"
      case .note(let placed): "note \(placed.note.locator.time.map { "\($0.start.components.seconds)" } ?? "-")"
      }
    }
  }

  @Test func aVideosKeyPointsAndHighlightsInterleaveByWhenTheyStart() throws {
    let marks = MarkList.timed(
      keyPoints: [try Self.point(10, "Elephants"), try Self.point(60, "Trunks")],
      notes: [try Self.note(at: 90), try Self.note(at: 30), try Self.note(at: 10)])

    #expect(Self.names(marks) == ["1 Elephants", "note 10", "note 30", "2 Trunks", "note 90"])
  }

  @Test func whatHasNoPlaceComesLastInTheOrderGiven() throws {
    let marks = MarkList.ordered(
      keyPoints: [try Self.point(0, "A"), try Self.point(0, "B")], at: { $0.title == "A" ? nil : 40 },
      notes: [try Self.note(at: 5), try Self.note(at: nil)], at: { $0.note.locator.time == nil ? nil : 20 })

    #expect(Self.names(marks) == ["note 5", "2 B", "1 A", "note -"])
  }
}
