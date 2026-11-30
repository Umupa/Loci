import Foundation
import LociClient
import LociModel
import Testing

struct FolderOfflineTests {
  static let mac = MachineFolderTests.peer("Mac Studio", key: 1).machine.id
  static let other = MachineFolderTests.peer("iMac", key: 2).machine.id

  static func pieces(_ parts: [Data], failing: Bool = false) -> AsyncThrowingStream<Data, any Error> {
    AsyncThrowingStream { continuation in
      for part in parts { continuation.yield(part) }
      continuation.finish(throwing: failing ? HostError.offline : nil)
    }
  }

  @Test func aKeptEpisodeIsThereAfterARestartAndPlaysFromThisDevice() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "loci-offline-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let item = EntityID()
    try await MachineFolder(root: root).offline(on: Self.mac)
      .keepMedia(item, fileExtension: "m4a", pieces: Self.pieces([Data("ab".utf8), Data("cd".utf8)]))

    let shelf = MachineFolder(root: root).offline(on: Self.mac)
    #expect(shelf.kept() == [item])
    let file = try #require(shelf.media(of: item))
    #expect(try Data(contentsOf: file.url) == Data("abcd".utf8))
    #expect(file.url.pathExtension == "m4a")
  }

  @Test func aDownloadThatFailsPartWayLeavesNothing() async throws {
    try await withFolder { folder in
      let item = EntityID()
      let shelf = folder.offline(on: Self.mac)
      await #expect(throws: HostError.self) {
        try await shelf.keepMedia(item, fileExtension: "mp3", pieces: Self.pieces([Data("ab".utf8)], failing: true))
      }
      #expect(shelf.media(of: item) == nil)
      #expect(shelf.kept().isEmpty)
    }
  }

  @Test func eachMacKeepsItsOwnAndForgettingItForgetsThem() async throws {
    try await withFolder { folder in
      let article = EntityID()
      try folder.offline(on: Self.mac).keep(article)
      #expect(folder.offline(on: Self.other).kept().isEmpty)

      try folder.forget(Self.mac)
      #expect(folder.offline(on: Self.mac).kept().isEmpty)
    }
  }

  @Test func lettingAnItemGoDeletesItsMedia() async throws {
    try await withFolder { folder in
      let item = EntityID()
      let shelf = folder.offline(on: Self.mac)
      try await shelf.keepMedia(item, fileExtension: "m4a", pieces: Self.pieces([Data("ab".utf8)]))
      try shelf.remove(item)
      #expect(shelf.media(of: item) == nil)
      #expect(shelf.kept().isEmpty)
    }
  }

  private func withFolder(_ body: (MachineFolder) async throws -> Void) async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "loci-offline-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    try await body(MachineFolder(root: root))
  }
}
