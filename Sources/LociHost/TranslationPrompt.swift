import Foundation
import LociModel
import LociStore

public struct TranslationPrompt: Sendable {
  public enum Kind: String, Sendable {
    case transcript, article
  }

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
    self.previous = Array(previous.suffix(2))
    let glossaryKey = self.glossary.map { TranslationCacheKey([$0]).digest } ?? ""
    cacheIdentity = ["3", kind.rawValue, language, instructions, glossaryKey]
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
    if let glossary {
      parts.append("Terminology and style guide (follow consistently):\n\(glossary)")
    }
    return parts.joined(separator: "\n\n")
  }

  func request(for input: [String], streaming: Bool = false) -> String {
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

  /// Builds a lightweight one-shot prompt to extract a concise glossary and tone note (~200-300 tokens).
  static func glossaryRequest(for source: [String], kind: Kind, language: String) -> String {
    let sample = sampledText(from: source, budget: 3600)
    return """
      From this \(kind.rawValue) excerpt, list at most 20 key domain terms, names, or recurring phrases with their \
      preferred translations into BCP 47 language `\(language)`, plus one sentence describing the domain and tone.
      Keep the total response under 250 words. Plain bullet list only, no extra commentary.

      Excerpt:
      \(sample)
      """
  }

  private static func sampledText(from source: [String], budget: Int) -> String {
    guard !source.isEmpty else { return "" }
    var picked: [String] = []
    var used = 0
    func appendIfFits(_ text: String) -> Bool {
      let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { return true }
      let piece = String(trimmed.prefix(400))
      guard used + piece.count + 1 <= budget else { return false }
      picked.append(piece)
      used += piece.count + 1
      return true
    }
    let headCount = min(6, source.count)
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
