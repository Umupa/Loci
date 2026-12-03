import Foundation
import LociModel
import Testing

@testable import LociMobileUI

struct ReadingMarksTests {
  static let item = EntityID()
  static let text = "Firecracker 隔离了什么\njailer 把进程关进 chroot，再降成普通用户。\n第二段落在这里。"

  static func note(_ words: String, on item: EntityID = item) throws -> Note {
    let text = Self.text
    let range = try #require(text.range(of: words))
    return try Note(
      id: EntityID(), locator: .item(item, .quote(TextQuote(quoting: range, in: text))), excerpt: words,
      savedAt: Timestamp(Date()))
  }

  @Test func highlightsAreFoundByTheirWordsAndOthersAreLeftOut() throws {
    let here = try Self.note("再降成普通用户")
    let gone = try Note(
      id: EntityID(), locator: .item(Self.item, .quote(TextQuote("不在这里"))), savedAt: Timestamp(Date()))
    let elsewhere = try Self.note("第二段", on: EntityID())

    let found = ReadingMarks.highlights([here, gone, elsewhere], of: Self.item, in: Self.text)

    #expect(found.map(\.note) == [here.id])
    #expect((Self.text as NSString).substring(with: found[0].range) == "再降成普通用户")
    #expect(ReadingMarks.note(at: found[0].range.location + 1, in: found) == here.id)
    #expect(ReadingMarks.note(at: 0, in: found) == nil)
  }

  @Test func theReadingPlaceIsTheLineAtTheTopOfTheScreenAndComesBackThere() throws {
    let offset = (Self.text as NSString).range(of: "第二段落").location + 2
    let place = try #require(ReadingMarks.place(at: offset, of: Self.item, in: Self.text))
    #expect(
      ReadingMarks.offset(of: place, of: Self.item, in: Self.text) == (Self.text as NSString).range(of: "第二段落").location
    )
    #expect(ReadingMarks.offset(of: place, of: EntityID(), in: Self.text) == nil)
  }

  @Test func aHighlightIsTheWordsChosenWithTheirContext() throws {
    let range = (Self.text as NSString).range(of: "关进 chroot")
    let add = try #require(ReadingMarks.highlight(range, of: Self.item, in: Self.text))
    #expect(add.excerpt == "关进 chroot")
    guard case .item(Self.item, .quote(let quote)) = add.locator else {
      Issue.record("not a quote in the item")
      return
    }
    #expect(quote.before?.hasSuffix("\njailer 把进程") == true)
    #expect(quote.before?.count == TextQuote.contextLength)
  }

  @Test func thePicturesAnArticleShowsAreFetchedForReadingOffline() {
    #expect(
      Downloads.pictures(in: "a ![x](images/a.png) b\n\n![y](https://e.com/b.png)\n\n![z](c.png)") == [
        "images/a.png", "c.png",
      ])
  }
}
