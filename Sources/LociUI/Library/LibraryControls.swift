import Foundation
import LociModel
import SwiftUI

/// Filters the library by how far the reader has got in each item.
enum LibraryFilter: String, CaseIterable, Equatable {
  case all, unread, reading, finished

  var name: LocalizedStringResource {
    switch self {
    case .all: .loci("library.filterAll")
    case .unread: .loci("library.filterUnread")
    case .reading: .loci("library.filterReading")
    case .finished: .loci("library.filterFinished")
    }
  }

  func matches(_ item: Item, state: ReadingState?) -> Bool {
    switch self {
    case .all: true
    case .unread: state == nil || (!state!.finished && state!.position == nil)
    case .reading: state != nil && !state!.finished && state!.position != nil
    case .finished: state?.finished == true
    }
  }
}

/// How items in the library are ordered.
enum LibrarySort: String, CaseIterable, Equatable {
  case added, recent, title

  var name: LocalizedStringResource {
    switch self {
    case .added: .loci("library.sortAdded")
    case .recent: .loci("library.sortRecent")
    case .title: .loci("library.sortTitle")
    }
  }

  /// Whether ascending order is the natural default for this sort key.
  var defaultAscending: Bool {
    self == .title
  }
}

/// Pure query, filter, sort and search-hit merging for the library.
enum LibraryQuery {
  /// Filters and orders `items` for `category`, reading `filter`, `sort`, optional `searchText` and server `hits`.
  static func resolve(
    items: [Item], category: LibraryCategory?, progress: Progress,
    filter: LibraryFilter, sort: LibrarySort, ascending: Bool,
    searchText: String, hits: [SearchHit]
  ) -> (items: [Item], snippets: [EntityID: String]) {
    let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    var base = category == nil ? items : items.filter { LibraryCategory($0.kind) == category }
    if filter != .all {
      base = base.filter { filter.matches($0, state: progress.states[$0.id]) }
    }

    var snippets: [EntityID: String] = [:]
    if !trimmed.isEmpty {
      var rankByID: [EntityID: Int] = [:]
      for (index, hit) in hits.enumerated() {
        let itemID: EntityID =
          switch hit.target {
          case .item(let id): id
          case .note(_, let ref): ref.item
          }
        if rankByID[itemID] == nil { rankByID[itemID] = index }
        if hit.field != .title, snippets[itemID] == nil, !hit.snippet.isEmpty {
          snippets[itemID] = hit.snippet
        }
      }
      let needle = trimmed.lowercased()
      base = base.filter { item in
        if rankByID[item.id] != nil { return true }
        if item.title.lowercased().contains(needle) { return true }
        if item.sourceName?.lowercased().contains(needle) == true { return true }
        if item.authors.contains(where: { $0.lowercased().contains(needle) }) { return true }
        return false
      }
      if sort == .added && !ascending {
        base.sort { lhs, rhs in
          let lRank = rankByID[lhs.id] ?? Int.max
          let rRank = rankByID[rhs.id] ?? Int.max
          if lRank != rRank { return lRank < rRank }
          return lhs.id.createdAt > rhs.id.createdAt
        }
        return (base, snippets)
      }
    }

    let ordered = order(base, category: category, progress: progress, sort: sort, ascending: ascending)
    return (ordered, snippets)
  }

  private static func order(
    _ items: [Item], category: LibraryCategory?, progress: Progress,
    sort: LibrarySort, ascending: Bool
  ) -> [Item] {
    switch sort {
    case .added:
      if !ascending, category == .book {
        return progress.ordered(items, by: .book)
      }
      return ascending ? items.reversed() : items
    case .recent:
      return items.sorted { lhs, rhs in
        let lTime = progress.states[lhs.id]?.updatedAt.millisecondsSince1970 ?? -1
        let rTime = progress.states[rhs.id]?.updatedAt.millisecondsSince1970 ?? -1
        if lTime != rTime { return ascending ? lTime < rTime : lTime > rTime }
        return lhs.id.createdAt > rhs.id.createdAt
      }
    case .title:
      return items.sorted { lhs, rhs in
        let comparison = lhs.title.localizedStandardCompare(rhs.title)
        if comparison == .orderedSame { return lhs.id.createdAt > rhs.id.createdAt }
        return ascending ? comparison == .orderedAscending : comparison == .orderedDescending
      }
    }
  }
}

/// Icon-only capsule switcher sized to harmonize with `LinkField` in the library toolbar.
struct PresentationPicker: View {
  @Binding var selection: LibraryPresentation
  @Namespace private var thumb

  var body: some View {
    HStack(spacing: 2) {
      ForEach(LibraryPresentation.allCases, id: \.self) { option in
        let chosen = option == selection
        Button {
          withAnimation(Motion.quick) { selection = option }
        } label: {
          Image(systemName: option.symbol)
            .font(.system(size: 13, weight: chosen ? .semibold : .regular))
            .foregroundStyle(chosen ? Palette.ink : Palette.inkMuted)
            .frame(width: 34, height: Size.linkField - 8)
            .background {
              if chosen {
                Capsule(style: .circular)
                  .fill(Palette.surface)
                  .overlay(Capsule(style: .circular).strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
                  .matchedGeometryEffect(id: "presentation", in: thumb)
              }
            }
            .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(.plain)
        .help(Text(option.name))
        .accessibilityLabel(Text(option.name))
        .accessibilityAddTraits(chosen ? .isSelected : [])
      }
    }
    .padding(3)
    .frame(height: Size.linkField)
    .background(Capsule(style: .circular).fill(Palette.fillStrong))
    .overlay(Capsule(style: .circular).strokeBorder(Palette.line, lineWidth: Size.hairline))
  }
}

/// Compact capsule menus for reading-status filtering and sorting in the library toolbar.
struct LibraryFilterSortControls: View {
  @Binding var filter: LibraryFilter
  @Binding var sort: LibrarySort
  @Binding var ascending: Bool
  var compact = false

  var body: some View {
    HStack(spacing: Spacing.xs) {
      Menu {
        ForEach(LibraryFilter.allCases, id: \.self) { option in
          Button {
            filter = option
          } label: {
            if filter == option {
              Label {
                Text(option.name)
              } icon: {
                Image(systemName: Symbols.done)
              }
            } else {
              Text(option.name)
            }
          }
        }
      } label: {
        ControlPill(
          symbol: "line.3.horizontal.decrease",
          title: filter == .all ? .loci("library.filter") : filter.name,
          active: filter != .all,
          iconOnly: compact)
      }
      .menuStyle(.button)
      .buttonStyle(.plain)
      .menuIndicator(.hidden)
      .help(Text(.loci("library.filter")))

      Menu {
        ForEach(LibrarySort.allCases, id: \.self) { option in
          Button {
            if sort == option {
              ascending.toggle()
            } else {
              sort = option
              ascending = option.defaultAscending
            }
          } label: {
            if sort == option {
              Label {
                Text(option.name)
              } icon: {
                Image(systemName: ascending ? "chevron.up" : "chevron.down")
              }
            } else {
              Text(option.name)
            }
          }
        }
      } label: {
        ControlPill(
          symbol: "arrow.up.arrow.down",
          title: sort.name,
          active: sort != .added || ascending,
          iconOnly: compact)
      }
      .menuStyle(.button)
      .buttonStyle(.plain)
      .menuIndicator(.hidden)
      .help(Text(.loci("library.sort")))
    }
  }
}

/// A quiet rounded capsule trigger that matches the height and surface of the library bar.
struct ControlPill: View {
  let symbol: String
  let title: LocalizedStringResource
  var active = false
  var iconOnly = false
  @State private var hovering = false

  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: symbol)
        .font(.system(size: 12, weight: .medium))
      if !iconOnly {
        Text(title)
          .font(Typography.control)
          .lineLimit(1)
      }
    }
    .foregroundStyle(active ? Palette.accentInk : Palette.inkMuted)
    .padding(.horizontal, iconOnly ? 12 : 12)
    .frame(height: Size.linkField)
    .background(
      Capsule(style: .circular).fill(active ? Palette.tint : hovering ? Palette.fillStrong : Palette.surface)
    )
    .overlay(
      Capsule(style: .circular).strokeBorder(
        active ? Palette.accentLine : Palette.lineStrong, lineWidth: Size.hairline)
    )
    .contentShape(Capsule(style: .circular))
    .onHover { hovering = $0 }
    .animation(Motion.quick, value: hovering)
  }
}

/// Cached dictionaries and filtered/sorted ordering for `LibraryScreen`, avoiding per-body rebuilds.
struct LibraryIndex {
  var items: [Item] = []
  var itemIDs: [EntityID] = []
  var itemsByID: [EntityID: Item] = [:]
  var allItemsByID: [EntityID: Item] = [:]
  var jobsByItem: [EntityID: Job] = [:]
  var progress = Progress()
  var snippets: [EntityID: String] = [:]

  mutating func rebuild(
    allItems: [Item], jobs: [Job], states: [EntityID: ReadingState],
    category: LibraryCategory?, filter: LibraryFilter, sort: LibrarySort, ascending: Bool,
    searchText: String, hits: [SearchHit]
  ) {
    progress = Progress(states: states)
    allItemsByID = Dictionary(allItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    updateJobs(jobs)
    let resolved = LibraryQuery.resolve(
      items: allItems, category: category, progress: progress,
      filter: filter, sort: sort, ascending: ascending,
      searchText: searchText, hits: hits)
    items = resolved.items
    itemIDs = resolved.items.map(\.id)
    itemsByID = Dictionary(resolved.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    snippets = resolved.snippets
  }

  mutating func updateJobs(_ jobs: [Job]) {
    jobsByItem = Dictionary(jobs.map { ($0.item, $0) }, uniquingKeysWith: { _, latest in latest })
  }
}
