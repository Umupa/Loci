import Foundation
import LociModel

/// Feedback kept on this Mac until it becomes an issue, one folder each under `feedback/` in the data folder:
/// `note.md` (the title on its first line, then what else was said), `picture-1.png` and on for each picture, and
/// `context.json`; then `pictures.json` with the address of each picture uploaded so far, and `issue.json` once the
/// issue exists.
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
    let note = feedback.details.isEmpty ? feedback.title : feedback.title + "\n\n" + feedback.details
    try Data((note + "\n").utf8).write(to: folder.appending(path: "note.md"), options: .atomic)
    for (index, picture) in feedback.pictures.enumerated() {
      try picture.write(to: Self.picture(index, in: folder), options: .atomic)
    }
    try Formats.document(context).write(to: folder.appending(path: "context.json"), options: .atomic)
    return KeptFeedback(
      folder: folder, title: feedback.title, details: feedback.details, context: context,
      pictures: feedback.pictures.indices.map { Self.picture($0, in: folder) }, uploaded: [])
  }

  /// The feedback with no issue yet, oldest first. A folder that cannot be read is left alone.
  public func waiting() -> [KeptFeedback] {
    let manager = FileManager.default
    let names = (try? manager.contentsOfDirectory(atPath: root.path(percentEncoded: false))) ?? []
    return names.sorted().compactMap { name in
      let folder = root.appending(path: name, directoryHint: .isDirectory)
      guard (try? Data(contentsOf: folder.appending(path: "issue.json"))) == nil,
        let note = try? String(contentsOf: folder.appending(path: "note.md"), encoding: .utf8),
        let context = try? JSONDecoder().decode(
          FeedbackContext.self, from: Data(contentsOf: folder.appending(path: "context.json")))
      else { return nil }
      let lines = note.trimmingCharacters(in: .whitespacesAndNewlines).split(
        separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
      let pictures = Array(
        (0...).lazy.map { Self.picture($0, in: folder) }
          .prefix { manager.fileExists(atPath: $0.path(percentEncoded: false)) })
      return KeptFeedback(
        folder: folder, title: lines.first.map(String.init) ?? "",
        details: lines.count > 1 ? lines[1].trimmingCharacters(in: .whitespacesAndNewlines) : "", context: context,
        pictures: pictures, uploaded: Self.uploaded(in: folder))
    }
  }

  /// Records where the next picture of `kept` was uploaded, so it is not uploaded again.
  public func recordUpload(at address: URL, for kept: KeptFeedback) throws -> KeptFeedback {
    let uploaded = kept.uploaded + [address]
    try Formats.document(Uploads(urls: uploaded)).write(
      to: kept.folder.appending(path: "pictures.json"), options: .atomic)
    return KeptFeedback(
      folder: kept.folder, title: kept.title, details: kept.details, context: kept.context, pictures: kept.pictures,
      uploaded: uploaded)
  }

  /// Records the issue `kept` became; it is no longer waiting.
  public func recordIssue(_ issue: URL, for kept: KeptFeedback) throws {
    try Formats.document(Issue(url: issue)).write(to: kept.folder.appending(path: "issue.json"), options: .atomic)
  }

  private struct Uploads: Codable {
    let urls: [URL]
  }

  private struct Issue: Codable {
    let url: URL
  }

  private static func picture(_ index: Int, in folder: URL) -> URL {
    folder.appending(path: "picture-\(index + 1).png")
  }

  private static func uploaded(in folder: URL) -> [URL] {
    (try? Data(contentsOf: folder.appending(path: "pictures.json")))
      .flatMap { try? JSONDecoder().decode(Uploads.self, from: $0) }?.urls ?? []
  }

  /// The time in UTC, so names sort in the order the feedback was given.
  static func name(of date: Date) -> String {
    date.formatted(
      Date.VerbatimFormatStyle(
        format:
          "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)T\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))-\(minute: .twoDigits)-\(second: .twoDigits)Z",
        timeZone: .gmt, calendar: Calendar(identifier: .gregorian)))
  }
}

/// Feedback kept in its folder and not yet an issue.
public struct KeptFeedback: Hashable, Sendable {
  public let folder: URL
  public let title: String
  public let details: String
  public let context: FeedbackContext
  /// The picture files, in order.
  public let pictures: [URL]
  /// Where the first of `pictures` were uploaded, in the same order.
  public let uploaded: [URL]
}
