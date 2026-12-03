import Foundation
import LociModel
import LociReaderKit

extension TalkRow {
  /// The rows of a reply's bubbles: words as bubbles, documents and links as cards between them. The
  /// last bubble of words carries the whole answer.
  static func rows(of bubbles: [String], in message: EntityID, answer: String?) -> [TalkRow] {
    let kinds: [Kind] = bubbles.flatMap(ReplyPiece.pieces).map { piece in
      switch piece {
      case .words(let words): .said(words, answer: nil)
      case .document(let document): .document(document)
      case .links(let links): .links(links)
      }
    }
    let last = kinds.lastIndex { if case .said = $0 { true } else { false } }
    return kinds.enumerated().map { part, kind in
      var kind = kind
      if part == last, case .said(let words, _) = kind { kind = .said(words, answer: answer) }
      return TalkRow(id: ID(message: message, part: part), kind: kind, reply: message)
    }
  }

  /// Links in a reply that only blank lines kept apart share one stack, under the first one's id.
  static func joiningLinks(_ rows: [TalkRow]) -> [TalkRow] {
    var joined: [TalkRow] = []
    for row in rows {
      if case .links(let more) = row.kind, let last = joined.last, last.reply == row.reply,
        case .links(let links) = last.kind
      {
        joined[joined.count - 1] = TalkRow(id: last.id, kind: .links(links + more), reply: last.reply)
      } else {
        joined.append(row)
      }
    }
    return joined
  }
}
