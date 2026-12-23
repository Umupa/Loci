import LociModel

/// Writes what a model service adds to a transcript or an article: translations, chapters, tidying,
/// key points, and speaker names.
public protocol TranscriptAgent: Sendable {
  /// One translated line for each of `lines`, in order. A transcript goes a batch of lines at a time.
  func translate(lines: [String], into language: String) async throws(HostError) -> [String]
  func translate(_ input: [String], using prompt: TranslationPrompt) async throws(HostError) -> [String]
  /// Translates `input` using `prompt`, optionally prioritizing first-screen requests and streaming completed
  /// items via `onItem` before the full batch finishes.
  func translate(
    _ input: [String], using prompt: TranslationPrompt, foreground: Bool,
    onItem: (@Sendable (Int, String) async -> Void)?
  ) async throws(HostError) -> [String]
  /// Extracts a concise glossary and style summary (~200-300 tokens) from a source excerpt.
  func extractGlossary(from source: [String], kind: TranslationPrompt.Kind, into language: String)
    async throws(HostError) -> String?
  /// Chapters only; key points are picked when the reader asks.
  func outline(_ transcript: Transcript, title: String) async throws(HostError) -> Outline
  /// One translation per passage of an article, in order, each still Markdown.
  func translate(passages: [String], into language: String) async throws(HostError) -> [String]
  /// A piece of an article's Markdown tidied: the site's leftovers gone, headings, code and captions set right,
  /// in the same language, with every picture, code block and link it had.
  func tidy(_ piece: String, title: String) async throws(HostError) -> String
  /// Tidies `piece`, feeding back why a previous attempt failed when retrying.
  func tidy(_ piece: String, title: String, feedback: String?) async throws(HostError) -> String
  /// Within `count.range`, or as many as there are sentences or passages when there are fewer; in order.
  func keyPoints(of source: KeyPointSource, count: KeyPointCount, for reader: KeyPointReader)
    async throws(HostError) -> [KeyPoint]
  /// Picks key points while reporting incremental stage/chunk progress and reusing checkpointed chunks.
  func keyPoints(
    of source: KeyPointSource, count: KeyPointCount, for reader: KeyPointReader, progress: KeyPointProgress?
  ) async throws(HostError) -> [KeyPoint]
  /// The names of the numbered speakers a podcast's title, description and transcript tell for sure.
  func nameSpeakers(in transcript: Transcript, description: String?) async throws(HostError) -> [Int: String]
  func nameSpeakers(in transcript: Transcript, title: String?, description: String?) async throws(HostError)
    -> [Int: String]
}

/// What key points are picked from.
public enum KeyPointSource: Sendable {
  case transcript(Transcript, title: String)
  /// The article's passages as `ArticlePassages` cuts them, in order.
  case article(passages: [String], title: String)
}

/// Context for picking key points: the output language and the reader's stated reason for saving the item.
public struct KeyPointReader: Sendable {
  /// The BCP 47 tag titles and reasons are written in.
  public let language: String
  /// What the reader wrote on taking the item in, when they wrote anything.
  public let why: String?

  public init(language: String, why: String?) {
    self.language = language
    self.why = why
  }
}

extension TranscriptAgent {
  public func translate(_ input: [String], using prompt: TranslationPrompt) async throws(HostError) -> [String] {
    switch prompt.kind {
    case .transcript: try await translate(lines: input, into: prompt.language)
    case .article: try await translate(passages: input, into: prompt.language)
    }
  }

  public func translate(
    _ input: [String], using prompt: TranslationPrompt, foreground: Bool,
    onItem: (@Sendable (Int, String) async -> Void)?
  ) async throws(HostError) -> [String] {
    try await translate(input, using: prompt)
  }

  public func extractGlossary(from source: [String], kind: TranslationPrompt.Kind, into language: String)
    async throws(HostError) -> String?
  {
    nil
  }

  public func tidy(_ piece: String, title: String, feedback: String?) async throws(HostError) -> String {
    try await tidy(piece, title: title)
  }

  public func keyPoints(
    of source: KeyPointSource, count: KeyPointCount, for reader: KeyPointReader, progress: KeyPointProgress?
  ) async throws(HostError) -> [KeyPoint] {
    try await keyPoints(of: source, count: count, for: reader)
  }

  public func nameSpeakers(in transcript: Transcript, title: String?, description: String?)
    async throws(HostError) -> [Int: String]
  {
    try await nameSpeakers(in: transcript, description: description)
  }
}
