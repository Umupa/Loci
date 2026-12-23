import Foundation
import GRDB
import LociModel

extension StoreDatabase {
  private static let inlineLengthLimit = 512
  private static let windowPadding = 80
  private static let context = 40

  /// Finds items by title and text, and notes by anything written in them. Every word must match; Chinese,
  /// Japanese and Korean match as substrings, and the last Latin word as a prefix. Titles rank above text.
  public func search(_ text: String, limit: Int = 50) throws -> [SearchHit] {
    guard let query = SearchText.query(text) else { return [] }
    let terms = text.split(whereSeparator: \.isWhitespace).map(String.init)
    let locateTerms = Array(terms.prefix(8))
    let maxTermLength = locateTerms.map(\.unicodeScalars.count).max() ?? 0
    let windowLength = max(240, maxTermLength + Self.windowPadding * 2)
    let (positionSQL, positionArgs) = Self.positionExpression(for: locateTerms)

    return try queue.read { db in
      var arguments: [any DatabaseValueConvertible] = [query, limit]
      arguments.append(contentsOf: positionArgs)
      arguments.append(windowLength)
      let rows = try Row.fetchAll(
        db,
        sql: """
          WITH top_hits AS (
            SELECT rowid, target, field, locator,
                   bm25(search) * (CASE field WHEN 'body' THEN 1.0 WHEN 'note' THEN 1.5 ELSE 3.0 END) AS score
            FROM search
            WHERE search MATCH ?
            ORDER BY score
            LIMIT ?
          ),
          located AS (
            SELECT h.rowid, h.target, h.field, h.locator, h.score,
                   length(s.original) AS total_len,
                   CASE WHEN length(s.original) <= \(Self.inlineLengthLimit) THEN 1 ELSE \(positionSQL) END AS match_pos
            FROM top_hits h
            JOIN search s ON s.rowid = h.rowid
          )
          SELECT l.rowid, l.target, l.field, l.locator, l.total_len,
                 CASE
                   WHEN l.total_len <= \(Self.inlineLengthLimit) THEN 1
                   WHEN l.match_pos IS NOT NULL THEN MAX(1, l.match_pos - \(Self.windowPadding))
                   ELSE 0
                 END AS window_start,
                 CASE
                   WHEN l.total_len <= \(Self.inlineLengthLimit) THEN s.original
                   WHEN l.match_pos IS NOT NULL THEN substr(s.original, MAX(1, l.match_pos - \(Self.windowPadding)), ?)
                   ELSE NULL
                 END AS window_text
          FROM located l
          JOIN search s ON s.rowid = l.rowid
          ORDER BY l.score
          """,
        arguments: StatementArguments(arguments))

      return try rows.compactMap { row in
        let fieldName: String = row["field"]
        let locatorText: String? = row["locator"]
        let noteLocator = locatorText.flatMap(Locator.init)
        guard let field = SearchHit.Field(rawValue: fieldName), let target = Self.target(row["target"], noteLocator)
        else { return nil }

        let totalLength: Int = row["total_len"]
        let windowStart: Int = row["window_start"]
        let textWindow: String
        let truncatedAtStart: Bool
        let truncatedAtEnd: Bool
        if let sliced: String = row["window_text"], windowStart > 0 {
          textWindow = sliced
          truncatedAtStart = windowStart > 1
          truncatedAtEnd = (windowStart - 1 + sliced.unicodeScalars.count) < totalLength
        } else {
          let rowID: Int64 = row["rowid"]
          guard
            let full = try String.fetchOne(db, sql: "SELECT original FROM search WHERE rowid = ?", arguments: [rowID])
          else { return nil }
          textWindow = full
          truncatedAtStart = false
          truncatedAtEnd = false
        }

        let match = Self.firstMatch(of: terms, in: textWindow)
        var locator = noteLocator
        if field == .body, case .item(let item) = target, let match, let quote = Self.quote(match, in: textWindow) {
          locator = .item(item, .quote(quote))
        }
        return SearchHit(
          target: target, field: field,
          snippet: Self.snippet(
            around: match, in: textWindow, truncatedAtStart: truncatedAtStart, truncatedAtEnd: truncatedAtEnd),
          locator: locator)
      }
    }
  }

  private static func positionExpression(for terms: [String]) -> (
    sql: String, arguments: [any DatabaseValueConvertible]
  ) {
    guard !terms.isEmpty else { return ("NULL", []) }
    var clauses: [String] = []
    var arguments: [any DatabaseValueConvertible] = []
    for term in terms {
      if term.contains(where: { $0.isASCII && $0.isLetter }) {
        clauses.append("NULLIF(instr(lower(s.original), ?), 0)")
        arguments.append(term.lowercased())
      } else {
        clauses.append("NULLIF(instr(s.original, ?), 0)")
        arguments.append(term)
      }
    }
    if clauses.count == 1 {
      return (clauses[0], arguments)
    }
    let sentinel = Int32.max
    let coalesced = clauses.map { "COALESCE(\($0), \(sentinel))" }.joined(separator: ", ")
    return ("NULLIF(min(\(coalesced)), \(sentinel))", arguments)
  }

  private static func target(_ text: String, _ noteLocator: Locator?) -> SearchHit.Target? {
    if text.hasPrefix("note/") {
      guard let id = EntityID(canonical: String(text.dropFirst(5))), let noteLocator else { return nil }
      return .note(id, on: noteLocator.content)
    }
    switch ContentKey.content(text) {
    case .item(let item): return .item(item)
    case nil: return nil
    }
  }

  /// The words around the first place any term appears.
  static func snippet(of terms: [String], in text: String) -> String {
    snippet(around: firstMatch(of: terms, in: text), in: text)
  }

  /// The first place any search term appears, widened to the end of a word it starts.
  private static func firstMatch(of terms: [String], in text: String) -> Range<String.Index>? {
    let found = terms.compactMap { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) }
    guard var match = found.min(by: { $0.lowerBound < $1.lowerBound }) else { return nil }
    while match.upperBound < text.endIndex, text[match.upperBound].isASCII, text[match.upperBound].isLetter {
      match = match.lowerBound..<text.index(after: match.upperBound)
    }
    return match
  }

  private static func snippet(
    around match: Range<String.Index>?, in text: String,
    truncatedAtStart: Bool = false, truncatedAtEnd: Bool = false
  ) -> String {
    let lower = match.map {
      text.index($0.lowerBound, offsetBy: -context, limitedBy: text.startIndex) ?? text.startIndex
    }
    let start = lower ?? text.startIndex
    let end =
      match.map { text.index($0.upperBound, offsetBy: context, limitedBy: text.endIndex) ?? text.endIndex }
      ?? (text.index(text.startIndex, offsetBy: context * 2, limitedBy: text.endIndex) ?? text.endIndex)
    let body = text[start..<end].split(whereSeparator: \.isNewline).joined(separator: " ")
    let leading = (start > text.startIndex || truncatedAtStart) ? "…" : ""
    let trailing = (end < text.endIndex || truncatedAtEnd) ? "…" : ""
    return leading + body + trailing
  }

  private static func quote(_ match: Range<String.Index>, in text: String) -> TextQuote? {
    let before = String(text[..<match.lowerBound].suffix(32))
    let after = String(text[match.upperBound...].prefix(32))
    return try? TextQuote(
      String(text[match]), before: before.isEmpty ? nil : before, after: after.isEmpty ? nil : after)
  }
}
