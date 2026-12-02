import Foundation
import LociModel
import Testing

@testable import LociMobileUI

struct ReadingStatusTests {
  private static func article() throws -> Item { try Item(id: EntityID(), kind: .article, title: "沙箱的冷启动") }

  @Test func theReaderWaitsForTheTextBeforeSayingAnything() {
    #expect(ReadingStatus(nil) == .waiting)
  }

  @Test func anArticleWithItsTextIsRead() throws {
    let page = ItemPage(item: try Self.article(), text: "第 1 段")
    #expect(ReadingStatus(.value(page)) == .text("第 1 段"))
  }

  @Test func anArticleNeverSeenWithTheMacOfflineSaysTheMacIsOffline() {
    #expect(ReadingStatus(.unavailable(.offline)) == .unreachable(.offline))
  }

  @Test func anArticleTheMacHasNoTextForYetSaysSoInsteadOfABlankPage() throws {
    let page = ItemPage(item: try Self.article(), text: nil)
    #expect(ReadingStatus(.value(page)) == .unreachable(.noText))
    #expect(ReadingStatus(.unavailable(.notFound("x"))) == .unreachable(.failed))
  }
}
