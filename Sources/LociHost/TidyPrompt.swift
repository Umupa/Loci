import LociMedia

/// What a model says about a whole article after one look at it: what the web site left around the text, and the
/// terms to keep the same throughout its translation.
public struct ArticleReading: Hashable, Sendable {
  public var edits: ArticleEdits
  /// Terms with their translations and a word on tone; `nil` when no translation was asked for.
  public var glossary: String?

  public init(edits: ArticleEdits = ArticleEdits(), glossary: String? = nil) {
    self.edits = edits
    self.glossary = glossary
  }
}

/// What a model is asked about an article as a whole, and how its answer is read. It answers with block numbers and
/// never writes the text again, so the answer is short and the text stays the author's.
enum TidyPrompt {
  static let systemMessage =
    "You look over articles saved from web pages and answer with JSON only."

  /// `language` also asks for a glossary into it.
  static func request(for survey: ArticleSurvey, title: String, into language: String?) -> String {
    let terms =
      language.map {
        """

        - `terms`: one string of at most 20 lines, each a key term or name of the article and its translation into \
        BCP 47 language `\($0)`, then one line on the domain and tone.
        """
      } ?? ""
    let shape = language == nil ? "" : #","terms":"…""#
    return """
      Below are the blocks of the article "\(title)", one a line: its number, its kind and how it begins.

      Say what is wrong with them. Leave out whatever is fine; most blocks are.

      - `drop`: numbers of blocks the web site put around the article: navigation, share and subscribe labels, \
      category and date links before the text, author boxes, "continue reading" and related-article cards. Never a \
      block of the article itself.
      - `headings`: headings at the wrong level, with the level from 1 to 6 they should have so that sections nest in \
      one consistent order.
      - `code`: the language of code blocks, lowercase, only where you are sure; a block of prose such as a prompt, \
      a quote or a template is `text`.\(terms)

      Return only one JSON object: {"drop":[1,2],"headings":[{"i":3,"level":2}],"code":[{"i":5,"language":"swift"}]\(shape)}

      The blocks:
      \(survey.listing)
      """
  }

  static func reading(in reply: String) throws(TranscriptAnswerError) -> ArticleReading {
    struct Heading: Decodable {
      let i: Int
      let level: Int
    }
    struct Code: Decodable {
      let i: Int
      let language: String
    }
    struct Answer: Decodable {
      let drop: [Int]?
      let headings: [Heading]?
      let code: [Code]?
      let terms: String?
    }
    let answer = try TranscriptAnswers.decode(Answer.self, from: reply)
    let terms = answer.terms?.trimmingCharacters(in: .whitespacesAndNewlines)
    return ArticleReading(
      edits: ArticleEdits(
        dropped: Set(answer.drop ?? []),
        headings: Dictionary(answer.headings?.map { ($0.i, $0.level) } ?? [], uniquingKeysWith: { _, last in last }),
        languages: Dictionary(answer.code?.map { ($0.i, $0.language) } ?? [], uniquingKeysWith: { _, last in last })),
      glossary: terms.flatMap { $0.isEmpty ? nil : String($0.prefix(1600)) })
  }
}
