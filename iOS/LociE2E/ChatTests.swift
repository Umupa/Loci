import XCTest

/// Talking to the companion on the Mac from the phone: what is sent and answered is the Mac's conversation.
final class ChatTests: ScenarioCase {
  override func setUpWithError() throws {
    try super.setUpWithError()
    try launchPaired()
  }

  func test_IP_S2_S10_aMessageSentFromHomeIsAnsweredInTheChat() throws {
    write("今天先做哪件？")

    see("好的，我记下了。")
    XCTAssertTrue(app.buttons["聊天"].firstMatch.isSelected)
    try harness.wait(for: "conversation") { json($0).contains("今天先做哪件？") && json($0).contains("好的，我记下了。") ? true : nil }
  }

  func test_IP_S10_aReplyLeftMidwayIsWholeWhenTheAppComesBack() throws {
    turn(to: "聊天")
    write("慢慢说说冷启动")
    see("第一句")

    XCUIDevice.shared.press(.home)
    try harness.wait(for: "conversation", within: 30) { json($0).contains("第四句") ? true : nil }
    app.activate()

    see("第四句", within: 30)
    see("第二句")
  }

  func test_IP_S9_askingAboutARowQuotesItAboveTheQuestion() throws {
    let row = see("#2391 按节点池限制并发快照")
    row.press(forDuration: 1.0)
    tapVisible(app.buttons.matching(identifier: "问 \(Seed.companion)"))

    see("#2391 按节点池限制并发快照")
    XCTAssertTrue(app.buttons["去掉引用"].waitForExistence(timeout: 5))
    write("这条要紧吗？")

    try harness.wait(for: "conversation") { said in
      json(said).contains("这条要紧吗？") && json(said).contains("#2391 按节点池限制并发快照") ? true : nil
    }
    see("好的，我记下了。")
  }
}
