import LociModel
import SwiftUI

/// The top bar of a library page: what page it is, how far the reader has got as chips, then search, a menu for the
/// order and the view, and the one amber button, which takes something in. It stays while the list scrolls. A narrow
/// page folds the chips into the menu, then the search into its button.
struct LibraryBar: View {
  let title: Text
  let category: LibraryCategory?
  @Binding var filter: LibraryFilter
  @Binding var sort: LibrarySort
  @Binding var ascending: Bool
  @Binding var presentation: LibraryPresentation
  @Binding var searchText: String
  @Binding var searchOpen: Bool
  let matchCount: Int
  let searchFocus: Int
  @Binding var adding: Bool
  let add: (URL) -> Void
  let chooseFiles: () -> Void
  @Environment(\.topBarLeading) private var leading
  @State private var width: CGFloat = 900

  private var room: CGFloat { width - leading }
  private var chipsFit: Bool { room >= 640 }
  private var searchFits: Bool { room >= 460 }

  var body: some View {
    HStack(spacing: Spacing.xs) {
      title
        .font(Typography.pageTitle)
        .foregroundStyle(Palette.ink)
        .lineLimit(1)
        .fixedSize()
        .padding(.trailing, Spacing.xs)
      if chipsFit {
        HStack(spacing: 2) {
          ForEach(LibraryFilter.allCases, id: \.self) { each in
            FilterChip(title: each.name, chosen: filter == each) { filter = each }
          }
        }
      }
      Spacer(minLength: 0)
      LibrarySearchField(
        text: $searchText, open: $searchOpen, matchCount: matchCount, focusRequest: searchFocus, fits: searchFits)
      arrangeMenu
      AddButton(category: category, open: $adding, add: add, chooseFiles: chooseFiles)
    }
    .padding(.leading, leading + (leading > 0 ? Spacing.xs : Size.pageMargin))
    .padding(.trailing, Spacing.s)
    .padding(.top, Size.topBarTop)
    .frame(height: Size.pageBar, alignment: .top)
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
  }

  private var arrangeMenu: some View {
    Menu {
      Picker(selection: $presentation) {
        ForEach(LibraryPresentation.allCases, id: \.self) { each in
          Label {
            Text(each.name)
          } icon: {
            Image(systemName: each.symbol)
          }
          .tag(each)
        }
      } label: {
        EmptyView()
      }
      .pickerStyle(.inline)
      Divider()
      ForEach(LibrarySort.allCases, id: \.self) { each in
        Button {
          if sort == each {
            ascending.toggle()
          } else {
            sort = each
            ascending = each.defaultAscending
          }
        } label: {
          if sort == each {
            Label {
              Text(each.name)
            } icon: {
              Image(systemName: ascending ? "chevron.up" : "chevron.down")
            }
          } else {
            Text(each.name)
          }
        }
      }
      if !chipsFit {
        Divider()
        Picker(selection: $filter) {
          ForEach(LibraryFilter.allCases, id: \.self) { Text($0.name).tag($0) }
        } label: {
          EmptyView()
        }
        .pickerStyle(.inline)
      }
    } label: {
      BarFace(on: !chipsFit && filter != .all) {
        Image(systemName: presentation.symbol)
      }
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .help(Text(.loci("library.sort")))
    .accessibilityLabel(Text(.loci("library.sort")))
  }
}

/// Searches the library as it is typed in. Where there is no room it is a button until it is wanted.
private struct LibrarySearchField: View {
  @Binding var text: String
  @Binding var open: Bool
  let matchCount: Int
  let focusRequest: Int
  let fits: Bool
  @FocusState private var focused: Bool

  var body: some View {
    Group {
      if fits || open || !text.isEmpty {
        field
      } else {
        BarButton(symbol: Symbols.search, title: .loci("library.search")) {
          open = true
          focused = true
        }
      }
    }
    .onChange(of: focusRequest) {
      open = true
      focused = true
    }
    .onChange(of: focused) { _, focused in
      if !focused, text.isEmpty { open = false }
    }
  }

  private var field: some View {
    let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
    return HStack(spacing: 6) {
      Image(systemName: Symbols.search)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Palette.inkMuted)
        .accessibilityHidden(true)
      TextField(text: $text, prompt: Text(.loci("library.search")).foregroundStyle(Palette.inkMuted.opacity(0.8))) {
        Text(.loci("library.search"))
      }
      .textFieldStyle(.plain)
      .font(Typography.body)
      .focused($focused)
      .onExitCommand(perform: clear)
      if !text.isEmpty {
        Text(verbatim: "\(matchCount)").font(Typography.figures).foregroundStyle(Palette.inkMuted)
        Button(action: clear) {
          Image(systemName: Symbols.cancel)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(Palette.inkMuted)
            .frame(width: 16, height: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(.loci("library.clearFilter")))
      }
    }
    .padding(.horizontal, 9)
    .frame(maxWidth: Size.librarySearch)
    .frame(height: Size.barControl)
    .background(shape.fill(Palette.surface))
    .overlay(
      shape.strokeBorder(focused ? Palette.Marked.line : Palette.lineStrong, lineWidth: focused ? 1 : Size.hairline))
  }

  private func clear() {
    text = ""
    focused = false
    open = false
  }
}

/// Takes something into the library: a link pasted into the card it opens, a file on this Mac, or something found
/// in the browser. A link pasted with ⌘V or anything dropped on the page needs no button.
private struct AddButton: View {
  let category: LibraryCategory?
  @Binding var open: Bool
  let add: (URL) -> Void
  let chooseFiles: () -> Void
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.openPlace) private var openPlace
  @State private var hovering = false

  var body: some View {
    Button {
      open.toggle()
    } label: {
      Image(systemName: Symbols.add)
        .font(.system(size: 13, weight: .bold))
        .foregroundStyle(Palette.Primary.label)
        .frame(width: Size.barControl, height: Size.barControl)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(Palette.Primary.fill))
        .brightness(hovering ? 0.04 : 0)
        .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
    .onHover { hovering = $0 }
    .disabled(!changesAllowed)
    .flightMark(.linkField)
    .help(Text(.loci("library.add")))
    .accessibilityLabel(Text(.loci("library.add")))
    .popover(isPresented: $open, arrowEdge: .bottom) {
      AddCard(
        category: category,
        add: {
          open = false
          add($0)
        },
        chooseFiles: {
          open = false
          chooseFiles()
        },
        browse: {
          open = false
          openPlace(.browser)
        })
    }
  }
}

/// The card under the add button.
struct AddCard: View {
  let category: LibraryCategory?
  let add: (URL) -> Void
  let chooseFiles: () -> Void
  let browse: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      LinkField(category: category, add: add)
      VStack(spacing: 0) {
        AddRow(symbol: Symbols.folder, title: .loci("link.files"), action: chooseFiles)
        AddRow(symbol: Symbols.browser, title: .loci("sidebar.browser"), action: browse)
      }
    }
    .padding(Spacing.s)
    .frame(width: Size.addCard)
  }
}

private struct AddRow: View {
  let symbol: String
  let title: LocalizedStringResource
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: symbol)
          .font(.system(size: 13, weight: .medium))
          .foregroundStyle(Palette.inkMuted)
          .frame(width: 18)
        Text(title).font(Typography.bodyEmphasis).foregroundStyle(Palette.ink)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 10)
      .frame(height: 32)
      .background(
        RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(hovering ? Palette.fill : .clear)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
  }
}
