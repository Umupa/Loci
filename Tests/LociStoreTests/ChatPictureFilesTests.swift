import Foundation
import LociModel
import Testing

@testable import LociStore

struct ChatPictureFilesTests {
  @Test func aPictureSentInTheMainConversationIsKeptWhereTheCompanionWorks() throws {
    try withStore { store in
      let kept = try store.keepChatPicture(Data("jpg".utf8), as: "jpg", id: Fixture.id(7), in: .main)

      #expect(kept.file.deletingLastPathComponent().lastPathComponent == "pictures")
      #expect(kept.file.path().hasPrefix(store.agentFolder.path()))
      #expect(try store.chatPictureBytes(named: kept.name, in: .main) == Data("jpg".utf8))
    }
  }

  @Test func aPictureSentAboutAnItemIsKeptInTheItemsFolder() throws {
    try withStore { store in
      let item = try Fixture.item()
      try store.addPending(item)

      let kept = try store.keepChatPicture(Data("png".utf8), as: "png", id: Fixture.id(8), in: .item(item.id))

      #expect(kept.file.path().hasPrefix(try store.itemFolder(item.id).path()))
      #expect(try store.chatPictureBytes(named: kept.name, in: .item(item.id)) == Data("png".utf8))
      #expect(throws: StoreError.self) { try store.chatPictureBytes(named: kept.name, in: .main) }
    }
  }

  @Test func onlyAPlainNameInThePicturesFolderIsRead() throws {
    try withStore { store in
      _ = try store.keepChatPicture(Data("jpg".utf8), as: "jpg", id: Fixture.id(7), in: .main)
      for name in ["../MEMORY.md", "/etc/hosts", "..", ".hidden", "", "missing.jpg"] {
        #expect(throws: StoreError.self) { try store.chatPictureBytes(named: name, in: .main) }
      }
    }
  }

  @Test func aCourseConversationKeepsNoPictures() throws {
    try withStore { store in
      #expect(throws: StoreError.self) {
        try store.keepChatPicture(Data("jpg".utf8), as: "jpg", id: Fixture.id(7), in: .course(Fixture.id(9)))
      }
    }
  }
}
