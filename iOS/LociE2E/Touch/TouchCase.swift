import XCTest

/// A scenario played with the fingers: slides, long presses, pulls and drags on the real app. Each test starts
/// with the Mac online and the app paired on its library.
class TouchCase: ScenarioCase {
  override func setUpWithError() throws {
    try super.setUpWithError()
    try harness.send("go-online")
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
  /// lazy page are only there once scrolled near, so it scrolls down until the element turns up, and back up when
  /// the phone has put it higher.
  @discardableResult
  func reveal(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
    let screen = app.frame
    for attempt in 0..<24 {
      if element.waitForExistence(timeout: 1) {
        let frame = element.frame
        if canTap(element), frame.minY > screen.height * 0.18, frame.maxY < screen.height * 0.78 { return element }
        scroll(down: frame.midY > screen.height * 0.5)
      } else {
        scroll(down: attempt < 12)
      }
    }
    XCTAssertTrue(canTap(element), "could not bring \(element) into view", file: file, line: line)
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
        withVelocity: 200, thenHoldForDuration: 0.5)
    }
  }

  /// Drags the page up to see what is further down, or down to see what is above.
  func scroll(down: Bool) {
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: down ? 0.7 : 0.35))
    start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: down ? -260 : 260)))
  }

  /// The element labelled exactly `text` that is on the screen now.
  func onScreen(
    _ text: String, within timeout: TimeInterval = 15, file: StaticString = #filePath,
    line: UInt = #line
  ) -> XCUIElement {
    let all = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", text))
    var found: XCUIElement?
    _ = waitUntil(within: timeout) {
      found = all.allElementsBoundByIndex.first { self.canTap($0) }
      return found != nil
    }
    XCTAssertNotNil(found, "\(text) is not on screen", file: file, line: line)
    return found ?? all.firstMatch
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
}
