import Foundation

/// A file a release publishes besides its disk image, with where to download it and what it must hash to.
public struct ReleaseFile: Hashable, Codable, Sendable {
  /// The SHA-256 of the file, in lowercase hexadecimal.
  public let checksum: String
  public let size: Int64?
  /// The first place and then each mirror, tried in this order.
  public let places: [URL]

  public init(checksum: String, size: Int64? = nil, places: [URL]) {
    self.checksum = checksum
    self.size = size
    self.places = places
  }
}

/// What turns the copy of an earlier release into this one.
public struct ReleasePatch: Hashable, Codable, Sendable {
  public let from: ReleaseVersion
  public let file: ReleaseFile

  public init(from: ReleaseVersion, file: ReleaseFile) {
    self.from = from
    self.file = file
  }
}

/// One version's section of the changelog, one entry per change.
public struct ReleaseNotes: Hashable, Codable, Sendable {
  public let version: ReleaseVersion
  /// Each change as written: Markdown, usually a short sentence in bold and then the words that carry it on.
  public let changes: [String]
  /// Midnight in UTC of the day it came out; `nil` when the feed did not say.
  public let released: Date?

  public init(version: ReleaseVersion, changes: [String], released: Date? = nil) {
    self.version = version
    self.changes = changes
    self.released = released
  }

  /// Every released version in a changelog, newest first, read from each `## <version> — <yyyy-mm-dd>` section.
  public static func releases(in changelog: String) -> [ReleaseNotes] {
    var releases: [ReleaseNotes] = []
    var heading: (version: ReleaseVersion, released: Date?)?
    var section: [Substring] = []
    func close() {
      if let heading {
        releases.append(
          ReleaseNotes(version: heading.version, section: section.joined(separator: "\n"), released: heading.released))
      }
      section = []
    }
    for line in changelog.split(separator: "\n", omittingEmptySubsequences: false) {
      guard line.hasPrefix("## ") else {
        section.append(line)
        continue
      }
      close()
      let words = line.dropFirst(3).split(separator: " — ", maxSplits: 1)
      heading = ReleaseVersion(String(words[0])).map { ($0, words.count > 1 ? day(words[1]) : nil) }
    }
    close()
    return releases.sorted { $0.version > $1.version }
  }

  private static func day(_ text: Substring) -> Date? {
    try? Date(String(text.trimmingCharacters(in: .whitespaces)), strategy: .iso8601.year().month().day())
  }

  /// Reads a changelog section: each `- ` line starts a change, and the lines under it carry it on.
  public init(version: ReleaseVersion, section: String, released: Date? = nil) {
    var changes: [String] = []
    for line in section.split(separator: "\n", omittingEmptySubsequences: true) {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.hasPrefix("- ") {
        changes.append(String(trimmed.dropFirst(2)))
      } else if !trimmed.isEmpty, let last = changes.indices.last {
        changes[last] += " " + trimmed
      } else if !trimmed.isEmpty {
        changes.append(trimmed)
      }
    }
    self.init(version: version, changes: changes, released: released)
  }
}
