import SwiftUI

/// Compact search control in the library toolbar: a quiet icon button at rest that expands into a capsule
/// search field on click or ⌘F, showing the match count and clearing on Escape.
struct LibrarySearchBar: View {
  @Binding var text: String
  @Binding var open: Bool
  let matchCount: Int
  var focusRequest = 0
  @State private var hovering = false
  @FocusState private var focused: Bool

  private var expanded: Bool { open || !text.isEmpty }

  var body: some View {
    if expanded {
      HStack(spacing: Spacing.xs) {
        Image(systemName: Symbols.search)
          .font(.system(size: 13, weight: .medium))
          .foregroundStyle(text.isEmpty ? Palette.inkMuted : Palette.accent)
          .accessibilityHidden(true)
        TextField(
          text: $text,
          prompt: Text(.loci("library.searchPrompt")).foregroundStyle(Palette.inkMuted.opacity(0.75))
        ) {
          Text(.loci("library.search"))
        }
        .textFieldStyle(.plain)
        .font(.system(size: 13.5))
        .focused($focused)
        .onExitCommand { close() }
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          Text(.loci("library.searchResults \(matchCount)"))
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(Palette.inkMuted)
            .fixedSize()
        }
        Button(action: close) {
          Image(systemName: Symbols.cancel)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Palette.inkMuted)
            .frame(width: 22, height: 22)
            .background(Circle().fill(Palette.fill))
            .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .help(Text(.loci("library.clearFilter")))
        .accessibilityLabel(Text(.loci("library.clearFilter")))
      }
      .padding(.leading, 14)
      .padding(.trailing, 8)
      .frame(minWidth: 190, maxWidth: 280, minHeight: Size.linkField, maxHeight: Size.linkField)
      .background(Capsule(style: .circular).fill(Palette.surface))
      .overlay(
        Capsule(style: .circular).strokeBorder(
          focused ? Palette.accentLine : Palette.lineStrong, lineWidth: focused ? 1 : Size.hairline)
      )
      .onAppear { focused = true }
      .onChange(of: focusRequest) { focused = true }
      .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .trailing)))
    } else {
      Button {
        withAnimation(Motion.quick) { open = true }
      } label: {
        Image(systemName: Symbols.search)
          .font(.system(size: 13.5, weight: .medium))
          .foregroundStyle(Palette.inkMuted)
          .frame(width: Size.linkField, height: Size.linkField)
          .background(Capsule(style: .circular).fill(hovering ? Palette.fillStrong : Palette.surface))
          .overlay(Capsule(style: .circular).strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
          .contentShape(Capsule(style: .circular))
      }
      .buttonStyle(PressStyle())
      .onHover { hovering = $0 }
      .help(Text(.loci("library.search")))
      .accessibilityLabel(Text(.loci("library.search")))
      .animation(Motion.quick, value: hovering)
    }
  }

  private func close() {
    text = ""
    focused = false
    withAnimation(Motion.quick) { open = false }
  }
}
