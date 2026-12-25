import LociModel
import SwiftUI

/// The field that takes a link into the library, on Return or with the button that appears once it holds one. The
/// keyboard is in it as soon as it shows.
struct LinkField: View {
  let category: LibraryCategory?
  let add: (URL) -> Void
  @Environment(\.changesAllowed) private var changesAllowed
  @State private var text = ""
  @State private var invalid = false
  @FocusState private var focused: Bool

  private var leadingSymbol: String {
    category == .book ? Symbols.kind(.book) : Symbols.link
  }

  private var borderColor: Color {
    if invalid { return Palette.failure }
    if focused { return Palette.Marked.line }
    return Palette.lineStrong
  }

  private var borderWidth: CGFloat {
    invalid || focused ? 1 : Size.hairline
  }

  var body: some View {
    let prompt = Text(Self.prompt(for: category))
    let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
    HStack(spacing: Spacing.xs) {
      Image(systemName: leadingSymbol)
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Self.link(in: text) == nil ? Palette.inkMuted : Palette.ink)
        .accessibilityHidden(true)
      TextField(text: $text, prompt: prompt.foregroundStyle(Palette.inkMuted.opacity(0.75))) { prompt }
        .textFieldStyle(.plain)
        .font(Typography.body)
        .focused($focused)
        .onSubmit(submit)
        .onChange(of: text) { if invalid { invalid = false } }
      if invalid {
        Text(.loci("link.invalid"))
          .font(.system(size: 11.5, weight: .medium))
          .foregroundStyle(Palette.failure)
          .lineLimit(1)
          .fixedSize()
          .transition(.opacity)
      }
      if Self.link(in: text) != nil {
        Button(action: submit) {
          Image(systemName: Symbols.send)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Palette.Primary.label)
            .frame(width: 24, height: 24)
            .background(RoundedRectangle(cornerRadius: Radius.push, style: .continuous).fill(Palette.Primary.fill))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(.loci("library.add")))
        .transition(.scale(scale: 0.8).combined(with: .opacity))
      }
    }
    .padding(.leading, Spacing.s)
    .padding(.trailing, 6)
    .frame(height: Size.linkField)
    .background(shape.fill(Palette.surface))
    .overlay(shape.strokeBorder(borderColor, lineWidth: borderWidth))
    .animation(Motion.quick, value: focused)
    .animation(Motion.quick, value: invalid)
    .animation(Motion.quick, value: Self.link(in: text) != nil)
    .disabled(!changesAllowed)
    .onAppear { focused = true }
    .task(id: invalid) {
      guard invalid else { return }
      try? await Task.sleep(for: .seconds(2.5))
      if !Task.isCancelled { invalid = false }
    }
  }

  private func submit() {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    guard let link = Self.link(in: trimmed) else {
      invalid = true
      return
    }
    invalid = false
    text = ""
    add(link)
  }

  /// The link in what was typed or pasted: the text itself, or the one link in words shared along with it,
  /// as apps do when sharing a video.
  static func link(in text: String) -> URL? {
    Dropped.link(in: text.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  static func prompt(for category: LibraryCategory?) -> LocalizedStringResource {
    switch category {
    case .video: .loci("link.promptVideo")
    case .audio: .loci("link.promptAudio")
    case .article: .loci("link.promptArticle")
    case .book: .loci("link.promptBook")
    case nil: .loci("link.prompt")
    }
  }
}
