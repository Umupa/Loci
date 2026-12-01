import XCTest

/// Pushes from the Mac, sealed for this phone and delivered by `script/ios-e2e` with `simctl push`, so the
/// notification service extension really opens them. Loci is in the background, where banners show.
final class PushTests: ScenarioCase {
  var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

  override func setUpWithError() throws {
    try super.setUpWithError()
    try launchPaired()
  }

  func test1_IP_S60_thePhoneGivesTheMacItsPushToken() throws {
    try harness.wait(for: "push-registrations", within: 60) { ($0 as? [String])?.isEmpty == false ? true : nil }
  }

  func test2_IP_S61_S65_aNewCardShowsItsWordsOpenedOnThePhone() throws {
    try waitForPushes()
    XCUIDevice.shared.press(.home)

    let card = try addCard("banner")

    let banner = try opened(card)
    XCTAssertTrue(banner.label.contains(Seed.companion), "the title is not the companion's name: \(banner.label)")
  }

  func test3_IP_S65_aChangedPushShowsOnlyThePlaceholder() throws {
    try waitForPushes()
    XCUIDevice.shared.press(.home)
    _ = try opened(try addCard("genuine"))

    try harness.send("tamper-next-push")
    let card = try addCard("tampered")

    XCTAssertNotNil(see(notification: "Loci 有一条新消息"))
    XCTAssertFalse(notification(containing: card).exists, "a changed push was opened")
  }

  func test4_IP_S62_laterOnANotificationReachesTheMac() throws {
    try waitForPushes()
    XCUIDevice.shared.press(.home)
    let card = try addCard("later")
    let banner = try opened(card)

    banner.press(forDuration: 1.5)
    let later = springboard.buttons["稍后"].firstMatch
    XCTAssertTrue(later.waitForExistence(timeout: 10), "no 稍后 on the notification")
    later.tap()

    try harness.wait(for: "cards", within: 30) { cards in
      let found = (cards as? [[String: Any]])?.first { $0["what"] as? String == card }
      return (found?["place"] as? [String: Any])?["later"] != nil ? true : nil
    }
  }

  func test5_IP_S66_aMacFromBeforePushesIsNotAskedAndAllElseGoesOn() throws {
    try waitForPushes()
    try harness.send("go-online", ["older": true])
    app.terminate()
    app.launch()

    see(Seed.homePanel, within: 30)
    let card = try addCard("older Mac")
    see(card, within: 30)
    let deadline = Date().addingTimeInterval(20)
    while Date() < deadline {
      let registered = try harness.send("push-registrations") as? [String] ?? []
      XCTAssertTrue(registered.isEmpty, "the phone registered with a Mac that does not know registration")
      Thread.sleep(forTimeInterval: 1)
    }
    XCTAssertFalse(
      app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "需要更新")).firstMatch
        .exists, "the phone told the person about the older Mac")
  }

  /// The notification of the card `what`, opened by the service extension. The simulator hands a push from
  /// `simctl push` straight to the home screen without running the extension, so there only the placeholder
  /// shows; then the test is skipped, saying so, rather than passed or failed on something it cannot see.
  private func opened(_ what: String) throws -> XCUIElement {
    if let banner = see(notification: what) { return banner }
    if notification(containing: "Loci 有一条新消息").exists {
      throw XCTSkip("the simulator does not run the notification service extension for simctl push")
    }
    throw HarnessError("no notification came for \(what)")
  }

  private func waitForPushes() throws {
    try harness.wait(for: "push-registrations", within: 60) { ($0 as? [String])?.isEmpty == false ? true : nil }
  }

  private func addCard(_ name: String) throws -> String {
    let what = "推送 \(name) \(Int(Date().timeIntervalSince1970) % 100_000)"
    try harness.send("add-card", ["what": what, "question": "要看看 \(name) 吗？"])
    return what
  }

  private func notification(containing text: String) -> XCUIElement {
    springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
  }

  /// Waits for a notification with `text`, as a banner or, once banners are gone, in Notification Center.
  private func see(notification text: String, within timeout: TimeInterval = 40) -> XCUIElement? {
    let found = notification(containing: text)
    if found.waitForExistence(timeout: timeout) { return found }
    springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.005))
      .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.7)))
    if found.waitForExistence(timeout: 5) { return found }
    let tree = XCTAttachment(string: springboard.debugDescription)
    tree.name = "springboard"
    tree.lifetime = .keepAlways
    add(tree)
    print("SPRINGBOARD\n" + springboard.debugDescription)
    return nil
  }
}
