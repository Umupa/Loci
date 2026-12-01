import XCTest

/// A project opened from 「项目」: pushed in, gone back from by button or by the edge, its two halves.
final class ProjectTouchTests: TouchCase {
  private let project = "沙箱调研"

  func test_IP_S12_aProjectCardOpensItsPageWithItsPanelsAndCard() throws {
    openProject()

    see("调研发现")
    see("调研的下一步")
    XCTAssertTrue(tab("面板").isSelected)
  }

  func test_IP_S12_theBackButtonAndAnEdgeSwipeBothGoBack() throws {
    openProject()
    app.buttons["返回"].firstMatch.tap()
    XCTAssertTrue(waitUntil { self.tab("项目").isSelected && !self.app.staticTexts["调研发现"].exists })

    openProject()
    let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
    edge.press(
      forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: 240, dy: 0)), withVelocity: 800,
      thenHoldForDuration: 0)
    XCTAssertTrue(waitUntil { !self.app.staticTexts["调研发现"].exists }, "a swipe in from the left edge goes back")
  }

  func test_IP_S12_theTalkHalfSendsIntoTheProject() throws {
    openProject()
    tab("对话").tap()
    XCTAssertTrue(waitUntil { self.tab("对话").isSelected })

    send("项目里问一句")

    try harness.wait(for: "project-conversation") { json($0).contains("项目里问一句") ? true : nil }
    see("好的，我记下了。")
    let main = try harness.send("conversation")
    XCTAssertFalse(json(main).contains("项目里问一句"))
  }

  func test_IP_S12_swipingAcrossTheProjectTurnsBetweenItsHalves() throws {
    openProject()
    let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.6))
    from.press(
      forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -260, dy: 0)), withVelocity: 1_200,
      thenHoldForDuration: 0)

    XCTAssertTrue(waitUntil { self.tab("对话").isSelected })
  }

  private func openProject() {
    tab("项目").tap()
    XCTAssertTrue(waitUntil { self.tab("项目").isSelected })
    onScreen(project).tap()
    XCTAssertTrue(app.staticTexts["调研发现"].waitForExistence(timeout: 15))
  }
}
