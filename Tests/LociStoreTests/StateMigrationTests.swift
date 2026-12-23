import Foundation
import GRDB
import LociModel
import Testing

@testable import LociStore

struct StateMigrationTests {
  @Test func anOlderDatabaseKeepsReadingPositionsAndUpgradesThroughAllMigrations() throws {
    try DatabaseOpenTests.withFolder { folder in
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let url = folder.appending(path: "loci.sqlite")
      let content = ContentRef.item(Fixture.id(3))
      let state = ReadingState(position: nil, finished: true, updatedAt: Fixture.instant)
      let old = try DatabaseQueue(path: url.path(percentEncoded: false))
      try Schema.migrator.migrate(old, upTo: "5 item conversation")
      try old.write { db in
        try db.execute(
          sql: "INSERT INTO reading_state VALUES (?, ?, ?, ?)",
          arguments: [ContentKey.key(content), nil, true, Fixture.instant.description])
        try db.execute(
          sql: "INSERT INTO conversation (id, mentor_id, provider, started_at) VALUES ('c', 'm', 'pi', 'now')")
        try db.execute(sql: "PRAGMA user_version = 1")
      }

      let upgraded = try StoreDatabase.open(at: url)

      #expect(try upgraded.readingState(of: content) == state)
      let tables = try upgraded.queue.read { db in try String.fetchAll(db, sql: "SELECT name FROM sqlite_master") }
      #expect(!tables.contains("conversation") && !tables.contains("companion") && !tables.contains("mentor"))
    }
  }

  @Test func replacingMirrorsKeepsReadingStateAndJobs() throws {
    try DatabaseOpenTests.withFolder { folder in
      let url = folder.appending(path: "loci.sqlite")
      let database = try StoreDatabase.open(at: url)
      let item = Fixture.id(10)
      let reading = ReadingState(position: nil, finished: true, updatedAt: Fixture.instant)
      let job = Job(item: item, stage: .transcribe, state: .running(progress: Fraction(0.5)))
      try database.save(reading, for: .item(item))
      try database.save(job, at: Fixture.instant)
      try database.queue.write { db in try db.execute(sql: "PRAGMA user_version = 0") }

      let reopened = try StoreDatabase.open(at: url)
      #expect(try reopened.readingState(of: .item(item)) == reading)
      #expect(try reopened.job(of: item) == job)
    }
  }

  @Test func aDatabaseFromMigration18UpgradesCleanlyAndKeepsFollows() throws {
    try DatabaseOpenTests.withFolder { folder in
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let url = folder.appending(path: "loci.sqlite")
      let old = try DatabaseQueue(path: url.path(percentEncoded: false))
      try Schema.migrator.migrate(old, upTo: "18 follows")
      let followID = Fixture.id(20)
      let episode = Episode(
        title: "First Episode", link: URL(string: "https://example.com/1")!,
        published: Fixture.instant, key: EpisodeKey("ep-1"))
      try old.write { db in
        try db.execute(
          sql: "INSERT INTO follow_episode (follow, key, published, first_seen, body) VALUES (?, ?, ?, ?, ?)",
          arguments: [
            followID.description, episode.key.description, Fixture.instant.millisecondsSince1970,
            Fixture.instant.millisecondsSince1970, try MirrorUpdate.json(episode),
          ])
      }

      let upgraded = try StoreDatabase.open(at: url)
      #expect(try upgraded.episodes(of: followID).map(\.episode) == [episode])
    }
  }
}
