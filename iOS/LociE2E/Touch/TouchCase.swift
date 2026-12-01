import XCTest

/// A scenario played with the fingers: slides, long presses, pulls and drags on the real app. Each test starts
/// with the Mac online and the touch panels as `TouchSeed` first wrote them there.
class TouchCase: ScenarioCase {
  override func setUpWithError() throws {
    try super.setUpWithError()
    try harness.send("go-online")
    try harness.send("plant-touch")
    try launchPaired()
  }

  /// The element whose label is exactly `text`, scrolled up into view.
  @discardableResult
  func reveal(_ text: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
    reveal(
      app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", text)).firstMatch,
      file: file, line: line)
  }

  /// Scrolls the page until `element` sits in the middle part of the screen, where no glass covers it. Rows of a
  /// lazy page are only there once scrolled near, so it scrolls down until the element turns up.
  @discardableResult
  func reveal(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
    let screen = app.frame
    for _ in 0..<16 {
      if element.waitForExistence(timeout: 1) {
        let frame = element.frame
        if element.isHittable, frame.minY > screen.height * 0.18, frame.maxY < screen.height * 0.78 { return element }
        scroll(down: frame.midY > screen.height * 0.5)
      } else {
        scroll(down: true)
      }
    }
    XCTAssertTrue(element.exists && element.isHittable, "could not bring \(element) into view", file: file, line: line)
    return element
  }

  /// Scrolls in short held drags until the top of `element` is at `fraction` of the screen's height.
  func settle(_ element: XCUIElement, atTop fraction: CGFloat) {
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.6))
    for _ in 0..<10 {
      let off = element.frame.minY - app.frame.height * fraction
      guard abs(off) > 30 else { return }
      start.press(
        forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -max(min(off, 250), -250))),
        withVelocity: .default, thenHoldForDuration: 0.4)
    }
  }

  /// Drags the page up to see what is further down, or down to see what is above.
  func scroll(down: Bool) {
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: down ? 0.7 : 0.35))
    start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: down ? -260 : 260)))
  }

  /// The element labelled exactly `text` that is on the screen now, of all those the pages keep.
  func onScreen(
    _ text: String, within timeout: TimeInterval = 15, file: StaticString = #filePath,
    line: UInt = #line
  ) -> XCUIElement {
    let all = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", text))
    var found: XCUIElement?
    _ = waitUntil(within: timeout) {
      found = all.allElementsBoundByIndex.first { element in
        element.isHittable && self.app.frame.contains(CGPoint(x: element.frame.midX, y: element.frame.midY))
      }
      return found != nil
    }
    XCTAssertNotNil(found, "\(text) is not on screen", file: file, line: line)
    return found ?? all.firstMatch
  }

  /// Types `text` into the composer on screen and taps 「发送」.
  func send(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
    guard let field = composer() else { return XCTFail("no composer", file: file, line: line) }
    field.tap()
    type(text, into: field)
    tapVisible(app.buttons.matching(identifier: "发送"), file: file, line: line)
  }

  /// The text field that has the keyboard now.
  var focusedField: XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
  }

  /// Types into `field`, first putting away the tip the keyboard shows the first time it comes up.
  func type(_ text: String, into field: XCUIElement) {
    let tip = app.keyboards.buttons["Continue"]
    if tip.waitForExistence(timeout: 1) { tip.tap() }
    field.typeText(text)
  }

  /// Slides `element` sideways by `points`, starting from its middle, and lets go.
  func slide(_ element: XCUIElement, by points: CGFloat) {
    let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    start.press(
      forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: points, dy: 0)), withVelocity: 300,
      thenHoldForDuration: 0.1)
  }

  /// The tab named `name` of the capsule in the bar at the top; cards lower down may carry the same word.
  func tab(_ name: String) -> XCUIElement {
    let top = app.frame.height * 0.12
    return app.buttons.matching(identifier: name).allElementsBoundByIndex.first { $0.frame.midY < top && $0.isHittable }
      ?? app.buttons[name].firstMatch
  }

  /// Waits until the item `id` of the touch panel `panel`, as the Mac has it, passes `match`.
  func waitForItem(
    _ id: String, in panel: String = "swipes", within timeout: TimeInterval = 20,
    _ match: @escaping ([String: Any]) -> Bool
  ) throws {
    try harness.wait(for: "panels", within: timeout) { panels in
      HomeTests.item(id, in: panel, of: panels).flatMap { match($0) ? true : nil }
    }
  }

  /// The Mac's item `id` of `panel` now.
  func item(_ id: String, in panel: String = "swipes") throws -> [String: Any] {
    try XCTUnwrap(HomeTests.item(id, in: panel, of: try harness.send("panels")))
  }

  /// Waits until the Mac has the person's mark on the line `title` of the touch panel of lines with `flag` set.
  func waitForMark(of title: String, _ flag: String) throws {
    try harness.wait(for: "column") { column in
      let marks = (column as? [String: Any])?["marks"] as? [String: [String: [String: Any]]]
      return marks?["lines"]?[title]?[flag] as? Bool == true ? true : nil
    }
  }

  /// Opens the panel titled `title` full screen with the button at its card's top right.
  func expand(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
    let heading = reveal(title, file: file, line: line)
    let open = app.buttons.matching(identifier: "展开").allElementsBoundByIndex
      .min { abs($0.frame.midY - heading.frame.midY) < abs($1.frame.midY - heading.frame.midY) }
    XCTAssertNotNil(open, "no button opens \(title)", file: file, line: line)
    open?.tap()
    XCTAssertTrue(app.buttons["收起"].firstMatch.waitForExistence(timeout: 10), file: file, line: line)
  }
}
