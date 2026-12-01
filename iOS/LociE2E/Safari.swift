import XCTest

/// Sharing to Loci from Safari, as a person does: open a page, share it or what it shares, pick Loci, and the
/// card the share extension shows is then over Safari.
extension ScenarioCase {
  var safari: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.mobilesafari") }

  /// Opens `address` in Safari and waits until the page shows `text`.
  func openInSafari(_ address: String, showing text: String, file: StaticString = #filePath, line: UInt = #line) {
    XCUIDevice.shared.system.open(URL(string: address)!)
    XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 20), "Safari did not open", file: file, line: line)
    XCTAssertTrue(
      safariShows(text).waitForExistence(timeout: 30), "the page did not load", file: file, line: line)
  }

  /// A page served to the simulator from the run's folder; gives its address.
  func page(_ name: String, body: String) throws -> String {
    let web = harness.root.appending(path: "web")
    let html = """
      <!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">
      <body style="font: 22px -apple-system; padding: 24px">\(body)</body>
      """
    try Data(html.utf8).write(to: web.appending(path: "\(name).html"))
    let port = try String(contentsOf: harness.root.appending(path: "web-port"), encoding: .utf8)
    return "http://127.0.0.1:\(port)/\(name).html"
  }

  /// A page whose one button shares `text` through the page's own share, as a web page shares a passage.
  func pageSharing(_ text: String) throws -> String {
    try page(
      "text-\(Int(Date().timeIntervalSince1970 * 1000))",
      body: """
        <p id="passage">\(text)</p>
        <button style="font-size: 28px" onclick="navigator.share({ text: document.getElementById('passage').textContent })">分享这段文字</button>
        """)
  }

  /// Opens the share sheet for the page in Safari and picks Loci in it.
  func shareThePageToLoci() throws {
    try openShareSheet()
    try pickLoci()
  }

  /// Taps the page's button that shares a passage and picks Loci in the sheet it opens.
  func shareThePassageToLoci() throws {
    let button = safari.buttons["分享这段文字"]
    XCTAssertTrue(button.waitForExistence(timeout: 10), "no 分享这段文字 on the page")
    button.tap()
    try pickLoci()
  }

  /// Something on the card or the page shown in Safari, by the words in its label.
  func safariShows(_ text: String) -> XCUIElement {
    safari.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
  }

  private func pickLoci() throws {
    let loci = safari.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Loci")).firstMatch
    guard loci.waitForExistence(timeout: 10) else {
      keepSafariTree()
      throw HarnessError("Loci is not in the share sheet")
    }
    loci.tap()
  }

  /// Safari's share button: on the toolbar, or in its page menu.
  private func openShareSheet() throws {
    let share = safari.buttons["ShareButton"]
    if !share.waitForExistence(timeout: 5) {
      let menu = safari.buttons["MoreMenuButton"]
      if menu.waitForExistence(timeout: 5) { menu.tap() }
    }
    guard share.waitForExistence(timeout: 5) else {
      keepSafariTree()
      throw HarnessError("no share button in Safari")
    }
    share.tap()
  }

  private func keepSafariTree() {
    let tree = XCTAttachment(string: safari.debugDescription)
    tree.name = "safari"
    tree.lifetime = .keepAlways
    add(tree)
  }
}
