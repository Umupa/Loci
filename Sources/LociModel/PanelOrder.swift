import Foundation

/// Where one device keeps its own order of each home's panels. It never reaches the Mac: the Mac's column
/// keeps its own order, and every other device keeps theirs.
public protocol PanelOrdering: Sendable {
  /// The order kept for the home, or none when the person never moved its panels on this device.
  func order(of home: Home) -> [PanelPlace]
  func keep(_ order: [PanelPlace], of home: Home) throws
}

/// How a device's own order applies to the panels the Mac gives.
public enum PanelOrder {
  /// The slots in the kept order. A slot the order does not know yet stays where the Mac put it, and a place
  /// the Mac no longer has is left out.
  public static func arranged(_ slots: [PanelSlot], by kept: [PanelPlace]) -> [PanelSlot] {
    let rank = Dictionary(kept.enumerated().map { ($1, $0) }) { first, _ in first }
    let known = slots.indices.filter { rank[slots[$0].place] != nil }
    let sorted = known.map { slots[$0] }.sorted { rank[$0.place, default: 0] < rank[$1.place, default: 0] }
    var arranged = slots
    for (index, slot) in zip(known, sorted) { arranged[index] = slot }
    return arranged
  }

  /// `places` with `place` moved in front of `target`, or to the end when `target` is `nil`.
  public static func moving(_ place: PanelPlace, before target: PanelPlace?, in places: [PanelPlace]) -> [PanelPlace] {
    guard place != target else { return places }
    var moved = places.filter { $0 != place }
    let index = target.flatMap { moved.firstIndex(of: $0) } ?? moved.endIndex
    moved.insert(place, at: index)
    return moved
  }
}
