import Foundation
import LociModel

/// Feedback kept on this Mac until it becomes an issue, one folder each under `feedback/` in the data folder:
/// `note.md`, `screen.png` and `context.json`, then `screen.json` once the screen is uploaded and `issue.json`
/// once the issue exists.
public struct FeedbackFolder: Sendable {
  public let root: URL

  public init(root: URL) {
    self.root = root
  }

  /// `feedback/` in the data folder at `data`.
  public static func inData(_ data: URL) -> FeedbackFolder {
    FeedbackFolder(root: data.appending(path: "feedback", directoryHint: .isDirectory))
  }

  /// Writes the feedback into a new folder named for `date`.
  public func keep(_ feedback: Feedback, context: FeedbackContext, at date: Date) throws -> KeptFeedback {
    let manager = FileManager.default
    try manager.createDirectory(at: root, withIntermediateDirectories: true)
    let base = Self.name(of: date)
    var name = base
    var tries = 1
    while manager.fileExists(atPath: root.appending(path: name).path(percentEncoded: false)) {
      tries += 1
      name = "\(base)-\(tries)"
    }
    let folder = root.appending(path: name, directoryHint: .isDirectory)
    try manager.createDirectory(at: folder, withIntermediateDirectories: false)
    try Data((feedback.note + "\n").utf8).write(to: folder.appending(path: "note.md"), options: .atomic)
    try feedback.screen.write(to: folder.appending(path: "screen.png"), options: .atomic)
    try Formats.document(context).write(to: folder.appending(path: "context.json"), options: .atomic)
    return KeptFeedback(folder: folder, note: feedback.note, context: context, screenAddress: nil)
  }

  /// The feedback with no issue yet, oldest first. A folder that cannot be read is left alone.
  public func waiting() -> [KeptFeedback] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path(percentEncoded: false))) ?? []
    return names.sorted().compactMap { name in
      let folder = root.appending(path: name, directoryHint: .isDirectory)
      guard Self.address(in: folder.appending(path: "issue.json")) == nil,
        let note = try? String(contentsOf: folder.appending(path: "note.md"), encoding: .utf8),
        let context = try? JSONDecoder().decode(
          FeedbackContext.self, from: Data(contentsOf: folder.appending(path: "context.json")))
      else { return nil }
      return KeptFeedback(
        folder: folder, note: note.trimmingCharacters(in: .whitespacesAndNewlines), context: context,
        screenAddress: Self.address(in: folder.appending(path: "screen.json")))
    }
  }

  /// Records where the screen of `kept` was uploaded, so it is not uploaded again.
  public func recordScreen(at address: URL, for kept: KeptFeedback) throws -> KeptFeedback {
    try Formats.document(Address(url: address)).write(to: kept.folder.appending(path: "screen.json"), options: .atomic)
    return KeptFeedback(folder: kept.folder, note: kept.note, context: kept.context, screenAddress: address)
  }

  /// Records the issue `kept` became; it is no longer waiting.
  public func recordIssue(_ issue: URL, for kept: KeptFeedback) throws {
    try Formats.document(Address(url: issue)).write(to: kept.folder.appending(path: "issue.json"), options: .atomic)
  }

  private struct Address: Codable {
    let url: URL
  }

  private static func address(in file: URL) -> URL? {
    (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Address.self, from: $0) }?.url
  }

  /// The time in UTC, so names sort in the order the feedback was given.
  static func name(of date: Date) -> String {
    date.formatted(
      Date.VerbatimFormatStyle(
        format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)T\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))-\(minute: .twoDigits)-\(second: .twoDigits)Z",
        timeZone: .gmt, calendar: Calendar(identifier: .gregorian)))
  }
}

/// Feedback kept in its folder and not yet an issue.
public struct KeptFeedback: Hashable, Sendable {
  public let folder: URL
  public let note: String
  public let context: FeedbackContext
  /// Where the screen was uploaded; `nil` until it is.
  public let screenAddress: URL?

  public var screen: URL { folder.appending(path: "screen.png") }
}
