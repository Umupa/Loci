import Foundation
import GRDB
import LociModel
import Testing

@testable import LociStore

struct FileCacheAndQueryTests {
  @Test func fileCacheDetectsExternalEditsAddsAndDeletesForPanelsAndStates() throws {
    try withStore { store in
      let home = store.home(.chat)
      #expect(home.panels().isEmpty)
      #expect(home.panelState() == PanelState())

      let first = Panel(
        name: "radar", title: "Radar v1", follow: "Watch", body: .rows([.sentence("First version")]))
      try home.savePanel(first)
      #expect(home.panels().map(\.panel?.title) == ["Radar v1"])
      #expect(home.panel(named: "radar")?.panel?.title == "Radar v1")

      let externalStore = Store(root: store.root, discard: .permanently)
      let second = Panel(
        name: "radar", title: "Radar v2", follow: "Watch", body: .rows([.sentence("External update")]))
      try externalStore.home(.chat).savePanel(second)
      #expect(home.panels().map(\.panel?.title) == ["Radar v2"])
      #expect(home.panel(named: "radar")?.panel?.title == "Radar v2")

      let extra = Panel(name: "news", title: "News", follow: "Read", body: .rows([.sentence("Item")]))
      try externalStore.home(.chat).savePanel(extra)
      #expect(home.panels().map(\.name) == ["news", "radar"])

      try FileManager.default.removeItem(at: store.root.appending(path: "agent/panels/news.json"))
      #expect(home.panels().map(\.name) == ["radar"])
      #expect(home.panel(named: "news") == nil)

      try externalStore.home(.chat).changePanelState { state in
        state.order = [.panel("radar"), .reading]
        state.refreshed["radar"] = Fixture.instant
      }
      #expect(home.panelState().order == [.panel("radar"), .reading])
      #expect(home.panelState().refreshed["radar"] == Fixture.instant)
    }
  }

  @Test func fileCacheDetectsExternalProjectSettingsAndSeenOnlySuppression() throws {
    try withStore { store in
      let id = Fixture.id(10)
      let earlier = Timestamp(millisecondsSince1970: Fixture.instant.millisecondsSince1970 - 60_000)
      let project = Project(id: id, name: "Alpha", seen: earlier, createdAt: earlier)
      try store.saveProject(project)
      #expect(store.projects().map(\.name) == ["Alpha"])
      #expect(try store.project(id).name == "Alpha")

      let seen = try store.markProjectSeen(id, at: Fixture.instant)
      #expect(seen.seen == Fixture.instant)
      #expect(try store.project(id).seen == Fixture.instant)
      #expect(store.projects().first?.seen == Fixture.instant)

      let rel = "projects/\(id)/project.json"
      let fileURL = store.root.appending(path: rel)
      #expect(store.fileCache.consumeSeenOnlyEvent(relativePath: rel, at: fileURL))

      let externalStore = Store(root: store.root, discard: .permanently)
      _ = try externalStore.changeProject(id) { $0.with(name: .some("Beta")) }
      #expect(!store.fileCache.consumeSeenOnlyEvent(relativePath: rel, at: fileURL))
      #expect(try store.project(id).name == "Beta")
      #expect(store.projects().map(\.name) == ["Beta"])

      let delayedID = Fixture.id(11)
      let delayedFolder = store.root.appending(path: "projects/\(delayedID)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: delayedFolder, withIntermediateDirectories: true)
      #expect(store.projects().map(\.id) == [id])
      try externalStore.saveProject(Project(id: delayedID, name: "Gamma", createdAt: Fixture.instant))
      #expect(store.projects().map(\.id) == [id, delayedID])

      try externalStore.changeSettings { $0.defaultRuntimes[.main] = Runtime(provider: .codex) }
      #expect(try store.settings().defaultRuntimes[.main] == Runtime(provider: .codex))

      var modelSettings = ModelSettings()
      modelSettings.translation.language = "zh-Hans"
      try externalStore.saveModelSettings(modelSettings)
      #expect(try store.modelSettings().translation.language == "zh-Hans")
    }
  }

  @Test func migration20BackfillsNextUpPlaceAndSourceSnapshotFetched() throws {
    try DatabaseOpenTests.withFolder { folder in
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let url = folder.appending(path: "loci.sqlite")
      let old = try DatabaseQueue(path: url.path(percentEncoded: false))
      try Schema.migrator.migrate(old, upTo: "19 performance indexes")

      let laterDue = Timestamp(millisecondsSince1970: Fixture.instant.millisecondsSince1970 + 60_000)
      let cards: [NextUp] = [
        NextUp(
          id: Fixture.id(1), home: .chat, key: "k1", kind: .ask(question: "q"), what: "new", place: .new,
          shownAt: Fixture.instant),
        NextUp(
          id: Fixture.id(2), home: .chat, key: "k2", kind: .ask(question: "q"), what: "kept", place: .kept,
          shownAt: Fixture.instant),
        NextUp(
          id: Fixture.id(3), home: .chat, key: "k3", kind: .ask(question: "q"), what: "later",
          place: .later(until: laterDue), shownAt: Fixture.instant),
        NextUp(
          id: Fixture.id(4), home: .chat, key: "k4", kind: .ask(question: "q"), what: "declined", place: .declined,
          shownAt: Fixture.instant),
        NextUp(
          id: Fixture.id(5), home: .chat, key: "k5", kind: .ask(question: "q"), what: "started", place: .started,
          shownAt: Fixture.instant),
        NextUp(
          id: Fixture.id(6), home: .chat, key: "k6", kind: .ask(question: "q"), what: "starting",
          place: .starting(from: .new, message: Fixture.id(99)), shownAt: Fixture.instant),
      ]
      let key = SourceKey(.chat, "mkt")
      let snap = SourceSnapshot(fetched: Fixture.instant, records: ["r": ["p": .number(42)]])
      try old.write { db in
        for card in cards {
          try db.execute(
            sql: "INSERT INTO next_up (id, home, key, body) VALUES (?, 'chat', ?, ?)",
            arguments: [card.id.description, card.key, try MirrorUpdate.json(card)])
        }
        try db.execute(
          sql: "INSERT INTO source_snapshot (source, body) VALUES (?, ?)",
          arguments: [key.description, try MirrorUpdate.json(snap)])
      }

      let upgraded = try StoreDatabase.open(at: url)
      #expect(Set(try upgraded.activeNextUps(of: [.chat]).map(\.id)) == [Fixture.id(1), Fixture.id(2), Fixture.id(3)])
      #expect(try upgraded.nextUps(of: [.chat]).count == 6)
      #expect(try upgraded.nextUpsDue(at: Fixture.instant).isEmpty)
      #expect(try upgraded.nextUpsDue(at: laterDue).map(\.id) == [Fixture.id(3)])
      #expect(try upgraded.sourceFetchedTimes([key]) == [key: Fixture.instant])
      #expect(try upgraded.sourceSnapshots([key]) == [key: snap])
    }
  }

  @Test func batchedSnapshotsRepliesAndItemQueriesStayConsistentWithCacheAndWrites() throws {
    let database = try StoreDatabase.inMemory()
    let projectA = Fixture.id(30)
    let projectB = Fixture.id(31)
    let keyA = SourceKey(.project(projectA), "a")
    let keyB = SourceKey(.project(projectB), "b")
    let missing = SourceKey(.chat, "missing")
    let t1 = Fixture.instant
    let t2 = Timestamp(millisecondsSince1970: t1.millisecondsSince1970 + 60_000)

    try database.recordFetch(keyA, records: ["r": ["v": .number(1)]], state: nil, at: t1)
    try database.recordFetch(keyB, records: ["r": ["v": .number(2)]], state: nil, at: t2)

    let fetched = try database.sourceFetchedTimes([keyA, keyB, missing])
    #expect(fetched == [keyA: t1, keyB: t2])
    let loaded = try database.sourceSnapshots([keyA, keyB, missing])
    #expect(loaded[keyA]?.records["r"]?["v"] == .number(1))
    #expect(loaded[keyB]?.records["r"]?["v"] == .number(2))
    #expect(loaded[missing] == nil)

    _ = try database.recordFailure(keyA, at: t2)
    #expect(try database.sourceSnapshot(keyA)?.isStale == true)

    try database.forgetProject(projectA)
    #expect(try database.sourceSnapshot(keyA) == nil)
    #expect(try database.sourceFetchedTimes([keyA, keyB]) == [keyB: t2])

    let sessionA = SessionRecord(
      id: Fixture.id(40), owner: .conversation(.project(projectA)), runtime: Runtime(provider: .codex),
      instructions: "", startedAt: t1)
    let sessionB = SessionRecord(
      id: Fixture.id(41), owner: .conversation(.project(projectB)), runtime: Runtime(provider: .codex),
      instructions: "", startedAt: t1)
    try database.start(sessionA)
    try database.start(sessionB)
    try database.append(
      [
        Message(id: Fixture.id(42), at: t1, body: .reply("hi")),
        Message(id: Fixture.id(43), at: t2, body: .prompt(Prompt(text: "typed", purpose: .chat))),
      ], to: sessionA.id)
    try database.append([Message(id: Fixture.id(44), at: t2, body: .reply("hello"))], to: sessionB.id)

    let replies = try database.latestReplies(in: [.project(projectA), .project(projectB), .main])
    #expect(replies == [.project(projectA): t1, .project(projectB): t2])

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
