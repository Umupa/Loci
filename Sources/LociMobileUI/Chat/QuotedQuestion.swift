import Foundation

/// A question about a line of a panel, sent as the person's message: the line quoted in Markdown, a blank line,
/// then the question. The chat shows the quote above the person's bubble.
struct QuotedQuestion: Equatable {
  let quote: String
  let question: String

  init(quote: String, question: String) {
    self.quote = quote
    self.question = question
  }

  /// The message's own quote and question; `nil` for a message that does not begin with a quote.
  init?(message: String) {
    let lines = message.split(separator: "\n", omittingEmptySubsequences: false)
    let quoted = lines.prefix { $0.hasPrefix(">") }
    guard !quoted.isEmpty, lines.count > quoted.count, lines[quoted.count].allSatisfy(\.isWhitespace) else {
      return nil
    }
    quote = quoted.map { $0.dropFirst().trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
    question = lines.dropFirst(quoted.count + 1).joined(separator: "\n")
  }

  var message: String {
    let quoted = quote.split(separator: "\n", omittingEmptySubsequences: false).map { "> \($0)" }
    return quoted.joined(separator: "\n") + "\n\n" + question
  }
}
