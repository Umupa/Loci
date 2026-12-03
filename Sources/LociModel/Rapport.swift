/// `RAPPORT.md`: how to be with the person, so they never have to say the same thing twice. Each entry cites
/// the words it was taken from by their day and time; only the daily review writes it.
public struct Rapport: Hashable, Sendable {
  public let text: String

  public init(_ text: String) {
    self.text = text
  }

  /// The most lines a turn is given.
  public static let lineLimit = 60

  /// What the file holds before the first review writes into it.
  public static let starting = "# Rapport\n\n## How\n\n## Decided\n\n## Not sure yet\n"

  /// Whether no entry has been written yet.
  public var isEmpty: Bool {
    !text.split(separator: "\n").contains { $0.hasPrefix("- ") }
  }

  /// Whether an entry was taken from these words.
  public func cites(_ heard: HeardNote) -> Bool {
    text.contains(heard.stamp)
  }

  /// The rapport as a turn sees it: its first lines, and a word on how many more there are.
  public var forTurn: String {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    guard lines.count > Self.lineLimit else { return text }
    return lines.prefix(Self.lineLimit).joined(separator: "\n")
      + "\n(RAPPORT.md has \(lines.count) lines; only the first \(Self.lineLimit) are here. In the daily review, "
      + "merge what says the same thing so it stays short.)"
  }
}

/// What the person said that the companion took as a correction, a refusal or a "from now on", noted the
/// moment it was said: `- HH:MM [where] [heard] their words → what it takes from them`.
public struct HeardNote: Hashable, Sendable {
  public let day: Day
  public let time: TimeOfDay
  public let words: String

  public static let tag = "[heard]"

  /// How the rapport cites it: `2026-12-02 16:36`.
  public var stamp: String { "\(day) \(time)" }

  /// Every heard note of a day's notes that has a time.
  public static func all(in notes: String, of day: Day) -> [HeardNote] {
    DayNotes(day: day, parsing: notes) { _ in nil }.notes.compactMap { line -> HeardNote? in
      guard case .entry(let note) = line, let time = note.time, note.text.hasPrefix(tag) else { return nil }
      let words = note.text.dropFirst(tag.count).trimmingCharacters(in: .whitespaces)
      return words.isEmpty ? nil : HeardNote(day: day, time: time, words: words)
    }
  }
}
