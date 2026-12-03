import Foundation
import LociModel
import Testing

@testable import LociAgents

/// Each agent's own way of being shown a picture beside the text.
struct PicturePromptTests {
  static let picture = AgentPicture(
    file: URL(filePath: "/Loci/agent/pictures/board.jpg"), mediaType: "image/jpeg", bytes: Data([1, 2, 3]))

  @Test func claudeCodeIsShownEachPictureInlineBeforeTheText() {
    let record = ClaudeCodeCommand.prompt("What is wrong here?", [Self.picture]).record(id: "1")

    #expect(
      record["message"]?["content"]
        == .array([
          .object([
            "type": .string("image"),
            "source": .object(["type": .string("base64"), "media_type": .string("image/jpeg"), "data": .string("AQID")]
            ),
          ]),
          .object(["type": .string("text"), "text": .string("What is wrong here?")]),
        ]))
  }

  @Test func codexReadsEachPictureFromItsPath() {
    #expect(
      CodexSession.input("What is wrong here?", pictures: [Self.picture])
        == .array([
          .object(["type": .string("localImage"), "path": .string("/Loci/agent/pictures/board.jpg")]),
          .object(["type": .string("text"), "text": .string("What is wrong here?")]),
        ]))
  }

  @Test func piTakesThePicturesBesideTheMessage() {
    let record = PiCommand.prompt("What is wrong here?", [Self.picture]).record(id: "1")

    #expect(record["message"] == .string("What is wrong here?"))
    #expect(
      record["images"]
        == .array([.object(["type": .string("image"), "data": .string("AQID"), "mimeType": .string("image/jpeg")])]))
  }

  @Test func aMessageWithoutPicturesIsTheTextAlone() {
    #expect(PiCommand.prompt("Hi").record(id: "1")["images"] == nil)
    #expect(
      CodexSession.input("Hi", pictures: []) == .array([.object(["type": .string("text"), "text": .string("Hi")])]))
  }

  @Test func anAcpAgentIsShownEachPictureAsAnImageBlock() {
    #expect(
      AcpSession.prompt("What is wrong here?", pictures: [Self.picture])
        == .array([
          .object(["type": .string("image"), "data": .string("AQID"), "mimeType": .string("image/jpeg")]),
          .object(["type": .string("text"), "text": .string("What is wrong here?")]),
        ]))
  }
}
