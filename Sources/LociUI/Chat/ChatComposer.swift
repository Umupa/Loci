import SwiftUI

/// Where a question is written, at the foot of the chat: a glass field that grows with the words, an amber send
/// that appears once there is something to send, and clearing the chat at its start once there is one.
struct ChatComposer: View {
  @Binding var draft: String
  /// An answer is being written, so another question waits.
  let writing: Bool
  let canClear: Bool
  let enabled: Bool
  let send: () -> Void
  let clear: () -> Void
  @Environment(\.reducesMotion) private var reduceMotion
  @FocusState private var focused: Bool

  private var hasText: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  var body: some View {
    HStack(alignment: .bottom, spacing: 6) {
      if canClear {
        ComposerIcon(symbol: Symbols.newChat, title: .loci("chat.clear"), action: clear)
          .transition(.opacity)
      }
      TextField(text: $draft, axis: .vertical) {
        Text(.loci("chat.prompt")).foregroundStyle(Palette.inkFaint)
      }
      .textFieldStyle(.plain)
      .font(.system(size: 13.5))
      .foregroundStyle(Palette.ink)
      .lineLimit(1...6)
      .focused($focused)
      .disabled(!enabled)
      .onSubmit { if hasText, !writing { send() } }
      .padding(.leading, canClear ? 0 : 6)
      .padding(.vertical, 6)
      if hasText {
        Button(action: send) {
          Image(systemName: Symbols.send)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Palette.Primary.label)
            .frame(width: 26, height: 26)
            .background(Circle().fill(Palette.Primary.fill))
            .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .disabled(writing)
        .opacity(writing ? 0.45 : 1)
        .help(Text(.loci("chat.send")))
        .accessibilityLabel(Text(.loci("chat.send")))
        .changesData()
        .transition(.scale(scale: 0.6).combined(with: .opacity))
      }
    }
    .padding(.horizontal, 7)
    .padding(.vertical, 5)
    .frame(minHeight: 40)
    .glassPanel(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 20, style: .continuous)
        .strokeBorder(Palette.Marked.fill.opacity(focused ? 0.45 : 0), lineWidth: 1)
    )
    .animation(reduceMotion ? nil : Motion.quick, value: hasText)
    .animation(reduceMotion ? nil : Motion.quick, value: canClear)
    .animation(reduceMotion ? nil : Motion.quick, value: focused)
    .contentShape(Rectangle())
    .onTapGesture { focused = true }
  }
}

/// A small round control at the start of the composer.
private struct ComposerIcon: View {
  let symbol: String
  let title: LocalizedStringResource
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(hovering ? Palette.ink : Palette.inkMuted)
        .frame(width: 26, height: 26)
        .background(Circle().fill(hovering ? Palette.fill : .clear))
        .contentShape(Circle())
    }
    .buttonStyle(PressStyle())
    .onHover { hovering = $0 }
    .help(Text(title))
    .accessibilityLabel(Text(title))
    .changesData()
  }
}
