import CoreGraphics
import Testing

@testable import LociUI

@Suite struct LayoutTests {
  /// The reading line along the top of the page stops where the card's corners curve away, and runs straight to a
  /// panel beside the text.
  @MainActor @Test func theReadingLineFollowsThePagesCorners() {
    let line = CGRect(x: 0, y: 0, width: 600, height: 2)
    let rounded = ReadingLineView.cardTop(of: line, roundsTrailing: true)
    #expect(!rounded.contains(CGPoint(x: 1, y: 1.5)))
    #expect(!rounded.contains(CGPoint(x: 599, y: 1.5)))
    #expect(rounded.contains(CGPoint(x: 300, y: 1.5)))
    let besidePanel = ReadingLineView.cardTop(of: line, roundsTrailing: false)
    #expect(!besidePanel.contains(CGPoint(x: 1, y: 1.5)))
    #expect(besidePanel.contains(CGPoint(x: 599, y: 1.5)))
  }

  @Test func aComfortableColumnKeepsItsMeasureInAWideWindow() {
    let width = Typography.readingWidth + 600
    #expect(ReadingWidth.comfortable.margin(in: width) == 300)
  }

  @Test func aWideColumnFillsTheSpaceBetweenThePanesUpToItsWidest() {
    #expect(ReadingWidth.full.margin(in: ReadingWidth.widest) == Spacing.xxl)
    #expect(ReadingWidth.full.margin(in: ReadingWidth.widest + 1_000) == 500)
  }

  @Test func bothColumnsKeepAMarginInANarrowWindow() {
    #expect(ReadingWidth.comfortable.margin(in: 300) == Spacing.xxl)
    #expect(ReadingWidth.full.margin(in: 300) == Spacing.xxl)
  }

  @Test func aDraggedPaneStopsAtItsNarrowestAndWidest() {
    let pane = PaneWidth.sidebar
    #expect(pane.clamped(0) == pane.range.lowerBound)
    #expect(pane.clamped(10_000) == pane.range.upperBound)
    #expect(pane.clamped(pane.ideal) == pane.ideal)
  }

  @Test func thePanelCanTakeAllButTheRoomTheTextNeeds() {
    let pane = PaneWidth.panel
    let window: CGFloat = 1_000
    let room: CGFloat = window - Size.readerMinimum
    #expect(pane.fitting(2_000, in: window) == room)
    #expect(pane.fitting(500, in: window) == 500)
  }

  @Test func aPanelInANarrowWindowKeepsItsNarrowestWidth() {
    let pane = PaneWidth.panel
    #expect(pane.fitting(500, in: 400) == pane.range.lowerBound)
  }

  @Test func theSidebarGrowsDraggedRightAndThePanelGrowsDraggedLeft() {
    #expect(PaneWidth.sidebar.width(from: 240, dragged: 20) == 260)
    #expect(PaneWidth.panel.width(from: 384, dragged: -20) == 404)
  }
}
