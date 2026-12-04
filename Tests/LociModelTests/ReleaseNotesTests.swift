import Foundation
import LociModel
import Testing

/// UP-S9: the update shows what changed in every version between the one running and the new one.
struct ReleaseNotesTests {
  @Test func changesSinceListTheVersionsAfterTheRunningOneNewestFirst() {
    let notes = ["1.8.7", "1.9.0", "1.8.8", "1.8.6", "1.9.1"].map {
      ReleaseNotes(version: ReleaseVersion($0)!, changes: ["in \($0)"])
    }
    let release = AppRelease(
      version: ReleaseVersion("1.9.0")!, image: URL(string: "https://example.com/a.dmg")!,
      checksum: String(repeating: "0", count: 64), notes: notes)
    #expect(release.changes(since: ReleaseVersion("1.8.7")!).map(\.version.description) == ["1.9.0", "1.8.8"])
  }

  @Test func aSectionSplitsIntoChangesThatMayRunOverSeveralLines() {
    let notes = ReleaseNotes(version: ReleaseVersion("1.9.0")!, section: "- One `code`.\n- Two\n  more.\n\n- Three")
    #expect(notes.changes == ["One `code`.", "Two more.", "Three"])
  }

  @Test func theChangelogListsEveryReleasedVersionWithItsDayNewestFirst() throws {
    let changelog = """
      # Changelog

      Each change is a line.

      ## Unreleased

      - **Not out yet.** Still being made.

      ## 1.9.0 — 2026-12-04

      - **Pictures in the chat.** Paste or drop them.
      - Fixed a crash.

      ## 1.8.9 — 2026-11-29

      - One more.
      """
    let releases = ReleaseNotes.releases(in: changelog)
    #expect(releases.map(\.version.description) == ["1.9.0", "1.8.9"])
    #expect(releases[0].changes == ["**Pictures in the chat.** Paste or drop them.", "Fixed a crash."])
    let day = try #require(releases[0].released)
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = .gmt
    #expect(utc.dateComponents([.year, .month, .day], from: day) == DateComponents(year: 2026, month: 12, day: 4))
  }

  @Test func theRepositorysChangelogReadsEveryReleaseWithItsDayAndChanges() throws {
    let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../CHANGELOG.md")
    let text = try String(contentsOf: file.standardized, encoding: .utf8)
    let headings = text.split(separator: "\n").filter { $0.hasPrefix("## ") && $0.contains(" — ") }
    let releases = ReleaseNotes.releases(in: text)
    #expect(releases.count == headings.count)
    #expect(releases.allSatisfy { $0.released != nil && !$0.changes.isEmpty })
  }

  @Test func aChangelogWithoutReleasesListsNone() {
    #expect(ReleaseNotes.releases(in: "# Changelog\n\n## Unreleased\n\n- Soon.").isEmpty)
  }

  @Test func aReleaseStagedBeforeThereWereNotesStillReads() throws {
    let old =
      #"{"version": {"major": 1, "minor": 2, "patch": 0}, "images": ["https://example.com/a.dmg"], "checksum": "00"}"#
    let release = try JSONDecoder().decode(AppRelease.self, from: Data(old.utf8))
    #expect(release.notes.isEmpty)
    #expect(release.archive == nil)
  }
}
