import LociModel
import SwiftUI

/// The field at the top of each library page. A link pasted or typed in adds on Return; the button beside it
/// chooses files on this Mac. The link icon turns amber once the field holds a link.
struct LinkField: View {
  let category: LibraryCategory?
  let add: (URL) -> Void
  let chooseFiles: () -> Void
  /// Puts the keyboard in the field each time it changes.
  var focusRequest = 0
  /// Uses an icon-only local-file button when the bar is narrow.
  var compact = false
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.followCardLink) private var followCardLink
  @State private var text = ""
  @State private var hoveringFiles = false
  @State private var invalid = false
  @FocusState private var focused: Bool

  private var leadingSymbol: String {
    category == .book ? Symbols.kind(.book) : Symbols.link
  }

  private var borderColor: Color {
    if invalid { return Palette.failure }
    if followCardLink != nil { return Palette.accent }
    if focused { return Palette.accentLine }
    return Palette.lineStrong
  }

  private var borderWidth: CGFloat {
    invalid || followCardLink != nil || focused ? 1 : Size.hairline
  }

  var body: some View {
    let prompt = Text(Self.prompt(for: category))
    HStack(spacing: Spacing.s) {
      Image(systemName: leadingSymbol)
        .font(.system(size: 14, weight: .medium))
        .foregroundStyle(Self.link(in: text) == nil && followCardLink == nil ? Palette.inkMuted : Palette.accent)
        .accessibilityHidden(true)
      TextField(text: $text, prompt: prompt.foregroundStyle(Palette.inkMuted.opacity(0.75))) { prompt }
        .textFieldStyle(.plain)
        .font(.system(size: 14))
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
      Button(action: chooseFiles) {
        HStack(spacing: 6) {
          Image(systemName: Symbols.folder).font(.system(size: 12, weight: .medium))
          if !compact {
            Text(.loci("link.files")).lineLimit(1).fixedSize()
          }
        }
        .font(Typography.control)
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, compact ? 10 : 12)
        .frame(height: Size.linkField - 12)
        .background(Capsule(style: .circular).fill(hoveringFiles ? Palette.fillStrong : Palette.fill))
        .overlay(Capsule(style: .circular).strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
        .contentShape(Capsule(style: .circular))
      }
      .buttonStyle(PressStyle())
      .help(Text(.loci("link.files")))
      .accessibilityLabel(Text(.loci("link.files")))
      .onHover { hoveringFiles = $0 }
    }
    .padding(.leading, 18)
    .padding(.trailing, 6)
    .frame(height: Size.linkField)
    .background(Capsule(style: .circular).fill(Palette.surface))
    .overlay(Capsule(style: .circular).strokeBorder(borderColor, lineWidth: borderWidth))
    .animation(Motion.quick, value: followCardLink)
    .animation(Motion.quick, value: focused)
    .animation(Motion.quick, value: invalid)
    .animation(Motion.quick, value: hoveringFiles)
    .flightMark(.linkField)
    .disabled(!changesAllowed)
    .onChange(of: focusRequest) { focused = true }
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
