import LociModel
import SwiftUI

/// Quiet empty state for the library: either an empty collection with format and paste hints, or no matches
/// under the current search or filter with a one-click reset.
struct LibraryEmptyState: View {
  let category: LibraryCategory?
  let filtering: Bool
  let reset: () -> Void

  var body: some View {
    VStack(spacing: Spacing.s) {
      Image(systemName: symbol)
        .font(.system(size: Size.emptySymbol, weight: .light))
        .foregroundStyle(Palette.inkMuted.opacity(0.65))
        .accessibilityHidden(true)
      if filtering {
        Text(.loci("library.searchEmpty"))
          .font(.system(size: 14, weight: .medium))
          .foregroundStyle(Palette.inkMuted)
        Button(action: reset) {
          Text(.loci("library.clearFilter"))
        }
        .buttonStyle(QuietButtonStyle())
        .padding(.top, Spacing.xxs)
      } else {
        Text(.loci("library.emptyHint"))
          .font(.system(size: 13))
          .foregroundStyle(Palette.inkMuted)
        Text(.loci("library.pasteHint"))
          .font(.system(size: 11.5, weight: .medium))
          .foregroundStyle(Palette.inkMuted)
          .padding(.horizontal, 12)
          .padding(.vertical, 5)
          .background(Capsule(style: .circular).fill(Palette.fill))
          .overlay(Capsule(style: .circular).strokeBorder(Palette.line, lineWidth: Size.hairline))
          .padding(.top, Spacing.xxs)
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 96)
    .padding(.bottom, 48)
  }

  private var symbol: String {
    if filtering { return Symbols.search }
    return category.map(Symbols.category) ?? Symbols.allItems
  }
}
