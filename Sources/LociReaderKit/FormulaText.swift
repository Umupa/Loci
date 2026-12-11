import Foundation

/// Where a reading's Markdown holds LaTeX formulas, for a reader to set them in place of their source.
public enum FormulaText {
  /// Languages of a fenced code block that holds a formula instead of code.
  public static let blockLanguages: Set<String> = ["math", "latex", "tex"]

  /// `$$ … $$` written as a paragraph of its own.
  public static func display(in paragraph: String) -> String? {
    let trimmed = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count > 4, trimmed.hasPrefix("$$"), trimmed.hasSuffix("$$") else { return nil }
    return String(trimmed.dropFirst(2).dropLast(2))
  }

  /// Pieces of a run of text: words as written, and `$ … $` formulas. A dollar sign followed or preceded by
  /// a space is a price, not a formula.
  public static func split(_ text: String) -> [(text: String, isFormula: Bool)] {
    guard text.contains("$") else { return text.isEmpty ? [] : [(text, false)] }
    var pieces: [(String, Bool)] = []
    var rest = Substring(text)
    while let match = rest.firstMatch(of: /\$([^\s$](?:[^$\n]*[^\s$])?)\$/) {
      if match.range.lowerBound > rest.startIndex { pieces.append((String(rest[..<match.range.lowerBound]), false)) }
      pieces.append((String(match.1), true))
      rest = rest[match.range.upperBound...]
    }
    if !rest.isEmpty { pieces.append((String(rest), false)) }
    return pieces
  }
}
