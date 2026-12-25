import Foundation
import LociMedia
import LociModel

/// What the tool model is told before a chat about an item: its title, the reader's thoughts and highlights, its
/// chapters and key points, and as much of its text as fits, around where the reader is now.
struct ChatContext: Sendable {
  enum Kind: Sendable {
    case video, podcast, article
  }

  /// A stretch of the text, with the time it starts at in a video or a podcast.
  struct Passage: Hashable, Sendable {
    let time: String?
    let text: String
  }

  let title: String
  let kind: Kind
  let passages: [Passage]
  /// The passage the reader is at, when it is known.
  let here: Int?
  let chapters: [String]
  let keyPoints: [String]
  let highlights: [String]

  /// How many characters of context go with each question, about twelve thousand tokens.
  static let budget = 48_000
  /// How many characters of earlier messages go with each question.
  static let historyBudget = 24_000
  /// How long a stretch of transcript grows before the next starts.
  static let passageLength = 600

  /// The system prompt, within `budget` characters.
  func system(budget: Int = Self.budget) -> String {
    var parts = [intro]
    let sectionCap = budget / 6
    parts += [
      Self.section("Chapters", chapters, cap: sectionCap),
      Self.section("Key points", keyPoints, cap: sectionCap),
      Self.section("The reader's highlights and thoughts", highlights, cap: sectionCap),
    ].compactMap { $0 }
    let fixed = parts.joined(separator: "\n\n")
    if let text = text(within: budget - fixed.count - 40) {
      parts.append("The text:\n" + text)
    }
    return parts.joined(separator: "\n\n")
  }

  private var intro: String {
    let doing =
      switch kind {
      case .video: "watching the video"
      case .podcast: "listening to the podcast episode"
      case .article: "reading"
      }
    let moments =
      switch kind {
      case .video, .podcast: "Point to moments by their time, like [12:03]."
      case .article: "Quote a few words when you point to a passage."
      }
    return """
      Someone is \(doing) “\(title)” in their library and asks you about it. Answer from the material below; when \
      it does not cover something, say so and answer from what you know. Reply in the language they write in. Keep \
      answers short and plain, with Markdown lists or bold only where they help. \(moments)
      """
  }

  private static func section(_ name: String, _ lines: [String], cap: Int) -> String? {
    var kept: [String] = []
    var used = 0
    for line in lines {
      let entry = "- " + line.prefix(400)
      guard used + entry.count <= cap else { break }
      kept.append(entry)
      used += entry.count + 1
    }
    return kept.isEmpty ? nil : "\(name):\n" + kept.joined(separator: "\n")
  }

  /// The passages that fit in `room` characters, all of them when they do, else a window around the reader's
  /// passage, with an ellipsis where text is left out.
  private func text(within room: Int) -> String? {
    guard !passages.isEmpty, room > 0 else { return nil }
    let lines = passages.enumerated().map { index, passage in
      let marked = (passage.time.map { "[\($0)] " } ?? "") + passage.text
      return index == here ? "(The reader is here now.)\n" + marked : marked
    }
    let total = lines.reduce(0) { $0 + $1.count + 2 }
    if total <= room { return lines.joined(separator: "\n\n") }
    let center = min(max(here ?? 0, 0), lines.count - 1)
    guard lines[center].count + 2 <= room else { return String(lines[center].prefix(room)) }
    var low = center
    var high = center
    var used = lines[center].count + 2
    var grew = true
    while grew {
      grew = false
      if high + 1 < lines.count, used + lines[high + 1].count + 2 <= room {
        high += 1
        used += lines[high].count + 2
        grew = true
      }
      if low > 0, used + lines[low - 1].count + 2 <= room {
        low -= 1
        used += lines[low].count + 2
        grew = true
      }
    }
    let kept = Array(lines[low...high])
    return ((low > 0 ? ["…"] : []) + kept + (high < lines.count - 1 ? ["…"] : [])).joined(separator: "\n\n")
  }

  /// The messages that fit in `budget` characters, newest kept, starting with a question and with turns of the same
  /// speaker run together.
  static func turns(from messages: [ChatMessage], budget: Int = historyBudget) -> [ModelTurn] {
    var kept: [ChatMessage] = []
    var used = 0
    for message in messages.reversed() {
      guard used + message.text.count <= budget || kept.isEmpty else { break }
      kept.insert(message, at: 0)
      used += message.text.count
    }
    while kept.first?.role == .model { kept.removeFirst() }
    var turns: [ModelTurn] = []
    for message in kept {
      let role: ModelTurn.Role = message.role == .reader ? .user : .assistant
      if let last = turns.last, last.role == role {
        turns[turns.count - 1] = ModelTurn(role, last.text + "\n\n" + message.text)
      } else {
        turns.append(ModelTurn(role, message.text))
      }
    }
    return turns
  }
}

extension ChatContext {
  /// The context of a video or a podcast: its transcript's sentences cut into stretches, with the reader at `time`.
  init(
    title: String, kind: Kind, segments: [Transcript.Segment], at time: Duration?, chapters: [Outline.Chapter],
    keyPoints: [KeyPoint], highlights: [String]
  ) {
    var passages: [Passage] = []
    var starts: [Duration] = []
    var words = ""
    var start: Duration?
    for segment in segments {
      if start == nil { start = segment.start }
      words += (words.isEmpty ? "" : " ") + segment.text
      if words.count >= Self.passageLength, let begun = start {
        passages.append(Passage(time: Self.clock(begun), text: words))
        starts.append(begun)
        words = ""
        start = nil
      }
    }
    if let begun = start, !words.isEmpty {
      passages.append(Passage(time: Self.clock(begun), text: words))
      starts.append(begun)
    }
    let here = time.map { time in max(0, (starts.lastIndex { $0 <= time }) ?? 0) }
    self.init(
      title: title, kind: kind, passages: passages, here: passages.isEmpty ? nil : here,
      chapters: chapters.map { "[\(Self.clock($0.start))] \($0.title)" },
      keyPoints: keyPoints.map { point in
        (point.span.map { "[\(Self.clock($0.start))] " } ?? "") + "\(point.title): \(point.reason)"
      }, highlights: highlights)
  }

  /// The context of an article: its passages, with the reader at the first one holding `quote`.
  init(title: String, passages texts: [String], at quote: String?, keyPoints: [KeyPoint], highlights: [String]) {
    let needle = quote.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)) }
    let here = needle.flatMap { needle in needle.isEmpty ? nil : texts.firstIndex { $0.contains(needle) } }
    self.init(
      title: title, kind: .article, passages: texts.map { Passage(time: nil, text: $0) }, here: here, chapters: [],
      keyPoints: keyPoints.map { "\($0.title): \($0.reason)" }, highlights: highlights)
  }

  static func clock(_ time: Duration) -> String {
    let seconds = Int(time.components.seconds)
    let (hours, minutes) = (seconds / 3600, seconds / 60 % 60)
    return hours > 0
      ? String(format: "%d:%02d:%02d", hours, minutes, seconds % 60) : String(format: "%d:%02d", minutes, seconds % 60)
  }
}
