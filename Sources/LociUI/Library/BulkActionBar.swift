import SwiftUI

/// Floating frosted-glass capsule shown at the bottom of the library while two or more items are selected.
struct BulkActionBar: View {
  @Environment(\.changesAllowed) private var changesAllowed
  let count: Int
  let delete: () -> Void
  let clear: () -> Void

  var body: some View {
    HStack(spacing: Spacing.s) {
      Text(.loci("library.selectedCount \(count)"))
        .font(Typography.control.weight(.semibold))
        .monospacedDigit()
        .foregroundStyle(Palette.ink)
      Rectangle()
        .fill(Palette.lineStrong)
        .frame(width: Size.hairline, height: 16)
      Button(action: delete) {
        HStack(spacing: 5) {
          Image(systemName: Symbols.delete).font(.system(size: 11.5, weight: .medium))
          Text(.loci("item.delete"))
        }
        .font(Typography.control.weight(.medium))
        .foregroundStyle(changesAllowed ? Palette.failure : Palette.inkFaint)
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(Capsule(style: .circular).fill(Palette.failure.opacity(changesAllowed ? 0.12 : 0.05)))
        .contentShape(Capsule(style: .circular))
      }
      .buttonStyle(PressStyle())
      .disabled(!changesAllowed)
      Button(action: clear) {
        Text(.loci("library.clearSelection"))
          .font(Typography.control)
          .foregroundStyle(Palette.inkMuted)
          .padding(.horizontal, 8)
          .frame(height: 26)
          .contentShape(Capsule(style: .circular))
      }
      .buttonStyle(PressStyle())
    }
    .padding(.leading, Spacing.m)
    .padding(.trailing, Spacing.s)
    .frame(height: 40)
    .glassPanel(in: Capsule(style: .circular))
  }
}
