import Foundation
import LociModel
import Testing

@testable import LociMobileUI

struct PanelRowTests {
  @Test func linesThePersonHidAreLeftOutAndPinnedOnesComeFirst() {
    let lines = ["一", "二", "三"].map { PanelListItem(title: $0) }
    let marks = [
      PanelLineKey(lines[1]): PanelLineMark(hidden: true), PanelLineKey(lines[2]): PanelLineMark(pinned: true),
    ]
    #expect(MarkedLines(lines, marks: marks).shown.map(\.line.title) == ["三", "一"])
  }

  @Test func aChartRowReadsItsNumbersFromTheSourceOfItsHome() throws {
    let price = try #require(SourceField("hold.hs300.price"))
    let project = Home.project(EntityID())
    let readings = PanelReadings([
      SourceKey(project, "hold"): SourceSnapshot(
        fetched: Timestamp(Date()), records: ["hs300": ["price": .number(3912.4)]])
    ])
    #expect(PanelContext(home: project, readings: readings).number(.field(price)) == 3912.4)
    #expect(PanelContext(home: .chat, readings: readings).number(.field(price)) == nil)
  }

  @Test func changesAreSignedWithATrueMinus() {
    #expect(Figures.change(0.0112) == "+1.12%")
    #expect(Figures.change(-0.0048) == "−0.48%")
    #expect(Figures.change(nil) == "—")
  }

  @Test func heatTilesTakeAreaInProportionToTheirWeight() {
    let tiles = HeatLayout.tiles([3, 1], in: CGSize(width: 400, height: 100))
    let areas = tiles.map { $0.width * $0.height }
    #expect(abs(areas[0] - 30_000) < 1)
    #expect(abs(areas[1] - 10_000) < 1)
  }

  @Test func aHeatTileShowsAsMuchAsItHasRoomFor() {
    #expect(HeatRow.Words(CGSize(width: 90, height: 60)) == .codeAndChange)
    #expect(HeatRow.Words(CGSize(width: 40, height: 24)) == .code)
    #expect(HeatRow.Words(CGSize(width: 18, height: 40)) == .none)
  }

  @Test func aReplysDocumentAndLinksOnTheirOwnLinesBecomeCards() throws {
    let pieces = ReplyPiece.pieces(
      in: "看这个\n\nhttps://github.com/a/b\n\n```loci-doc\n# 计划\n先读\n```\n就这样")
    let link = try #require(URL(string: "https://github.com/a/b"))
    #expect(
      pieces == [
        .words("看这个"), .links([link]), .document(ReplyDocument(block: "# 计划\n先读")), .words("就这样"),
      ])
  }

  @Test func aSentenceBoldsWhatMatters() {
    #expect(
      BoldSpans("**红利低波**回到均线上方").spans == [
        BoldSpans.Span(text: "红利低波", bold: true), BoldSpans.Span(text: "回到均线上方", bold: false),
      ])
  }
}
