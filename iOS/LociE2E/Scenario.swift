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
    let home = app.staticTexts[Seed.homePanel]
    _ = home.waitForExistence(timeout: 15) || pasteButton.exists
    if !home.exists, pasteButton.exists {
      try paste(try harness.send("invite") as? String ?? "")
    }
    XCTAssertTrue(home.waitForExistence(timeout: 30), "home never showed the Mac's panels")
    SystemAlert.allowIfShown(in: app, within: 5)
  }

  /// Copies `text` and taps 「粘贴邀请链接」, allowing the paste when the system asks.
  func paste(_ text: String) throws {
    try harness.copy(text)
    app.buttons["粘贴邀请链接"].tap()
    SystemAlert.allowIfShown(in: app)
  }

  /// The floating field at the foot of the pages: 「给 <伙伴名> 发消息」 or 「想让 <伙伴名> 盯着什么？」.
  func composer(within timeout: TimeInterval = 10) -> XCUIElement? {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      let fields =
        app.textFields.matching(Self.composerPlaceholder).allElementsBoundByIndex
        + app.textViews.matching(Self.composerPlaceholder).allElementsBoundByIndex
      if let field = fields.first(where: canTap) { return field }
      let focused = app.textFields.matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
      if focused.exists { return focused }
      Thread.sleep(forTimeInterval: 0.2)
    }
    return nil
  }

  /// The composer's prompt, which a reader hears as its label.
  private static var composerPlaceholder: NSPredicate {
    NSPredicate(format: "placeholderValue CONTAINS %@ OR label CONTAINS %@", Seed.companion, Seed.companion)
  }

  /// Types `text` into the composer and taps the send arrow, as a person does.
  func write(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
    guard let field = composer() else { return XCTFail("no composer", file: file, line: line) }
    if !field.hasFocus { field.tap() }
    app.typeText(text)
    tapVisible(app.buttons.matching(identifier: "发送"), file: file, line: line)
  }

  /// Taps the one of these elements that is on screen; the pages each keep their own copy of some controls.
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

  /// Turns to a page by its name in the bar of tabs: 「首页」「聊天」「资料」「项目」.
  func turn(to tab: String, file: StaticString = #filePath, line: UInt = #line) {
    let named = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", tab))
    let deadline = Date().addingTimeInterval(10)
    while Date() < deadline {
      if let bar = named.allElementsBoundByIndex.first(where: { canTap($0) && $0.frame.minY < 140 }) {
        bar.tap()
        if bar.isSelected || named.allElementsBoundByIndex.contains(where: { $0.isSelected }) { return }
      }
      Thread.sleep(forTimeInterval: 0.3)
    }
    XCTFail("could not turn to \(tab)", file: file, line: line)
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
  /// view, as pages beside the one shown keep theirs too. One that exists only out of view counts once the
  /// wait is over.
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

/// What the seed on the Mac (`HarnessSeed`) put there, as the app shows it.
enum Seed {
  static let companion = "阿岩"
  static let mac = "Studio"
  static let homePanel = "今天"
}

/// The system's own questions: allowing a paste, notifications, and the like.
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
