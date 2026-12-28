import LociModel
import SwiftUI

enum LibraryPresentation: String, CaseIterable {
  case gallery, list

  static let key = "libraryPresentation"

  var name: LocalizedStringResource {
    switch self {
    case .gallery: .loci("library.gallery")
    case .list: .loci("library.list")
    }
  }

  var symbol: String {
    switch self {
    case .gallery: "square.grid.2x2"
    case .list: "list.bullet"
    }
  }
}

struct LibraryEntries: View {
  let items: [Item]
  var itemsByID: [EntityID: Item]?
  let jobs: [EntityID: Job]
  let progress: Progress
  let chosen: Set<EntityID>
  let renaming: EntityID?
  let click: (EntityID) -> Void
  let actions: CardActions
  let menu: (Item) -> ItemMenu
  var menuWithSpace: ((Item, ItemSpace?) -> ItemMenu)?
  let renamed: (Item, String?) -> Void
  var presentation: LibraryPresentation = .gallery
  var snippets: [EntityID: String] = [:]
  var sort: LibrarySort?
  var ascending = false
  var onSort: ((LibrarySort) -> Void)?
  var shelf: [Item] = []

  var body: some View {
    switch presentation {
    case .gallery:
      let lookup = itemsByID ?? Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      let showsKind = Self.mixesKinds(items)
      LibraryGallery(
        tiles: items.map { GalleryPlacement.Tile(id: $0.id) }
      ) { id, width in
        if let item = lookup[id] {
          let job = jobs[id]
          let selected = chosen.contains(id)
          let isRenaming = renaming == id
          EntryHost(
            item: item, selected: selected, quiet: !CardState(job).isBusy,
            click: { click(id) }, menu: menu, menuWithSpace: menuWithSpace
          ) {
            GalleryCardSlot(
              item: item, job: job, share: progress.share(of: item), chosen: selected,
              isRenaming: isRenaming, coverWidth: width, snippet: snippets[id], showsKind: showsKind,
              actions: actions, renamed: isRenaming ? { renamed(item, $0) } : nil
            )
            .equatable()
          }
        }
      }
    case .list:
      LibraryShelfRow(picks: shelf, total: items.count) { item, width in
        let job = jobs[item.id]
        let selected = chosen.contains(item.id)
        EntryHost(
          item: item, selected: selected, quiet: !CardState(job).isBusy,
          click: { click(item.id) }, menu: menu, menuWithSpace: menuWithSpace
        ) {
          GalleryCardSlot(
            item: item, job: job, share: progress.share(of: item), chosen: selected,
            isRenaming: false, coverWidth: width, snippet: nil, showsKind: Self.mixesKinds(shelf),
            actions: actions, renamed: nil
          )
          .equatable()
        }
      }
      LibraryList(sort: sort, ascending: ascending, onSort: onSort) {
        ForEach(items, id: \.id) { item in
          let job = jobs[item.id]
          let selected = chosen.contains(item.id)
          let isRenaming = renaming == item.id
          EntryHost(
            item: item, selected: selected, quiet: !CardState(job).isBusy,
            click: { click(item.id) }, menu: menu, menuWithSpace: menuWithSpace
          ) {
            LibraryRowSlot(
              item: item, reading: progress.states[item.id], job: job, chosen: selected,
              isRenaming: isRenaming, snippet: snippets[item.id],
              actions: actions, renamed: isRenaming ? { renamed(item, $0) } : nil
            )
            .equatable()
          }
        }
      }
    }
  }

  /// Whether `items` hold more than one kind, so each card's byline needs its kind to tell them apart.
  static func mixesKinds(_ items: [Item]) -> Bool {
    guard let first = items.first.map({ ItemKind($0.kind) }) else { return false }
    return items.contains { ItemKind($0.kind) != first }
  }
}

/// Wraps one gallery card so a progress tick on a different item skips re-evaluating this card.
private struct GalleryCardSlot: View, Equatable {
  let item: Item
  let job: Job?
  let share: Double?
  let chosen: Bool
  let isRenaming: Bool
  let coverWidth: CGFloat
  let snippet: String?
  let showsKind: Bool
  let actions: CardActions
  let renamed: ((String?) -> Void)?

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.item == rhs.item
      && lhs.showsKind == rhs.showsKind
      && lhs.job == rhs.job
      && lhs.share == rhs.share
      && lhs.chosen == rhs.chosen
      && lhs.isRenaming == rhs.isRenaming
      && lhs.coverWidth == rhs.coverWidth
      && lhs.snippet == rhs.snippet
  }

  var body: some View {
    GalleryCard(
      item: item, job: job, share: share, chosen: chosen, actions: actions,
      coverWidth: coverWidth, renamed: renamed, snippet: snippet, showsKind: showsKind)
  }
}

/// Wraps one list row so a progress tick on a different item skips re-evaluating this row.
private struct LibraryRowSlot: View, Equatable {
  let item: Item
  let reading: ReadingState?
  let job: Job?
  let chosen: Bool
  let isRenaming: Bool
  let snippet: String?
  let actions: CardActions
  let renamed: ((String?) -> Void)?

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.item == rhs.item
      && lhs.reading == rhs.reading
      && lhs.job == rhs.job
      && lhs.chosen == rhs.chosen
      && lhs.isRenaming == rhs.isRenaming
      && lhs.snippet == rhs.snippet
  }

  var body: some View {
    LibraryRow(
      item: item, reading: reading, chosen: chosen, renamed: renamed,
      job: job, actions: actions, snippet: snippet)
  }
}

/// Button, context menu and lazy single-item media space lookup for one entry in gallery or list.
private struct EntryHost<Label: View>: View {
  @Environment(\.host) private var host
  @Environment(\.standIns) private var standIns
  let item: Item
  let selected: Bool
  let quiet: Bool
  let click: () -> Void
  let menu: (Item) -> ItemMenu
  let menuWithSpace: ((Item, ItemSpace?) -> ItemMenu)?
  @ViewBuilder let label: () -> Label
  @State private var space: ItemSpace?
  @State private var probed = false

  private var isLinkMedia: Bool {
    guard item.source != nil else { return false }
    switch item.kind {
    case .video, .audio: return true
    case .article, .paper, .repository, .book: return false
    }
  }

  private var isAudio: Bool {
    if case .audio = item.kind { true } else { false }
  }

  var body: some View {
    Button(action: click) {
      label()
    }
    .buttonStyle(PressStyle())
    .accessibilityAddTraits(selected ? .isSelected : [])
    .contextMenu {
      if let menuWithSpace {
        menuWithSpace(item, quiet ? space : nil).changesData()
      } else {
        menu(item).changesData()
      }
    }
    .onHover { hovering in
      guard hovering, !probed, quiet, isLinkMedia, menuWithSpace != nil, standIns == nil else { return }
      probed = true
      Task { await probeSpace() }
    }
    .onChange(of: quiet) { _, isQuiet in
      if isQuiet { probed = false }
    }
  }

  private func probeSpace() async {
    let bytes: Int64? = try? await host.run(ReadMediaFileInfo(item: item.id)).byteCount
    if !Task.isCancelled {
      space = ItemSpace(item: item.id, isAudio: isAudio, bytes: bytes, fromLink: true)
    }
  }
}
