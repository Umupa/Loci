import CoreGraphics
import Testing

@testable import LociUI

/// E-S18: the scroller beside an episode's transcript and chapters.
@MainActor
struct ScrollRailTests {
  @Test func aColumnThatFitsOnItsPageHasNoThumb() {
    #expect(ScrollRail.thumb(offset: 0, visible: 600, content: 600, height: 500) == nil)
  }

  @Test func theThumbIsAsLongAsThePagesShareAndStandsWhereTheColumnIsScrolled() {
    #expect(ScrollRail.thumb(offset: 0, visible: 500, content: 2000, height: 400) == 0...100)
    #expect(ScrollRail.thumb(offset: 1500, visible: 500, content: 2000, height: 400) == 300...400)
    #expect(ScrollRail.thumb(offset: 750, visible: 500, content: 2000, height: 400) == 150...250)
  }

  @Test func theThumbOfAVeryLongColumnStaysLongEnoughToGrab() throws {
    let thumb = try #require(ScrollRail.thumb(offset: 0, visible: 500, content: 500_000, height: 400))
    #expect(thumb.upperBound - thumb.lowerBound == ScrollRail.minimumThumb)
  }

  @Test func draggingTheThumbToTheFootScrollsToTheEnd() {
    let end = ScrollRail.offset(thumbTop: 300, thumbLength: 100, visible: 500, content: 2000, height: 400)
    #expect(end == 1500)
    #expect(ScrollRail.offset(thumbTop: -40, thumbLength: 100, visible: 500, content: 2000, height: 400) == 0)
  }
}
