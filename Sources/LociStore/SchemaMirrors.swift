import GRDB

extension Schema {
  static let mirrorTables = [
    "item", "note", "search", "search_owner", "mirror_stamp",
  ]

  static func createMirrors(_ db: Database) throws {
    try db.execute(
      sql: """
        CREATE TABLE item (
          id TEXT PRIMARY KEY NOT NULL,
          kind TEXT NOT NULL,
          title TEXT NOT NULL,
          document TEXT NOT NULL
        );
        CREATE TABLE note (
          id TEXT PRIMARY KEY NOT NULL,
          content TEXT NOT NULL,
          position INTEGER NOT NULL,
          document TEXT NOT NULL
        );
        CREATE INDEX note_content ON note(content);
        CREATE TABLE search_owner (
          search_rowid INTEGER PRIMARY KEY NOT NULL,
          owner TEXT NOT NULL
        );
        CREATE INDEX search_owner_owner ON search_owner(owner);
        CREATE TABLE mirror_stamp (
          owner TEXT PRIMARY KEY NOT NULL,
          stamp TEXT NOT NULL
        );
        CREATE VIRTUAL TABLE search USING fts5(
          target UNINDEXED, field UNINDEXED, original UNINDEXED, locator UNINDEXED, text,
          tokenize = 'unicode61 remove_diacritics 2'
        );
        """)
  }

  /// Ensures `mirror_stamp` exists on databases opened from earlier mirror layouts without bumping migrations.
  static func ensureMirrorStampTable(_ writer: any DatabaseWriter) throws {
    try writer.write { db in
      try db.execute(
        sql: """
          CREATE TABLE IF NOT EXISTS mirror_stamp (
            owner TEXT PRIMARY KEY NOT NULL,
            stamp TEXT NOT NULL
          )
          """)
    }
  }
}
