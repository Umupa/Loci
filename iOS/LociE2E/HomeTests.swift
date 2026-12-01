import XCTest

/// The home page as the Mac keeps it: panels and the deck, changed from either side.
final class HomeTests: ScenarioCase {
  override func setUpWithError() throws {
    try super.setUpWithError()
    try launchPaired()
  }

  func test_IP_S5_aPanelChangedOnTheMacChangesOnThePhone() throws {
    see("沙箱雷达")

    try harness.send(
      "save-panel",
      [
        "panel": [
          "name": "sandbox-radar", "title": "沙箱雷达", "sources": ["github.com"], "follow": "盯着 CubeSandbox 的新版本",
          "rows": [["row": "sentence", "text": "**v0.9.0** 刚刚发布。"]],
        ]
      ])

    see("v0.9.0")
  }

  func test_IP_S8_tickingAnItemReachesTheMac() throws {
    let circle = app.buttons["item.today.1"]
    XCTAssertTrue(circle.waitForExistence(timeout: 20))

    circle.tap()

    try harness.wait(for: "panels") { panels in Self.item("1", in: "today", of: panels)?["done"] as? Bool == true }
    XCTAssertEqual(circle.label, "取消勾选")
  }

  /// The item `id` of panel `panel`, from the Mac's reply to `panels`.
  static func item(_ id: String, in panel: String, of panels: Any) -> [String: Any]? {
    let found = (panels as? [[String: Any]])?.first { $0["name"] as? String == panel }
    let rows = found?["rows"] as? [[String: Any]] ?? []
    return rows.lazy.compactMap { $0["items"] as? [[String: Any]] }.joined().first { $0["id"] as? String == id }
  }
}
