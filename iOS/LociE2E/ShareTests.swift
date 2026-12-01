import XCTest

/// A link shared from Safari into Loci's share extension reaches the Mac's library without opening Loci.
final class ShareTests: ScenarioCase {
  var safari: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.mobilesafari") }

  override func setUpWithError() throws {
    try super.setUpWithError()
    try harness.send("go-online")
    try launchPaired()
  }

  func test_IP_S31_S33_aLinkSharedFromSafariIsInTheMacsLibrary() throws {
    let address = "https://example.com/?loci-e2e=\(Int(Date().timeIntervalSince1970))"
    XCUIDevice.shared.system.open(URL(string: address)!)
    XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 20), "Safari did not open")
    XCTAssertTrue(
      safari.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Example Domain")).firstMatch
        .waitForExistence(timeout: 30), "the page did not load")

    try openShareSheet()
    let loci = safari.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Loci")).firstMatch
    XCTAssertTrue(loci.waitForExistence(timeout: 10), "Loci is not in the share sheet")
    loci.tap()
    let save = safari.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "存进资料库")).firstMatch
    XCTAssertTrue(save.waitForExistence(timeout: 15), "no 存进资料库 on the card")
    save.tap()

    try harness.wait(for: "library", within: 40) { items in json(items).contains("loci-e2e=") ? true : nil }
  }

  /// Safari's share button: on the toolbar, or in its page menu.
  private func openShareSheet() throws {
    let share = safari.buttons["ShareButton"]
    if !share.waitForExistence(timeout: 5) {
      let menu = safari.buttons["MoreMenuButton"]
      if menu.waitForExistence(timeout: 5) { menu.tap() }
    }
    guard share.waitForExistence(timeout: 5) else {
      let tree = XCTAttachment(string: safari.debugDescription)
      tree.name = "safari"
      tree.lifetime = .keepAlways
      add(tree)
      throw HarnessError("no share button in Safari")
    }
    share.tap()
  }
}
