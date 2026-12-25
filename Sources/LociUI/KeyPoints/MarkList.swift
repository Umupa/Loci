import Foundation
import LociModel

/// One row of the highlights page: a key point the model picked, or a highlight the reader left.
enum Mark: Identifiable {
  /// The key point numbered `number` in the order they were picked.
  case keyPoint(number: Int, KeyPoint)
  case note(PlacedNote)

  var id: String {
    switch self {
    case .keyPoint(let number, _): "key-\(number)"
    case .note(let placed): placed.id.description
    }
  }
}

/// Key points and highlights in one list, in the order they come in the item.
enum MarkList {
  /// Each mark at its place, given as a time in milliseconds or a character offset; a key point comes before a
  /// highlight at the same place, and what has no place goes last, in the order given.
  static func ordered(
    keyPoints: [KeyPoint], at keyPointPlace: (KeyPoint) -> Int?, notes: [PlacedNote], at notePlace: (PlacedNote) -> Int?
  ) -> [Mark] {
    let keys = keyPoints.enumerated().map { index, point in
      (mark: Mark.keyPoint(number: index + 1, point), place: keyPointPlace(point), rank: 0, order: index)
    }
    let highlights = notes.enumerated().map { index, placed in
      (mark: Mark.note(placed), place: notePlace(placed), rank: 1, order: index)
    }
    return (keys + highlights).sorted { one, other in
      switch (one.place, other.place) {
      case (let a?, let b?) where a != b: a < b
      case (nil, _?): false
      case (_?, nil): true
      default: one.rank == other.rank ? one.order < other.order : one.rank < other.rank
      }
    }.map(\.mark)
  }

  /// A video's or a podcast's marks, by when they start.
  static func timed(keyPoints: [KeyPoint], notes: [PlacedNote]) -> [Mark] {
    ordered(
      keyPoints: keyPoints, at: { $0.span.map { $0.start.roundedMilliseconds } }, notes: notes,
      at: { $0.note.locator.time.map { $0.start.roundedMilliseconds } })
  }
}

extension ReadingText {
  /// Where `point` is in the text before translation, as a character offset, so it falls among the highlights.
  func place(of point: KeyPoint) -> Int? {
    guard let passage = point.passage else { return nil }
    return KeyPassageLayout.range(of: passage.text, in: map.isIdentity ? plain : map.original)?.location
  }
}
