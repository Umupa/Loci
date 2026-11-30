import Foundation

/// A question about a line of a panel, sent as the person's message: the line quoted in Markdown, a blank line,
/// then the question. Kept as words rather than a field of the prompt, so a Mac that predates it still hands
/// the line to the companion; both the Mac and the phone show the quote above the person's bubble.
public struct QuotedQuestion: Hashable, Sendable {
  public let quote: String
  public let question: String

  public init(quote: String, question: String) {
    self.quote = quote
    self.question = question
  }

  /// The message's own quote and question; `nil` for a message that does not begin with a quote.
  public init?(message: String) {
    let lines = message.split(separator: "\n", omittingEmptySubsequences: false)
    let quoted = lines.prefix { $0.hasPrefix(">") }
    guard !quoted.isEmpty, lines.count > quoted.count, lines[quoted.count].allSatisfy(\.isWhitespace) else {
      return nil
    }
    quote = quoted.map { $0.dropFirst().trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
    question = lines.dropFirst(quoted.count + 1).joined(separator: "\n")
  }

  public var message: String {
    let quoted = quote.split(separator: "\n", omittingEmptySubsequences: false).map { "> \($0)" }
    return quoted.joined(separator: "\n") + "\n\n" + question
  }
}
