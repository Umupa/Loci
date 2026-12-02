import Foundation
import LociModel
import Testing

@testable import LociMobileUI

struct LibraryShelfTests {
  static func item(_ kind: Item.Kind, _ title: String) throws -> Item {
    try Item(id: EntityID(), kind: kind, title: title)
  }

  @Test func theShelvesKeepArticlesWithPapersAndLeaveVideosOnTheMac() throws {
    let items = try [
      Self.item(.article, "a"), Self.item(.paper, "p"), Self.item(.audio(duration: nil), "e"), Self.item(.book, "b"),
      Self.item(.video(duration: nil), "v"),
    ]
    #expect(LibraryShelf.all.shown(items).map(\.title) == ["a", "p", "e", "b"])
    #expect(LibraryShelf.articles.shown(items).map(\.title) == ["a", "p"])
    #expect(LibraryShelf.podcasts.shown(items).map(\.title) == ["e"])
    #expect(LibraryShelf.books.shown(items).map(\.title) == ["b"])
  }

  @Test func eachKindOpensItsOwnWay() throws {
    let article = try Self.item(.article, "a")
    let episode = try Self.item(.audio(duration: .seconds(60)), "e")
    let book = try Self.item(.book, "b")
    #expect(Opening(article) == .read(article, at: nil))
    #expect(Opening(episode) == .listen(episode, at: nil))
    #expect(Opening(book) == .page(book, at: nil))
    #expect(Opening(try Self.item(.video(duration: nil), "v")) == nil)
  }

  @Test func aPaperOpensAsItsPDF() throws {
    let paper = try Self.item(.paper, "p")
    #expect(Opening(paper) == .pdf(paper))
    #expect(Opening(paper, at: .item(paper.id, .whole)) == .pdf(paper))
  }

  @Test func aSearchHitOpensItsItemAtWhatItFound() throws {
    let article = try Self.item(.article, "a")
    let quote = try TextQuote("jailer")
    let place = Locator.item(article.id, .quote(quote))
    let inText = SearchHit(target: .item(article.id), field: .body, snippet: "jailer", locator: place)
    let inNote = SearchHit(target: .note(EntityID(), on: .item(article.id)), field: .note, snippet: "j", locator: place)
    let elsewhere = SearchHit(target: .item(EntityID()), field: .title, snippet: "x", locator: nil)

    #expect(Opening(inText, in: [article]) == .read(article, at: place))
    #expect(Opening(inNote, in: [article]) == .read(article, at: place))
    #expect(Opening(elsewhere, in: [article]) == nil)
  }

  @Test func aSearchHitInAPaperOpensItsPDFFromTheFirstPage() throws {
    let paper = try Self.item(.paper, "p")
    let place = Locator.item(paper.id, .quote(try TextQuote("jailer")))
    let hit = SearchHit(target: .item(paper.id), field: .body, snippet: "jailer", locator: place)

    #expect(Opening(paper, at: place) == .pdf(paper))
    #expect(Opening(hit, in: [paper]) == .pdf(paper))
  }
}
