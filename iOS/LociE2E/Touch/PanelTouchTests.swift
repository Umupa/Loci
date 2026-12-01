import XCTest

/// A panel on its card and full screen: folded when tall, every kind of row drawn, grown out of the card and
/// shrunk back into it, its chart read under the finger.
final class PanelTouchTests: TouchCase {
  private let kinds = "每一种行"

  func test_IP_S6_aTallPanelIsFoldedOnItsCard() throws {
    let title = reveal(kinds)
    let below = ["滑一滑", "几条消息", "今天", "沙箱雷达", "沙箱赛道"].map { app.staticTexts[$0] }
    var next: CGFloat?
    XCTAssertTrue(
      waitUntil {
        next = below.filter { $0.exists }.map { $0.frame.minY }.filter { $0 > title.frame.minY }.min()
        return next != nil
      }, "the next card comes into view")

    XCTAssertLessThan((next ?? .infinity) - title.frame.minY, 560, "the card stops near 440 points of rows")
  }

  func test_IP_S5_S19_everyKindOfRowIsDrawnInThePanelOpenedFullScreen() throws {
    expand(kinds)

    for words in ["组合今天", "持仓", "走势", "红利低波回到 5 日均线上方", "银行", "沪深300", "PE 分位", "现金", "地产", "513100"] {
      XCTAssertTrue(
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
          .waitForExistence(timeout: 5), "no row shows \(words)")
    }
  }

  func test_IP_S5_theSegmentsOfAPagedPanelTurnItsPages() throws {
    reveal("沙箱赛道")
    see("两天连发两版")
    let second = app.buttons["E2B"].firstMatch
    XCTAssertTrue(second.waitForExistence(timeout: 10))

    second.tap()

    see("公开了")
    XCTAssertTrue(waitUntil { second.isSelected })
  }

  func test_IP_S6_aPanelBeingRefreshedTurnsASmallSpinnerByItsTitle() throws {
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.2))
    start.press(
      forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 420)), withVelocity: 600,
      thenHoldForDuration: 0.5)

    try harness.wait(for: "column", within: 90) { column in
      ((column as? [String: Any])?["refreshing"] as? [String] ?? []).contains("kinds") ? true : nil
    }
    let title = reveal(kinds)
    XCTAssertTrue(waitUntil(within: 15) { self.spinner(beside: title) }, "a spinner turns by the title")
  }

  private func spinner(beside title: XCUIElement) -> Bool {
    app.activityIndicators.allElementsBoundByIndex.contains { abs($0.frame.midY - title.frame.midY) < 20 }
  }

  func test_IP_S19_theButtonAtTheTopShrinksThePanelBackIntoItsCard() throws {
    let before = reveal(kinds).frame
    expand(kinds)

    let fold = app.buttons["收起"].firstMatch
    fold.tap()

    XCTAssertTrue(waitUntil { !fold.exists })
    let after = app.staticTexts[kinds].frame
    XCTAssertEqual(after.minY, before.minY, accuracy: 4, "the card is where it was")
  }

  func test_IP_S19_theSpansBelowTheChartSwitchIt() throws {
    expand(kinds)
    let month = app.buttons["1M"].firstMatch
    XCTAssertTrue(month.waitForExistence(timeout: 10))

    month.tap()

    XCTAssertTrue(waitUntil { month.isSelected })
  }

  func test_IP_S7_holdingTheChartReadsAPointAndLettingGoGoesBackToTheLatest() throws {
    expand(kinds)
    let latest = app.staticTexts["1.284"].firstMatch
    XCTAssertTrue(latest.waitForExistence(timeout: 10))
    let chartTop = latest.frame.maxY + 40
    let point = app.coordinate(withNormalizedOffset: .zero).withOffset(
      CGVector(dx: app.frame.width * 0.3, dy: chartTop))

    point.press(
      forDuration: 0.3, thenDragTo: point.withOffset(CGVector(dx: 40, dy: 0)), withVelocity: 60,
      thenHoldForDuration: 0.1)

    XCTAssertTrue(waitUntil { latest.exists }, "letting go shows the latest value again")
  }
}
