import Foundation
import LociModel
import Testing

@testable import LociMobileUI

/// IP-S101, IP-S102: the contents mark the chapter being read, and the bar names the chapter a drag would open.
struct BookContentsTests {
  static let book = BookContents(
    chapters: [
      .init(path: "a.xhtml", length: 100), .init(path: "b.xhtml", length: 100), .init(path: "c.xhtml", length: 200),
    ],
    toc: [
      .init(title: "序", depth: 0, chapter: 0, anchor: nil),
      .init(title: "第一部", depth: 0, chapter: 1, anchor: nil),
      .init(title: "第一章", depth: 1, chapter: 1, anchor: "one"),
      .init(title: "第二章", depth: 1, chapter: 2, anchor: nil),
    ],
    language: "zh")

  @Test func theEntryBeingReadIsTheLastOneAtOrBeforeTheChapter() {
    #expect(Self.book.entry(reading: 0) == 0)
    #expect(Self.book.entry(reading: 1) == 2)
    #expect(Self.book.entry(reading: 2) == 3)
  }

  @Test func draggingTheBarNamesTheChapterItWouldOpen() {
    #expect(Self.book.title(at: Fraction(0.1)) == "序")
    #expect(Self.book.title(at: Fraction(0.3)) == "第一章")
    #expect(Self.book.title(at: Fraction(0.9)) == "第二章")
  }
}
