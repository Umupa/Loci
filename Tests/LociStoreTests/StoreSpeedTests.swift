import Foundation
import LociModel
import Testing

@testable import LociStore

struct StoreSpeedTests {
  @Test func coverReaderKeepsCachedBytesAcrossSiblingFileWritesAndEvictsWithinBudget() async throws {
    let store = temporaryStore()
    defer { try? FileManager.default.removeItem(at: store.root) }
    let first = try Item(id: Fixture.id(10), kind: .audio(duration: .seconds(180)), title: "Episode One")
    let second = try Item(id: Fixture.id(11), kind: .audio(duration: .seconds(180)), title: "Episode Two")
    try store.add(first, content: "one")
    try store.add(second, content: "two")
    let firstBytes = Data(repeating: 0xAB, count: 512)
    let secondBytes = Data(repeating: 0xCD, count: 512)
    try store.saveCover(firstBytes, extension: "jpg", of: first.id)
    try store.saveCover(secondBytes, extension: "jpg", of: second.id)

    let reader = CoverReader(store, countLimit: 1, byteLimit: 600)
    #expect(try await reader.cover(of: first.id) == firstBytes)

    let outline = try Outline(chapters: [try Outline.Chapter(start: .zero, title: "Opening")])
    try store.save(outline, of: first.id)
    #expect(try await reader.cover(of: first.id) == firstBytes)

    #expect(try await reader.cover(of: second.id) == secondBytes)
    #expect(try await reader.cover(of: first.id) == firstBytes)
  }

  @Test func fileCacheServesItemAndContentFromMemoryAndDetectsExternalRewrites() throws {
    try withStore { store in
      let item = try Item(id: Fixture.id(21), kind: .article, title: "Original Title")
      try store.add(item, content: "First paragraph.")

      #expect(try store.item(item.id).title == "Original Title")
      #expect(try store.content(of: item.id) == "First paragraph.")

      let external = Store(root: store.root, discard: .permanently)
      let folder = try external.itemFolder(item.id)
      try Data("Updated paragraph from outside.".utf8).write(to: folder.appending(path: "content.md"))
      let renamed = try Item(id: item.id, kind: .article, title: "External Title")
      try external.save(renamed)

      #expect(try store.item(item.id).title == "External Title")
      #expect(try store.content(of: item.id) == "Updated paragraph from outside.")
    }
  }

  @Test func queryCacheAcceleratesRepeatedReadsAndReflectsMirrorUpdates() throws {
    let database = try StoreDatabase.inMemory()
    try withStore { store in
      var created: [Item] = []
      for index in 0..<120 {
        let item = try Item(
          id: EntityID(), kind: .article, title: "Article \(index)", authors: ["Author \(index)"],
          site: "kumi.im")
        try store.add(item, content: "Body \(index)")
        created.append(item)
      }
      _ = try database.rebuild(from: store)

      let initial = try database.items()
      #expect(initial.count == 120)

      let start = ContinuousClock.now
      let warm = try database.items()
      let elapsed = ContinuousClock.now - start
      #expect(warm == initial)
      #expect(elapsed < .milliseconds(50))

      let edited = try Item(
        id: created[0].id, kind: .article, title: "Retitled Zero", authors: created[0].authors,
        site: created[0].site)
      try store.save(edited)
      _ = try database.rebuild(from: store)

      let refreshed = try database.items(withIDs: [edited.id, created[1].id])
      #expect(refreshed[edited.id]?.title == "Retitled Zero")
      #expect(refreshed[created[1].id]?.title == "Article 1")
    }
  }
}
