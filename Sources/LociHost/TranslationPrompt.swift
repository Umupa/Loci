import Foundation
import LociModel
import LociStore

public struct TranslationPrompt: Sendable {
  public enum Kind: String, Sendable {
    case transcript, article
  }

  private static let contextSnippetLimit = 240

  public let kind: Kind
  public let language: String
  let instructions: String
  /// Short glossary and tone summary shared across batches so the system prefix hits prompt caching.
  let glossary: String?
  /// Read-only sliding window of the preceding 1–2 sentences/passages for pronoun and tone continuity.
  let previous: [String]
  let cacheIdentity: [String]

  init(
    kind: Kind, language: String, instructions: String, glossary: String? = nil, previous: [String] = []
  ) {
    self.kind = kind
    self.language = language
    self.instructions = instructions.replacing("{{language}}", with: language)
    let cleanedGlossary = glossary?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.glossary = cleanedGlossary.flatMap { $0.isEmpty ? nil : $0 }
    self.previous = previous.suffix(2).compactMap { Self.compactContext($0) }
    let glossaryKey = self.glossary.map { TranslationCacheKey([$0]).digest } ?? ""
    cacheIdentity = ["3", kind.rawValue, language, self.instructions, glossaryKey]
  }

  func with(glossary: String? = nil, previous: [String] = []) -> TranslationPrompt {
    TranslationPrompt(
      kind: kind, language: language, instructions: instructions,
      glossary: glossary ?? self.glossary, previous: previous)
  }

  /// Stable prefix sent as the system message so Anthropic/OpenAI prompt caching reuses it across batches.
  var systemMessage: String {
    var parts = [instructions]
    if !instructions.contains(language) {
      parts.append("Translate into the language with BCP 47 tag `\(language)`.")
    }
    parts.append(
      "Preserve Markdown formatting, links, inline code, and math formulas verbatim. Never echo the original text or add commentary."
    )
    if let glossary {
      parts.append("Terminology and style guide (follow consistently):\n\(glossary)")
    }
    return parts.joined(separator: "\n\n")
  }

  func request(for input: [String], streaming: Bool = true) -> String {
    let languageLine =
      instructions.contains(language) ? "" : "Translate into the language with BCP 47 tag `\(language)`.\n"
    let window: String
    if previous.isEmpty {
      window = ""
    } else {
      window =
        "Preceding context (read-only, do NOT translate):\n"
        + previous.joined(separator: "\n") + "\n\n"
    }
    let items = input.enumerated().map { IndexedLine(i: $0.offset + 1, t: $0.element) }
    let blocks = kind == .article && input.contains { $0.hasPrefix("```") } ? Self.blockRule : ""
    if streaming {
      return """
        \(languageLine)\(window)\(blocks)Return one JSON object per line (NDJSON), in order, for every item 1...\(input.count), \
        none empty, no prose or code fences: {"i":1,"t":"…"}

        The input:
        \(TranscriptPrompts.json(items))
        """
    }
    return """
      \(languageLine)\(window)\(blocks)Return one translation per input for every item 1...\(input.count), none empty.
      Return only one JSON object, no prose around it: {"items":[{"i":1,"t":"…"}]} or {"lines":["…"]}

      The input:
      \(TranscriptPrompts.json(["lines": input]))
      """
  }

  /// How an item set in a fenced block is translated: it is a prompt, a quote or a template, so its words are
  /// translated and everything a program or a reader relies on stays.
  private static let blockRule = """
    An item in ``` fences is a prompt, quote or template shown as a block: keep both fence lines exactly, keep every \
    line break and blank line, keep each line's leading marker (-, *, 1., #, >) and indentation, and translate only \
    the natural-language words. Keep placeholders such as {{name}}, {name} or $NAME, tags such as <context>, inline \
    code, URLs, file names and code identifiers exactly as they are. In the JSON string, line breaks are \\n.


    """

  /// Builds a lightweight one-shot prompt to extract a concise glossary and tone note (~150 tokens).
  static func glossaryRequest(for source: [String], kind: Kind, language: String) -> String {
    let sample = sampledText(from: source, budget: 2800)
    return """
      From this \(kind.rawValue) excerpt, list at most 20 key domain terms, names, or recurring phrases with their \
      preferred translations into BCP 47 language `\(language)`, plus one sentence describing the domain and tone.
      Keep the total response under 160 words. Plain bullet list only, no extra commentary.

      Excerpt:
      \(sample)
      """
  }

  private static func compactContext(_ text: String) -> String? {
    let flat = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard !flat.isEmpty else { return nil }
    if flat.count <= contextSnippetLimit { return flat }
    return String(flat.suffix(contextSnippetLimit))
  }

  private static func sampledText(from source: [String], budget: Int) -> String {
    guard !source.isEmpty else { return "" }
    var picked: [String] = []
    var used = 0
    func appendIfFits(_ text: String) -> Bool {
      let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { return true }
      let piece = String(trimmed.prefix(320))
      guard used + piece.count + 1 <= budget else { return false }
      picked.append(piece)
      used += piece.count + 1
      return true
    }
    let headCount = min(5, source.count)
    for index in 0..<headCount where !appendIfFits(source[index]) { break }
    if source.count > headCount {
      let strideStep = max(1, (source.count - headCount) / 8)
      var index = headCount
      while index < source.count {
        if !appendIfFits(source[index]) { break }
        index += strideStep
      }
    }
    return picked.joined(separator: "\n")
  }

  private struct IndexedLine: Encodable {
    let i: Int
    let t: String
  }
}

/// Incremental token-stream parser that emits each translated item as soon as its `<<<k>>>` marker, NDJSON line,
/// or JSON array element finishes arriving.
struct IncrementalTranslationParser: Sendable {
  private let count: Int
  private var full = ""
  private var buffer = ""
  private var emitted: Set<Int> = []
  private var sawMarkers = false
  private var jsonLinesCursor: String.Index?
  private var jsonArrayIndex = 0

  init(count: Int) {
    self.count = count
  }

  mutating func feed(_ delta: String) -> [(index: Int, text: String)] {
    guard !delta.isEmpty, count > 0 else { return [] }
    full += delta
    buffer += delta
    var ready: [(index: Int, text: String)] = []

    let markers = TranscriptAnswers.findMarkers(in: buffer, count: count)
    if !markers.isEmpty {
      sawMarkers = true
      if markers.count >= 2 {
        for pos in 0..<(markers.count - 1) {
          let current = markers[pos]
          let next = markers[pos + 1]
          let slice = String(buffer[current.contentStart..<next.markerStart])
          if let cleaned = TranscriptAnswers.cleanMarkerText(slice), !emitted.contains(current.index) {
            emitted.insert(current.index)
            ready.append((current.index, cleaned))
          }
        }
        buffer = String(buffer[markers[markers.count - 1].markerStart...])
      }
      return ready
    }
    if sawMarkers { return ready }

    while let newline = buffer.firstIndex(of: "\n") {
      let line = String(buffer[..<newline])
      buffer.removeSubrange(...newline)
      if let entry = TranscriptAnswers.indexedLine(from: line, count: count), !emitted.contains(entry.index) {
        emitted.insert(entry.index)
        ready.append(entry)
      }
    }

    ready.append(contentsOf: drainStreamingJSONLines())
    return ready
  }

  mutating func finish() -> [(index: Int, text: String)] {
    var ready: [(index: Int, text: String)] = []
    if sawMarkers {
      let markers = TranscriptAnswers.findMarkers(in: buffer, count: count)
      for pos in markers.indices {
        let current = markers[pos]
        let end = pos + 1 < markers.count ? markers[pos + 1].markerStart : buffer.endIndex
        let slice = String(buffer[current.contentStart..<end])
        if let cleaned = TranscriptAnswers.cleanMarkerText(slice, stripTrailingFence: pos + 1 == markers.count),
          !emitted.contains(current.index)
        {
          emitted.insert(current.index)
          ready.append((current.index, cleaned))
        }
      }
    } else if !buffer.isEmpty,
      let entry = TranscriptAnswers.indexedLine(from: buffer, count: count),
      !emitted.contains(entry.index)
    {
      emitted.insert(entry.index)
      ready.append(entry)
    }
    buffer.removeAll(keepingCapacity: false)

    if emitted.count < count {
      if let all = try? TranscriptAnswers.lines(in: full, count: count) {
        for (index, text) in all.enumerated() where !emitted.contains(index) {
          emitted.insert(index)
          ready.append((index, text))
        }
      } else if let partial = TranscriptAnswers.partialIndexedLines(in: full, count: count) {
        for index in partial.keys.sorted() where !emitted.contains(index) {
          if let text = partial[index] {
            emitted.insert(index)
            ready.append((index, text))
          }
        }
      }
    }
    return ready
  }

  private mutating func drainStreamingJSONLines() -> [(index: Int, text: String)] {
    guard jsonArrayIndex < count else { return [] }
    if jsonLinesCursor == nil {
      guard let keyRange = full.range(of: "\"lines\""),
        let bracket = full[keyRange.upperBound...].firstIndex(of: "[")
      else { return [] }
      jsonLinesCursor = full.index(after: bracket)
    }
    var ready: [(index: Int, text: String)] = []
    while var cursor = jsonLinesCursor, jsonArrayIndex < count {
      while cursor < full.endIndex, full[cursor].isWhitespace || full[cursor] == "," {
        cursor = full.index(after: cursor)
      }
      guard cursor < full.endIndex, full[cursor] == "\"" else {
        jsonLinesCursor = cursor
        break
      }
      var scan = full.index(after: cursor)
      var closed: String.Index?
      while scan < full.endIndex {
        let ch = full[scan]
        if ch == "\\" {
          let escaped = full.index(after: scan)
          guard escaped < full.endIndex else { break }
          scan = full.index(after: escaped)
          continue
        }
        if ch == "\"" {
          closed = full.index(after: scan)
          break
        }
        scan = full.index(after: scan)
      }
      guard let endQuote = closed else { break }
      let literal = String(full[cursor..<endQuote])
      jsonLinesCursor = endQuote
      let index = jsonArrayIndex
      jsonArrayIndex += 1
      if let decoded = try? JSONDecoder().decode(String.self, from: Data(literal.utf8)) {
        let trimmed = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, !emitted.contains(index) {
          emitted.insert(index)
          ready.append((index, trimmed))
        }
      }
    }
    return ready
  }
}
