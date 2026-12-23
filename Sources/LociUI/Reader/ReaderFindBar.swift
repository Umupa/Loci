import SwiftUI

/// Compact frosted-glass in-page search bar shared by the article reader and paper PDF reader.
/// Supports `⌘F`, `⌘G`, `⇧⌘G`, `Return`, and `Esc`.
struct ReaderFindBar: View {
  @Binding var query: String
  let matchCount: Int
  let currentIndex: Int?
  let focusTrigger: Int
  let previous: () -> Void
  let next: () -> Void
  let close: () -> Void
  @FocusState private var focused: Bool

  var body: some View {
    HStack(spacing: Spacing.xxs) {
      Image(systemName: Symbols.search)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Palette.inkMuted)
        .padding(.leading, Spacing.xs)
      TextField(text: $query) {
        Text(.loci("reader.findPrompt"))
          .foregroundStyle(Palette.inkMuted)
      }
      .textFieldStyle(.plain)
      .font(.system(size: 13))
      .foregroundStyle(Palette.ink)
      .frame(width: 170)
      .focused($focused)
      .onSubmit { next() }
      .onExitCommand { close() }
      if !query.isEmpty {
        Text(verbatim: counterText)
          .font(.system(size: 11.5).monospacedDigit())
          .foregroundStyle(matchCount == 0 ? Palette.failure : Palette.inkMuted)
          .padding(.horizontal, Spacing.xxs)
      }
      Rectangle().fill(Palette.lineStrong).frame(width: Size.hairline, height: 16).padding(.horizontal, 2)
      GlassIconButton(
        symbol: "chevron.up", title: .loci("reader.findPrevious"), enabled: matchCount > 0, action: previous)
      GlassIconButton(
        symbol: "chevron.down", title: .loci("reader.findNext"), enabled: matchCount > 0, action: next)
      GlassIconButton(symbol: Symbols.cancel, title: .loci("reader.findClose"), action: close)
    }
    .padding(Spacing.xxs)
    .solidGlass(in: RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
    .fixedSize()
    .onAppear { focused = true }
    .onChange(of: focusTrigger) { _, _ in focused = true }
  }

  private var counterText: String {
    guard matchCount > 0 else { return "0 / 0" }
    let current = (currentIndex ?? 0) + 1
    return "\(current) / \(matchCount)"
  }
}

/// Invisible keyboard shortcut triggers for in-page find (`⌘F`, `⌘G`, `⇧⌘G`).
struct ReaderFindShortcuts: View {
  let open: () -> Void
  let next: () -> Void
  let previous: () -> Void
  let active: Bool

  var body: some View {
    ZStack {
      Button(action: open) { EmptyView() }
        .keyboardShortcut("f", modifiers: .command)
      if active {
        Button(action: next) { EmptyView() }
          .keyboardShortcut("g", modifiers: .command)
        Button(action: previous) { EmptyView() }
          .keyboardShortcut("g", modifiers: [.command, .shift])
      }
    }
    .opacity(0)
    .frame(width: 0, height: 0)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

/// Case-insensitive UTF-16 range search for in-page find.
enum ReaderSearch {
  static func matches(of query: String, in text: String) -> [NSRange] {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !text.isEmpty else { return [] }
    let source = text as NSString
    var found: [NSRange] = []
    var cursor = 0
    let length = source.length
    while cursor < length {
      let range = source.range(
        of: trimmed, options: [.caseInsensitive, .diacriticInsensitive],
        range: NSRange(location: cursor, length: length - cursor))
      guard range.location != NSNotFound, range.length > 0 else { break }
      found.append(range)
      cursor = NSMaxRange(range)
    }
    return found
  }
}
