import LociModel
import SwiftUI

/// 「资料」: the Mac's library on its shelves, and a search over it. Typing in the search turns the list into
/// what the search found; tapping an item opens it, a hit at the words found.
struct LibraryPage: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.chromeInsets) private var insets
  @Environment(\.host) private var host
  @State private var items: Feed<[Item]>?
  @State private var shelf = LibraryShelf.all
  @State private var hits: [SearchHit]?
  @FocusState private var searching: Bool

  private var all: [Item] { items?.value ?? [] }

  var body: some View {
    @Bindable var shell = shell
    let query = shell.libraryQuery
    return ScrollView {
      LazyVStack(spacing: 0) {
        SearchField(text: $shell.libraryQuery, focused: $searching)
          .padding(.bottom, 10)
        if query.isEmpty {
          Segments(
            names: LibraryShelf.allCases.map { String(localized: $0.name) },
            chosen: Binding(
              get: { LibraryShelf.allCases.firstIndex(of: shelf) ?? 0 },
              set: { shelf = LibraryShelf.allCases[$0] })
          )
          .padding(.bottom, 6)
          ForEach(shelf.shown(all), id: \.id) { item in
            LibraryRow(item: item) { Opening(item).map(shell.open) }
          }
        } else {
          let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
          ForEach(Array((hits ?? []).enumerated()), id: \.offset) { _, hit in
            if let opening = Opening(hit, in: byID) {
              SearchHitRow(hit: hit, item: opening.item) { shell.open(opening) }
            }
          }
        }
      }
    }
    .pageMargins(insets)
    .scrollDismissesKeyboard(.interactively)
    .subscribing(AllItems(), into: $items)
    .task(id: query) { await find(query) }
    .onChange(of: shell.searchRequest) { searching = true }
  }

  /// Asks the Mac once typing pauses.
  private func find(_ query: String) async {
    let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !words.isEmpty else {
      hits = nil
      return
    }
    try? await Task.sleep(for: .milliseconds(300))
    guard !Task.isCancelled else { return }
    hits = try? await host.run(Search(text: words))
  }
}

/// The glass field the library is searched from.
private struct SearchField: View {
  @Binding var text: String
  var focused: FocusState<Bool>.Binding

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium)).foregroundStyle(Ink.inkMuted)
      TextField(text: $text) { Text(.mobile("library.search")) }
        .font(Typeface.body)
        .foregroundStyle(Ink.ink)
        .focused(focused)
        .submitLabel(.search)
      if !text.isEmpty {
        Button {
          text = ""
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(Ink.inkFaint)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(.mobile("library.clear")))
      }
    }
    .padding(.horizontal, 16)
    .frame(height: 48)
    .lociGlass(in: .capsule)
  }
}

/// A place a search found: the item's title, and the words around the match with the field it was in.
private struct SearchHitRow: View {
  let hit: SearchHit
  let item: Item
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      HStack(alignment: .top, spacing: 14) {
        ItemFace(item: item, size: CGSize(width: 40, height: 48))
        VStack(alignment: .leading, spacing: 4) {
          Text(verbatim: item.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.ink).lineLimit(1)
          HStack(alignment: .top, spacing: 6) {
            if hit.field == .note { QuoteMark() }
            Text(verbatim: hit.snippet).font(Typeface.small).foregroundStyle(Ink.inkMuted).lineLimit(3)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.vertical, 12)
      .shelfRow(divided: 40 + 14)
    }
    .buttonStyle(RowPressStyle())
    .pointerLift()
  }
}

/// The amber closing quote mark that opens a matched highlight snippet.
private struct QuoteMark: View {
  var body: some View {
    Text(verbatim: "\u{201D}").font(.system(size: 22, weight: .bold, design: .serif)).foregroundStyle(Ink.accent)
      .frame(height: 14, alignment: .top)
  }
}
