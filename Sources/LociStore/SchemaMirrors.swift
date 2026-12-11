import GRDB

extension Schema {
  static let mirrorTables = [
    "course_lesson", "course", "item", "note", "search", "search_owner", "transcript", "transcript_file",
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
        CREATE TABLE course (
          id TEXT PRIMARY KEY NOT NULL,
          created_at TEXT NOT NULL,
          document TEXT NOT NULL
        );
        CREATE TABLE course_lesson (
          course_id TEXT NOT NULL REFERENCES course(id),
          id TEXT NOT NULL,
          position INTEGER NOT NULL,
          document TEXT NOT NULL,
          PRIMARY KEY (course_id, id)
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
        CREATE VIRTUAL TABLE transcript USING fts5(
          original UNINDEXED, text, tokenize = 'unicode61 remove_diacritics 2'
        );
        CREATE TABLE transcript_file (
          transcript_rowid INTEGER PRIMARY KEY NOT NULL,
          path TEXT NOT NULL
        );
        CREATE INDEX transcript_file_path ON transcript_file(path);
        CREATE VIRTUAL TABLE search USING fts5(
          target UNINDEXED, field UNINDEXED, original UNINDEXED, locator UNINDEXED, text,
          tokenize = 'unicode61 remove_diacritics 2'
        );
        """)
  }
}
