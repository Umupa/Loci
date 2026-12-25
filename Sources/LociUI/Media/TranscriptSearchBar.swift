import LociModel
import LociReaderKit
import SwiftUI

/// Tracks `player.time` in an isolated leaf so parent views only rebuild when the playing sentence index changes.
struct PlayingSentenceTracker: View {
  let segments: [Transcript.Segment]
  let player: Player
  @Binding var playing: Int?

  var body: some View {
    let current = TranscriptFollow.playing(in: segments, at: player.time)
    Color.clear
      .frame(width: 0, height: 0)
      .allowsHitTesting(false)
      .onChange(of: current, initial: true) { _, next in
        if playing != next { playing = next }
      }
  }
}

/// Finds sentence indices matching a search query in a transcript, across both original and translated text.
enum TranscriptSearch {
  static func matches(in transcript: ReadableTranscript, query: String) -> [Int] {
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !needle.isEmpty else { return [] }
    var found: [Int] = []
    for index in transcript.segments.indices {
      if transcript.segments[index].text.localizedStandardContains(needle)
        || (transcript.translated(index)?.localizedStandardContains(needle) == true)
      {
        found.append(index)
      }
    }
    return found
  }

  /// Builds attributed text with case-insensitive query hits tinted in amber.
  static func highlighted(_ text: String, query: String) -> AttributedString {
    var result = AttributedString(text)
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !needle.isEmpty else { return result }
    var searchStart = text.startIndex
    while searchStart < text.endIndex,
      let range = text.range(
        of: needle, options: [.caseInsensitive, .diacriticInsensitive], range: searchStart..<text.endIndex)
    {
      if let attrRange = Range(range, in: result) {
        result[attrRange].backgroundColor = Palette.Marked.fill.opacity(0.32)
        result[attrRange].foregroundColor = Palette.ink
      }
      searchStart = range.upperBound
    }
    return result
  }
}

/// Compact floating glass search bar for instant in-transcript search (`⌘F`).
struct TranscriptSearchBar: View {
  @Binding var query: String
  let matchCount: Int
  let currentMatch: Int
  let previous: () -> Void
  let next: () -> Void
  let close: () -> Void
  @FocusState private var focused: Bool

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: Symbols.search)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Palette.inkMuted)
      TextField(text: $query) {
        Text(.loci("transcript.searchPlaceholder"))
      }
      .textFieldStyle(.plain)
      .font(.system(size: 13))
      .foregroundStyle(Palette.ink)
      .focused($focused)
      .onSubmit {
        if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { previous() } else { next() }
      }
      .onExitCommand(perform: close)
      if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        Text(verbatim: matchCount > 0 ? "\(currentMatch + 1) / \(matchCount)" : "0 / 0")
          .font(.system(size: 11.5, weight: .medium))
          .monospacedDigit()
          .foregroundStyle(matchCount > 0 ? Palette.inkMuted : Palette.failure)
          .fixedSize()
      }
      HStack(spacing: 2) {
        SearchStepButton(
          symbol: "chevron.up", title: .loci("transcript.searchPrevious"), enabled: matchCount > 0, action: previous)
        SearchStepButton(
          symbol: "chevron.down", title: .loci("transcript.searchNext"), enabled: matchCount > 0, action: next)
        SearchStepButton(symbol: Symbols.cancel, title: .loci("transcript.searchClose"), enabled: true, action: close)
      }
    }
    .padding(.leading, 10)
    .padding(.trailing, 6)
    .frame(height: 34)
    .solidGlass(in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
    .onAppear { focused = true }
  }
}

private struct SearchStepButton: View {
  let symbol: String
  let title: LocalizedStringResource
  let enabled: Bool
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(enabled ? (hovering ? Palette.ink : Palette.inkMuted) : Palette.inkFaint)
        .frame(width: 24, height: 24)
        .background(RoundedRectangle(cornerRadius: Radius.row).fill(hovering && enabled ? Palette.fillStrong : .clear))
        .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
    .disabled(!enabled)
    .onHover { hovering = $0 }
    .help(Text(title))
    .accessibilityLabel(Text(title))
  }
}
