import XCTest

/// The deck of next-up cards at the top of home: what is done with a card on the phone is done on the Mac.
final class DeckTests: ScenarioCase {
  override func setUpWithError() throws {
    try super.setUpWithError()
    try launchPaired()
  }

  func test_IP_S4_startingAQuestionCardAsksItInTheChat() throws {
    let card = try addCard("start")
    see(card.what)

    tapVisible(app.buttons.matching(identifier: "开始"))

    see(card.question)
    try waitForPlace(of: card.key) { $0 == "started" || $0 == "starting" }
  }

  func test_IP_S23_puttingACardOffAnHourReachesTheMac() throws {
    let card = try addCard("later")
    see(card.what).press(forDuration: 1.0)

    app.buttons["稍后"].firstMatch.tap()
    app.buttons["一小时后"].firstMatch.tap()

    see("到时候再拿出来")
    try waitForPlace(of: card.key) { $0 == "later" }
  }

  func test_IP_S23_decliningACardReachesTheMac() throws {
    let card = try addCard("decline")
    see(card.what).press(forDuration: 1.0)

    app.buttons["不要"].firstMatch.tap()

    see("这一条不会再出现")
    try waitForPlace(of: card.key) { $0 == "declined" }
  }

  /// A new question card on the Mac, newest so on top of the deck.
  private func addCard(_ name: String) throws -> (what: String, question: String, key: String) {
    let stamp = Int(Date().timeIntervalSince1970) % 100_000
    let what = "卡片 \(name) \(stamp)"
    let question = "要处理 \(name) \(stamp) 吗？"
    let card = try harness.send("add-card", ["what": what, "question": question]) as? [String: Any]
    return (what, question, card?["key"] as? String ?? "")
  }

  /// Waits until the Mac's card with `key` is in a place whose name passes `match`.
  private func waitForPlace(of key: String, _ match: @escaping (String) -> Bool) throws {
    try harness.wait(for: "cards") { cards in
      let card = (cards as? [[String: Any]])?.first { $0["key"] as? String == key }
      let place = (card?["place"] as? [String: Any])?.keys.first ?? ""
      return match(place) ? place : nil
    }
  }
}
