import Foundation
import LociReaderKit
import Testing

@MainActor
struct BookFilesTests {
  @Test func filesAChapterUsesAreFoundBesideIt() {
    let page = Data(
      #"<link href="../css/a.css"/><img src="images/x%20y.png"/><a href="c3.xhtml#n">x</a><a href="https://e.com/a.png">"#
        .utf8)

    #expect(BookFiles.references(in: page, of: "OPS/text/c2.xhtml") == ["OPS/css/a.css", "OPS/text/images/x y.png"])
  }

  @Test func thePagerTravelsWithTheKit() {
    #expect(BookFiles.pagerScript?.contains("function pathOf") == true)
  }
}
