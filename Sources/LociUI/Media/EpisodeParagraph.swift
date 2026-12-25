import LociModel
import SwiftUI

/// One paragraph of an episode's transcript: who speaks and when, then their sentences run together, the one
/// playing washed in amber, highlighted ones banded; the translation under it when both show.
struct EpisodeParagraph: View, Equatable {
  let paragraph: TranscriptParagraph
  /// The words each sentence shows in the paragraph, by index.
  let sentences: [(index: Int, text: String)]
  /// The paragraph's translation, under its words.
  let translation: String?
  let speaker: SpeakerName?
  /// The sentence playing, if it is in this paragraph.
  let playing: Int?
  let chosen: ClosedRange<Int>?
  let noted: Set<Int>
  /// Where it leaves its lines for whoever asks.
  let lines: SentenceLines
  var dimmed = false
  var flashed = false
  var query = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
        if let speaker { speaker }
        Text(verbatim: MediaTime.text(paragraph.start)).font(Typography.figures).foregroundStyle(Palette.inkMuted)
      }
      words
      if let translation { translated(translation).transition(.opacity.combined(with: .offset(y: -4))) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, flashed ? Spacing.xs : 0)
    .padding(.vertical, flashed ? Spacing.xxs : 0)
    .background(
      RoundedRectangle(cornerRadius: Radius.cover, style: .continuous)
        .fill(flashed ? Palette.Marked.fill.opacity(0.16) : .clear)
    )
    .opacity(dimmed ? 0.34 : 1)
    .animation(Motion.flashFade, value: flashed)
  }

  private var words: some View {
    Text(sentences: sentences, query: query)
      .font(Typography.episodeTranscript)
      .lineSpacing(6)
      .foregroundStyle(Palette.ink)
      .textRenderer(SentenceMarks(playing: playing, chosen: chosen, noted: noted))
      .fixedSize(horizontal: false, vertical: true)
      .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
        GeometryReader { proxy in
          let _ = lines.keep(layouts, in: proxy, of: paragraph)
          Color.clear
        }
      }
      .onDisappear { lines.forget(paragraph) }
      .pointerStyle(.link)
  }

  private func translated(_ text: String) -> some View {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    return Group {
      if trimmed.isEmpty {
        Text(verbatim: text)
      } else {
        Text(TranscriptSearch.highlighted(text, query: trimmed))
      }
    }
    .font(Typography.transcriptTranslation)
    .lineSpacing(4)
    .foregroundStyle(Palette.inkMuted)
    .fixedSize(horizontal: false, vertical: true)
  }

  nonisolated static func == (left: EpisodeParagraph, right: EpisodeParagraph) -> Bool {
    guard left.paragraph == right.paragraph, left.sentences.count == right.sentences.count,
      left.translation == right.translation, left.speaker == right.speaker,
      left.playing == right.playing, left.chosen == right.chosen,
      left.noted == right.noted, left.dimmed == right.dimmed,
      left.flashed == right.flashed, left.query == right.query
    else { return false }
    for (a, b) in zip(left.sentences, right.sentences) {
      if a.index != b.index || a.text != b.text { return false }
    }
    return true
  }
}

struct SpeakerName: View, Equatable {
  @Environment(\.host) private var host
  @Environment(\.showFailure) private var showFailure
  let item: EntityID
  let number: Int
  let name: String?
  var focused = false
  var toggleFocus: (() -> Void)? = nil
  @State private var editing = false
  @State private var hovering = false
  @State private var draft = ""
  @FocusState private var fieldFocused: Bool

  var body: some View {
    Button {
      draft = name ?? ""
      editing = true
    } label: {
      HStack(spacing: 5) {
        Circle()
          .fill(Self.dotColor(for: number))
          .frame(width: 6, height: 6)
        label.font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
        if hovering || focused {
          Image(systemName: focused ? "line.3.horizontal.decrease.circle.fill" : "pencil")
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(focused ? Palette.Marked.text : Palette.inkMuted)
            .transition(.opacity)
        }
      }
      .padding(.horizontal, hovering || focused ? 6 : 0)
      .padding(.vertical, 2)
      .background(
        Capsule().fill(focused ? Palette.Marked.wash : hovering ? Palette.fillStrong : .clear)
      )
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .pointerStyle(.link)
    .onHover { hovering = $0 }
    .animation(Motion.quick, value: hovering)
    .help(Text(.loci("transcript.renameSpeaker")))
    .popover(isPresented: $editing, arrowEdge: .bottom) {
      VStack(alignment: .leading, spacing: Spacing.xs) {
        Text(.loci("transcript.renameSpeaker"))
          .font(Typography.caption.weight(.semibold))
          .foregroundStyle(Palette.inkMuted)
        HStack(spacing: Spacing.xs) {
          TextField(text: $draft) { Text(.loci("transcript.speakerName")) }
            .textFieldStyle(.roundedBorder)
            .font(Typography.body)
            .frame(width: 176)
            .focused($fieldFocused)
            .onSubmit { saveAndClose() }
          Button {
            saveAndClose()
          } label: {
            Text(.loci("item.rename"))
          }
          .buttonStyle(AmberButtonStyle())
          .disabled(proposedName.isEmpty || proposedName == name)
          .changesData()
        }
        if let toggleFocus {
          Divider()
          Button {
            toggleFocus()
            editing = false
          } label: {
            HStack(spacing: 6) {
              Image(systemName: focused ? "eye" : "line.3.horizontal.decrease.circle")
                .font(.system(size: 12, weight: .medium))
              Text(focused ? .loci("transcript.showAllSpeakers") : .loci("transcript.focusSpeaker"))
                .font(.system(size: 12.5, weight: .medium))
              Spacer(minLength: 0)
            }
            .foregroundStyle(focused ? Palette.Marked.text : Palette.ink)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      }
      .padding(Spacing.s)
      .onAppear { fieldFocused = true }
    }
  }

  var label: Text {
    if let name { return Text(verbatim: name) }
    return Text(joining: Text(.loci("transcript.speaker")), Text(verbatim: " \(number)"))
  }

  private var proposedName: String {
    draft.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private func saveAndClose() {
    guard !proposedName.isEmpty, proposedName != name else { return }
    rename(to: proposedName)
    editing = false
  }

  private func rename(to name: String) {
    Task {
      do throws(HostError) {
        _ = try await host.run(RenameSpeaker(item: item, speaker: number, name: name))
      } catch {
        showFailure(error)
      }
    }
  }

  private static func dotColor(for number: Int) -> Color {
    let palette: [Color] = [
      Color(nsColor: NSColor(rgb: 0xC88A4B)),
      Color(nsColor: NSColor(rgb: 0x6B8F8E)),
      Color(nsColor: NSColor(rgb: 0x9C7A97)),
      Color(nsColor: NSColor(rgb: 0x7A8E62)),
      Color(nsColor: NSColor(rgb: 0xB8736A)),
    ]
    return palette[abs(number - 1) % palette.count]
  }

  nonisolated static func == (left: SpeakerName, right: SpeakerName) -> Bool {
    left.item == right.item && left.number == right.number && left.name == right.name
      && left.focused == right.focused
  }
}

extension Text {
  /// Sentences run on into one text, each marked with its index, with optional search hit highlight.
  init(sentences: [(index: Int, text: String)], query: String = "") {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    var whole = LocalizedStringKey.StringInterpolation(literalCapacity: 0, interpolationCount: sentences.count)
    var before = ""
    for sentence in sentences {
      let body = TranscriptParagraph.separator(after: before) + sentence.text
      let piece: Text =
        trimmed.isEmpty
        ? Text(verbatim: body)
        : Text(TranscriptSearch.highlighted(body, query: trimmed))
      whole.appendInterpolation(piece.customAttribute(SentenceMark(index: sentence.index)))
      before = sentence.text
    }
    self.init(LocalizedStringKey(stringInterpolation: whole))
  }
}

/// Which sentence of the transcript some words belong to.
struct SentenceMark: TextAttribute {
  let index: Int
}

/// Draws a paragraph with its sentences marked: the one playing washed in amber, chosen ones washed deeper,
/// highlighted ones banded along the foot of each line.
private struct SentenceMarks: TextRenderer {
  let playing: Int?
  let chosen: ClosedRange<Int>?
  let noted: Set<Int>

  func draw(layout: Text.Layout, in context: inout GraphicsContext) {
    for line in layout {
      for run in line {
        guard let index = run[SentenceMark.self]?.index else { continue }
        let bounds = run.typographicBounds.rect
        if chosen?.contains(index) == true {
          context.fill(wash(bounds), with: .color(Palette.Marked.fill.opacity(0.24)))
        } else if index == playing {
          context.fill(wash(bounds), with: .color(Palette.Active.wash))
        }
        if noted.contains(index) {
          let band = bounds.height * 0.38
          context.fill(
            Path(
              roundedRect: CGRect(x: bounds.minX, y: bounds.maxY - band, width: bounds.width, height: band),
              cornerRadius: 2), with: .color(Palette.Marked.band))
        }
      }
    }
    for line in layout { context.draw(line) }
  }

  private func wash(_ bounds: CGRect) -> Path {
    Path(roundedRect: bounds.insetBy(dx: -3, dy: -2), cornerRadius: 4)
  }
}

/// Where each sentence's words lie in the transcript, for the paragraphs on screen. A paragraph only leaves its layout
/// here as it is drawn; lines are measured when something asks, such as a click, so scrolling measures none.
@MainActor
final class SentenceLines {
  private struct Drawn {
    let layouts: [Text.LayoutKey.AnchoredLayout]
    let proxy: GeometryProxy
    let sentences: ClosedRange<Int>
  }

  private let space: String
  private var drawn: [Int: Drawn] = [:]

  init(space: String) {
    self.space = space
  }

  func keep(_ layouts: [Text.LayoutKey.AnchoredLayout], in proxy: GeometryProxy, of paragraph: TranscriptParagraph) {
    guard let first = paragraph.sentences.first, let last = paragraph.sentences.last, first <= last else { return }
    drawn[paragraph.id] = Drawn(layouts: layouts, proxy: proxy, sentences: first...last)
  }

  func forget(_ paragraph: TranscriptParagraph) {
    drawn[paragraph.id] = nil
  }

  /// The sentences of the paragraphs laid out, first to last; `nil` while none is.
  var laidOut: ClosedRange<Int>? {
    guard let low = drawn.values.map(\.sentences.lowerBound).min(),
      let high = drawn.values.map(\.sentences.upperBound).max()
    else { return nil }
    return low...high
  }

  /// The lines of a sentence, top to bottom; `nil` while its paragraph is off screen.
  subscript(sentence: Int) -> [CGRect]? {
    drawn.values.first { $0.sentences.contains(sentence) }.flatMap { lines(of: $0)[sentence] }
  }

  func sentence(at point: CGPoint) -> Int? {
    for paragraph in drawn.values where paragraph.proxy.frame(in: .named(space)).insetBy(dx: -2, dy: -3).contains(point)
    {
      let hit = lines(of: paragraph).first { $0.value.contains { $0.insetBy(dx: -2, dy: -3).contains(point) } }
      if let hit { return hit.key }
    }
    return nil
  }

  private func lines(of paragraph: Drawn) -> [Int: [CGRect]] {
    let offset = paragraph.proxy.frame(in: .named(space)).origin
    var lines: [Int: [CGRect]] = [:]
    for anchored in paragraph.layouts {
      let origin = paragraph.proxy[anchored.origin]
      for line in anchored.layout {
        for run in line {
          guard let index = run[SentenceMark.self]?.index else { continue }
          let rect = run.typographicBounds.rect.offsetBy(dx: origin.x + offset.x, dy: origin.y + offset.y).integral
          lines[index, default: []].append(rect)
        }
      }
    }
    return lines
  }
}
