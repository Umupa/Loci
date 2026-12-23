import LociModel

/// What a model is asked to tidy a piece of an article with, and how its answer is read. The tidy stage checks
/// the answer against the piece with `ArticleTidying` before using it.
enum TidyPrompt {
  static let systemMessage =
    "You tidy Markdown extracted from web pages while preserving all article sentences, placeholders, and links."

  static func request(for piece: String, title: String, feedback: String? = nil) -> String {
    let correction =
      feedback.map { "\nPrevious attempt failed validation: \($0). Fix this carefully.\n" } ?? ""
    return """
      Below is a piece of the article "\(title)" in Markdown, taken from a web page. Tidy it so it reads as a clean \
      article, and change nothing else:
      \(correction)
      - Remove what the web site put around the text: navigation, dates and category links before the text, \
      "share" and "open in a new window" labels, author and acknowledgement boxes, and "continue reading" or \
      related-article cards after it.
      - Set headings to one consistent level order. Remove duplicate captions and join broken links.
      - Keep every sentence of the article, in its own language; do not translate, summarize, reword or add anything.
      - Keep every placeholder token (`⟦CODE_0⟧`, `⟦IMG_0⟧`, etc.) untouched in place unless it belongs to a \
      decorative author avatar or related-article card you removed. Keep link addresses as they are; add no new links.

      Wrap the tidied Markdown inside `<tidied>` and `</tidied>` tags with no prose outside them.

      The piece:
      \(piece)
      """
  }

  static func markdown(in reply: String) throws(TranscriptAnswerError) -> String {
    if let open = reply.range(of: "<tidied>"),
      let close = reply.range(of: "</tidied>", options: .backwards),
      open.upperBound <= close.lowerBound
    {
      let extracted = reply[open.upperBound..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
      guard !extracted.isEmpty else { throw TranscriptAnswerError("the tidied text came back empty") }
      return extracted
    }
    struct Answer: Decodable { let markdown: String }
    let markdown = try TranscriptAnswers.decode(Answer.self, from: reply).markdown
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !markdown.isEmpty else { throw TranscriptAnswerError("the tidied text came back empty") }
    return markdown
  }
}
