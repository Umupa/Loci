import LociModel
import SwiftUI

/// Lays cards out in rows, in library order, and builds only those near the scroll viewport.
struct LibraryGallery<Cards: View>: View {
  let tiles: [GalleryPlacement.Tile]
  @ViewBuilder let card: (EntityID, CGFloat) -> Cards
  @State private var width: CGFloat = 0
  @State private var placement = GalleryPlacement(width: 0, tiles: [])

  var body: some View {
    HStack(alignment: .top, spacing: GalleryPlacement.columnGap) {
      ForEach(placement.columns) { column in
        GalleryColumn(column: column, card: card)
      }
    }
    .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { next in
      width = next
      placement = GalleryPlacement(width: next, tiles: tiles)
    }
    .onChange(of: tiles) { old, new in
      let next = GalleryPlacement(width: width, tiles: new)
      if GalleryPlacement.lands(from: old, to: new) {
        withAnimation(Motion.land) { placement = next }
      } else {
        placement = next
      }
    }
  }
}

private struct GalleryColumn<Cards: View>: View {
  let column: GalleryPlacement.Column
  let card: (EntityID, CGFloat) -> Cards
  @State private var visible = 0..<0

  var body: some View {
    let cards = column.cards[visible.clamped(to: column.cards.indices)]
    VStack(alignment: .leading, spacing: GalleryPlacement.cardGap) {
      ForEach(cards) { tile in
        card(tile.id, tile.frame.width)
          .frame(width: tile.frame.width, height: tile.frame.height, alignment: .topLeading)
          .transition(.landing)
      }
    }
    .offset(y: cards.first?.frame.minY ?? 0)
    .frame(width: column.width, height: column.height, alignment: .topLeading)
    .onGeometryChange(for: Range<Int>.self) { [column] geometry in
      let bounds = geometry.bounds(of: .scrollView) ?? CGRect(origin: .zero, size: geometry.size)
      return column.visible(in: GalleryPlacement.kept(around: bounds))
    } action: {
      visible = $0
    }
  }
}

struct GalleryPlacement {
  struct Tile: Equatable {
    let id: EntityID
  }

  struct Placed: Identifiable, Sendable {
    let id: EntityID
    let frame: CGRect
  }

  struct Column: Identifiable, Sendable {
    let id: Int
    let cards: [Placed]
    let width: CGFloat
    let height: CGFloat

    func visible(in range: ClosedRange<CGFloat>) -> Range<Int> {
      let first = boundary { $0.frame.maxY >= range.lowerBound }
      let last = boundary { $0.frame.minY > range.upperBound }
      return first..<last
    }

    private func boundary(_ isPast: (Placed) -> Bool) -> Int {
      var start = 0
      var end = cards.count
      while start < end {
        let middle = (start + end) / 2
        if isPast(cards[middle]) { end = middle } else { start = middle + 1 }
      }
      return start
    }
  }

  /// The stretch of a column whose cards stay made: a screen above and below what shows, so scrolling back and
  /// forth does not make the same cards again, and a library a few screens long is made once.
  static func kept(around shown: CGRect) -> ClosedRange<CGFloat> {
    let ahead = max(shown.height, 256)
    return (shown.minY - ahead)...(shown.maxY + ahead)
  }

  /// Cards land or fade only when some arrive or leave; a new order moves them without a bounce.
  static func lands(from old: [Tile], to new: [Tile]) -> Bool {
    Set(old.map(\.id)) != Set(new.map(\.id))
  }

  static let columnGap: CGFloat = 22
  static let cardGap: CGFloat = 26
  let columns: [Column]

  @MainActor init(width: CGFloat, tiles: [Tile]) {
    let frames =
      width > 0
      ? Self.frames(width: width, count: tiles.count, height: GalleryCard.height(at:))
      : []
    let placed = zip(tiles, frames).map { tile, frame in Placed(id: tile.id, frame: frame) }
    columns = Dictionary(grouping: placed) { $0.frame.minX }
      .sorted { $0.key < $1.key }
      .enumerated().compactMap { index, column in
        guard let last = column.value.last else { return nil }
        return Column(id: index, cards: column.value, width: last.frame.width, height: last.frame.maxY)
      }
  }

  /// Each card's frame: as many columns as fit `width`, filled row by row, every card as tall as `height`
  /// makes one of its width.
  static func frames(width: CGFloat, count: Int, height: (CGFloat) -> CGFloat) -> [CGRect] {
    let gap = columnGap
    let columns = max(1, Int((width + gap) / (Size.cardMinimumWidth + gap)))
    let cardWidth = min(340, (width - gap * CGFloat(columns - 1)) / CGFloat(columns))
    let cardHeight = height(cardWidth)
    return (0..<count).map { index in
      CGRect(
        x: CGFloat(index % columns) * (cardWidth + gap), y: CGFloat(index / columns) * (cardHeight + cardGap),
        width: cardWidth, height: cardHeight)
    }
  }
}

extension AnyTransition {
  /// A card dropping into the gallery from a little above, settling with a small bounce.
  static var landing: AnyTransition {
    .asymmetric(
      insertion: .modifier(active: Landing(lifted: true), identity: Landing(lifted: false)),
      removal: .opacity.combined(with: .scale(scale: 0.94)))
  }
}

private struct Landing: ViewModifier {
  let lifted: Bool

  func body(content: Content) -> some View {
    content
      .offset(y: lifted ? -34 : 0)
      .scaleEffect(lifted ? 0.9 : 1, anchor: .bottom)
      .opacity(lifted ? 0 : 1)
  }
}
