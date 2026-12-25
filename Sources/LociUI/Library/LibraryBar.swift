import LociModel
import SwiftUI

/// The top bar of a library page: what page it is, the link field in the middle of the page, a menu for what is
/// shown and in what order, and a button for files on this Mac. It stays while the list scrolls.
struct LibraryBar: View {
  let title: Text
  let category: LibraryCategory?
  @Binding var filter: LibraryFilter
  @Binding var sort: LibrarySort
  @Binding var ascending: Bool
  @Binding var presentation: LibraryPresentation
  @Binding var text: String
  let matchCount: Int
  let focusRequest: Int
  let add: (URL) -> Void
  let chooseFiles: () -> Void
  @Environment(\.topBarLeading) private var leading
  @Environment(\.changesAllowed) private var changesAllowed

  private var leadingInset: CGFloat { leading + (leading > 0 ? Spacing.xs : Size.pageMargin) }

  var body: some View {
    CenteredBar(spacing: Spacing.m, leadingInset: leadingInset, trailingInset: Spacing.s) {
      title
        .font(Typography.pageTitle)
        .foregroundStyle(Palette.ink)
        .lineLimit(1)
        .fixedSize()
      LinkField(category: category, text: $text, matchCount: matchCount, focusRequest: focusRequest, add: add)
      HStack(spacing: Spacing.xxs) {
        LibraryArrangeMenu(filter: $filter, sort: $sort, ascending: $ascending, presentation: $presentation)
        BarButton(symbol: Symbols.add, title: .loci("library.addFiles"), action: chooseFiles)
          .disabled(!changesAllowed)
      }
      .fixedSize()
    }
    .padding(.top, Size.topBarTop)
    .frame(height: Size.pageBar, alignment: .top)
  }
}

/// What the library shows and in what order: the gallery or the list, the order, and how far the reader has got.
/// While only part of the library is shown, a dot on the button says so.
struct LibraryArrangeMenu: View {
  @Binding var filter: LibraryFilter
  @Binding var sort: LibrarySort
  @Binding var ascending: Bool
  @Binding var presentation: LibraryPresentation

  var body: some View {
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
          choose(each)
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
      Divider()
      Picker(selection: $filter) {
        ForEach(LibraryFilter.allCases, id: \.self) { Text($0.name).tag($0) }
      } label: {
        EmptyView()
      }
      .pickerStyle(.inline)
    } label: {
      BarFace {
        Image(systemName: presentation.symbol)
      }
      .overlay(alignment: .topTrailing) {
        if filter != .all {
          Circle()
            .fill(Palette.Marked.fill)
            .frame(width: Size.dot, height: Size.dot)
            .offset(x: -4, y: 4)
            .transition(.scale.combined(with: .opacity))
        }
      }
      .animation(Motion.quick, value: filter)
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .help(Text(.loci("library.arrange")))
    .accessibilityLabel(Text(.loci("library.arrange")))
    .accessibilityValue(Text(filter.name))
  }

  private func choose(_ each: LibrarySort) {
    if sort == each {
      ascending.toggle()
    } else {
      sort = each
      ascending = each.defaultAscending
    }
  }
}

/// A top bar in three parts: the first at the leading edge, the last at the trailing edge, and the middle centered
/// on the whole bar, as wide as a share of it. When the sides leave too little room it slides over and narrows.
struct CenteredBar: Layout {
  var spacing: CGFloat
  var leadingInset: CGFloat
  var trailingInset: CGFloat

  /// How wide the middle part is for a bar `width` wide, before the sides take their room.
  static func middleWidth(in width: CGFloat) -> CGFloat {
    min(max(width * 0.42, Size.libraryFieldNarrowest), Size.libraryFieldWidest)
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    CGSize(width: proposal.width ?? Size.libraryFieldWidest * 2, height: Size.barControl)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard subviews.count == 3 else { return }
    let first = subviews[0].sizeThatFits(.unspecified)
    let last = subviews[2].sizeThatFits(.unspecified)
    let start = bounds.minX + leadingInset + first.width + spacing
    let end = bounds.maxX - trailingInset - last.width - spacing
    let width = max(0, min(Self.middleWidth(in: bounds.width), end - start))
    let x = min(max(bounds.midX - width / 2, start), end - width)
    subviews[0].place(
      at: CGPoint(x: bounds.minX + leadingInset, y: bounds.midY), anchor: .leading, proposal: .unspecified)
    subviews[1].place(
      at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: width, height: nil))
    subviews[2].place(
      at: CGPoint(x: bounds.maxX - trailingInset, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
  }
}
