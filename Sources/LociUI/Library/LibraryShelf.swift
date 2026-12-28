import LociModel
import SwiftUI

/// One row of covers above the list: what is under way, the one touched last first, then what has not been opened,
/// newest first. As many as fit one row show; it steps aside while the list is no longer than that row.
enum LibraryShelf {
  /// The shelf's items for `category`, from `items` in the order they came, newest first.
  static func picks(from items: [Item], category: LibraryCategory?, progress: Progress, limit: Int = 8) -> [Item] {
    let own = category == nil ? items : items.filter { LibraryCategory($0.kind) == category }
    let underWay =
      own
      .filter { progress.states[$0.id].map { !$0.finished && $0.position != nil } ?? false }
      .sorted {
        (progress.states[$0.id]?.updatedAt.millisecondsSince1970 ?? 0)
          > (progress.states[$1.id]?.updatedAt.millisecondsSince1970 ?? 0)
      }
    let unopened = own.filter { progress.states[$0.id] == nil }
    return Array((underWay + unopened).prefix(limit))
  }

  /// Whether a row of `columns` covers earns its place above a list of `total`.
  static func shows(picks: Int, total: Int, columns: Int) -> Bool {
    picks > 0 && total > columns
  }
}

struct LibraryShelfRow<Cards: View>: View {
  let picks: [Item]
  let total: Int
  @ViewBuilder let card: (Item, CGFloat) -> Cards
  @State private var width: CGFloat = 0

  var body: some View {
    let frames = GalleryPlacement.frames(width: width, count: picks.count, height: GalleryCard.height(at:))
    let row = frames.prefix { $0.minY == 0 }
    let shown = width > 0 && LibraryShelf.shows(picks: picks.count, total: total, columns: row.count)
    HStack(alignment: .top, spacing: GalleryPlacement.columnGap) {
      if shown {
        ForEach(Array(zip(picks, row)), id: \.0.id) { item, frame in
          card(item, frame.width)
            .frame(width: frame.width, height: frame.height, alignment: .topLeading)
            .transition(.landing)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .padding(.top, shown ? Spacing.xs : 0)
    .padding(.bottom, shown ? 30 : 0)
    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
  }
}
