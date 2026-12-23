import Foundation
import LociModel
import Testing

@testable import LociStore

struct FileCacheAndQueryTests {
  @Test func fileCacheDetectsExternalEditsToHostAndModelSettings() throws {
    try withStore { store in
      #expect(try store.settings() == HostSettings())
      #expect(try store.modelSettings() == ModelSettings())

      let externalStore = Store(root: store.root, discard: .permanently)
      try externalStore.changeSettings { $0.speechModel = .recommended }
      #expect(try store.settings().speechModel == .recommended)

      var modelSettings = ModelSettings()
      modelSettings.translation.language = "zh-Hans"
      try externalStore.saveModelSettings(modelSettings)
      #expect(try store.modelSettings().translation.language == "zh-Hans")
    }
  }

  @Test func batchedItemQueriesAndTitlesMatchMirroredItems() throws {
    let database = try StoreDatabase.inMemory()
    try withStore { store in
      let item1 = try Item(id: Fixture.id(50), kind: .article, title: "First Title")
      let item2 = try Item(id: Fixture.id(51), kind: .article, title: "Second Title")
      try store.add(item1, content: "one")
      try store.add(item2, content: "two")
      _ = try database.rebuild(from: store)

      let byID = try database.items(withIDs: [item1.id, Fixture.id(99)])
      #expect(byID.keys.sorted() == [item1.id])
      #expect(byID[item1.id]?.title == "First Title")
      #expect(try database.itemTitles() == [item1.id: "First Title", item2.id: "Second Title"])
    }
  }
}
