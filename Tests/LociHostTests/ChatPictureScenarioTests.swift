import Foundation
import LociAgents
import LociModel
import Testing

@testable import LociHost

@Suite(.timeLimit(.minutes(1)))
struct ChatPictureScenarioTests {
  /// A one-pixel PNG.
  static let png =
    Data(
      base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")
    ?? Data()

  /// Files on this Mac to send, deleted afterwards.
  private func files(_ contents: [String: Data], _ body: ([String: URL]) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "loci-pictures-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    var urls: [String: URL] = [:]
    for (name, data) in contents {
      urls[name] = folder.appending(path: name)
      try data.write(to: folder.appending(path: name))
    }
    try await body(urls)
  }

  /// PI-S4: the companion is shown the picture and told where it is kept; the message keeps it.
  @Test func aPictureSentWithAMessageIsShownToTheCompanionAndKeptBesideTheConversation() async throws {
    try await withManualHost { host, _, _, agent in
      try await files(["board.png": Self.png]) { files in
        let upload = try await host.upload(LocalFile(try #require(files["board.png"])))

        _ = try await host.run(SendMessage(to: .main, text: "哪里不对？", pictures: [upload]))

        #expect(await working(host))
        let session = try #require(await agent.sessions.last)
        let handed = try #require(await session.pictures.last)
        #expect(handed.map(\.mediaType) == ["image/png"])
        #expect(handed.map(\.bytes) == [Self.png])
        let said = try #require(await session.prompts.last)
        #expect(said.hasSuffix("哪里不对？\n\n[picture: pictures/\(handed[0].file.lastPathComponent)]"))
        let conversation = try #require(await value(host.subscribe(OneConversation(.main))) { $0.turn != nil })
        guard case .prompt(let prompt) = conversation.turn?.messages.first?.body else {
          Issue.record("the message is not the prompt")
          return
        }
        #expect(prompt.text == "哪里不对？")
        #expect(prompt.pictures.map { [$0.width, $0.height] } == [[1, 1]])
        let name = try #require(prompt.pictures.first?.name)
        #expect(try await host.run(ReadChatPicture(in: .main, named: name)) == Self.png)
        await session.finish()
      }
    }
  }

  @Test func picturesAloneAreAMessage() async throws {
    try await withManualHost { host, _, _, agent in
      try await files(["a.png": Self.png, "b.png": Self.png]) { files in
        let uploads = [
          try await host.upload(LocalFile(try #require(files["a.png"]))),
          try await host.upload(LocalFile(try #require(files["b.png"]))),
        ]

        _ = try await host.run(SendMessage(to: .main, text: "  ", pictures: uploads))

        #expect(await working(host))
        let session = try #require(await agent.sessions.last)
        #expect(await session.pictures.last?.count == 2)
        #expect(
          await session.prompts.last?.split(separator: "\n").suffix(2).allSatisfy {
            $0.hasPrefix("[picture: pictures/")
          } == true)
        await session.finish()
      }
    }
  }

  @Test func whatIsNoPictureIsRefusedAndNothingIsSent() async throws {
    try await withManualHost { host, _, _, agent in
      try await files(["notes.txt": Data("text".utf8)]) { files in
        let upload = try await host.upload(LocalFile(try #require(files["notes.txt"])))

        await #expect(throws: HostError.self) {
          try await host.run(SendMessage(to: .main, text: "看看", pictures: [upload]))
        }
        #expect(await agent.sessions.isEmpty)
      }
    }
  }

  @Test func moreThanSixPicturesAreRefused() async throws {
    try await withManualHost { host, _, _, _ in
      try await files(["a.png": Self.png]) { files in
        var uploads: [Upload] = []
        for _ in 0...ChatPicture.mostInAMessage {
          uploads.append(try await host.upload(LocalFile(try #require(files["a.png"]))))
        }

        await #expect(throws: HostError.self) {
          try await host.run(SendMessage(to: .main, text: "", pictures: uploads))
        }
      }
    }
  }

  /// PI-S6: in an item's conversation the picture is kept in the item's folder, so it goes when the item does.
  @Test func aPictureSentAboutAnItemIsReadFromThatItemsConversation() async throws {
    try await withManualHost { host, place, _, agent in
      let item = try await host.run(AddTextItem(fileName: "pingora.md", text: "# Pingora\n"))
      try await files(["shot.png": Self.png]) { files in
        let upload = try await host.upload(LocalFile(try #require(files["shot.png"])))

        _ = try await host.run(SendMessage(to: .item(item.id), text: "右边为什么短？", pictures: [upload]))

        #expect(await working(host, .item(item.id)))
        let session = try #require(await agent.sessions.last)
        let handed = try #require(await session.pictures.last?.first)
        #expect(handed.file.path().hasPrefix(try place.store.itemFolder(item.id).path()))
        let name = handed.file.lastPathComponent
        #expect(try await host.run(ReadChatPicture(in: .item(item.id), named: name)) == Self.png)
        await #expect(throws: HostError.self) { try await host.run(ReadChatPicture(in: .main, named: name)) }
        await session.finish()
      }
    }
  }

  /// A picture pasted in, which is no file on this Mac, is held until the message takes it.
  @Test func aPastedPictureIsSentAndNothingOfItIsLeftWaiting() async throws {
    try await withManualHost { host, place, _, agent in
      let upload = try await host.upload(Self.png, named: "pasted.png")

      _ = try await host.run(SendMessage(to: .main, text: "", pictures: [upload]))

      #expect(await working(host))
      let session = try #require(await agent.sessions.last)
      #expect(await session.pictures.last?.map(\.bytes) == [Self.png])
      let held = place.root.appending(path: ".uploads")
      #expect(
        (try? FileManager.default.contentsOfDirectory(atPath: held.path(percentEncoded: false)))?.isEmpty != false)
      await session.finish()
    }
  }

}
