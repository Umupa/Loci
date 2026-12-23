import XCTest

/// One scenario of `docs/features.md` played on the real app. Names read `test_IP_S<n>_<what happens>`, so the
/// script can say which scenarios passed; a number before `_IP` only orders the tests of a class. Each test
/// starts with the Mac online, whatever the test before it left, and leaves a picture of the screen as it ended.
class ScenarioCase: XCTestCase {
  var harness: Harness!
  var app: XCUIApplication!

  override func setUpWithError() throws {
    continueAfterFailure = false
    harness = try Harness.current
    try harness.send("go-online")
    app = XCUIApplication()
    app.launchArguments = [
      "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-AppleKeyboards", "(en_US@sw=QWERTY;hw=Automatic)",
    ]
    addUIInterruptionMonitor(withDescription: "system alert") { alert in
      SystemAlert.allow(alert)
    }
  }

  override func tearDownWithError() throws {
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }

  /// Launches the app and, when it is not paired yet, pairs it with a fresh invite from the Mac.
  func launchPaired() throws {
    app.launch()
    let pasteButton = app.buttons["粘贴邀请链接"]
    let library = app.staticTexts[Seed.libraryTitle]
    _ = library.waitForExistence(timeout: 15) || pasteButton.exists
    if !library.exists, pasteButton.exists {
      try paste(try harness.send("invite") as? String ?? "")
    }
    XCTAssertTrue(library.waitForExistence(timeout: 30), "library never showed after pairing")
    SystemAlert.allowIfShown(in: app, within: 5)
  }

  /// Copies `text` and taps 「粘贴邀请链接」, allowing the paste when the system asks.
  func paste(_ text: String) throws {
    try harness.copy(text)
    app.buttons["粘贴邀请链接"].tap()
    SystemAlert.allowIfShown(in: app)
  }

  /// Taps the one of these elements that is on screen.
  func tapVisible(
    _ query: XCUIElementQuery, within timeout: TimeInterval = 5, file: StaticString = #filePath,
    line: UInt = #line
  ) {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if let element = query.allElementsBoundByIndex.first(where: canTap) { return element.tap() }
      Thread.sleep(forTimeInterval: 0.2)
    }
    keepTree()
    XCTFail("nothing to tap among \(query)", file: file, line: line)
  }

  /// Keeps the app's element tree with the test's results, for seeing why something was not found.
  func keepTree(_ name: String = "tree") {
    let tree = XCTAttachment(string: app.debugDescription)
    tree.name = name
    tree.lifetime = .keepAlways
    add(tree)
  }

  /// Whether the element is on the screen now: the middle of its frame lies in the app's window. The frame is
  /// read from a snapshot, which an element gone or moving makes `nil` instead of failing the test.
  func inView(_ element: XCUIElement) -> Bool {
    guard let frame = MainActor.assumeIsolated({ try? element.snapshot().frame }), !frame.isEmpty else { return false }
    return app.frame.contains(CGPoint(x: frame.midX, y: frame.midY))
  }

  /// Whether a tap would land on the element. XCTest cannot tell for an element with no point on screen, such as
  /// one sliding in, and fails the test when asked, so only an element in view is asked.
  func canTap(_ element: XCUIElement) -> Bool {
    inView(element) && element.isHittable
  }

  /// Waits until an element whose label contains `text` is on screen, and gives it; of several, the one in
  /// view. One that exists only out of view counts once the wait is over.
  @discardableResult
  func see(_ text: String, within timeout: TimeInterval = 20, file: StaticString = #filePath, line: UInt = #line)
    -> XCUIElement
  {
    let matches = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text))
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if let shown = matches.allElementsBoundByIndex.first(where: inView) { return shown }
      Thread.sleep(forTimeInterval: 0.3)
    }
    if matches.firstMatch.exists { return matches.firstMatch }
    keepTree()
    XCTFail("never saw \(text)", file: file, line: line)
    return matches.firstMatch
  }
}

extension XCTestCase {
  /// Waits until `condition` holds, checking a few times a second.
  func waitUntil(within timeout: TimeInterval = 10, _ condition: @escaping () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if condition() { return true }
      Thread.sleep(forTimeInterval: 0.2)
    }
    return condition()
  }
}

/// What the seed on the Mac (`HarnessSeed`) put there, as the app shows it.
enum Seed {
  static let mac = "Studio"
  static let libraryTitle = "资料库"
}

/// The system's own questions: allowing a paste and the like.
enum SystemAlert {
  static let allowing = ["允许粘贴", "Allow Paste", "允许", "Allow"]

  @discardableResult
  static func allow(_ alert: XCUIElement) -> Bool {
    for title in allowing where alert.buttons[title].exists {
      alert.buttons[title].tap()
      return true
    }
    return false
  }

  /// Answers a question shown over the app, by the app or by the home screen, if one comes within a moment.
  static func allowIfShown(in app: XCUIApplication, within timeout: TimeInterval = 3) {
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      for alert in [app.alerts.firstMatch, springboard.alerts.firstMatch] where alert.exists {
        if allow(alert) { return }
      }
      Thread.sleep(forTimeInterval: 0.2)
    }
  }
}
