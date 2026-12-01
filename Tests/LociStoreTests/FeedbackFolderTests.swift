import Foundation
import LociModel
import Testing

@testable import LociStore

struct FeedbackFolderTests {
  private let folder = FeedbackFolder(
    root: FileManager.default.temporaryDirectory.appending(path: "loci-feedback-\(UUID().uuidString)"))
  private let given = Date(timeIntervalSince1970: 1_764_558_125)

  @Test func keptFeedbackIsAFolderNamedForWhenItWasGiven() throws {
    let kept = try folder.keep(.sample, context: .sample, at: given)
    #expect(kept.folder.lastPathComponent == "2025-12-01T03-02-05Z")
    #expect(try String(contentsOf: kept.folder.appending(path: "note.md"), encoding: .utf8) == "The sidebar jumps\n")
    #expect(try Data(contentsOf: kept.screen) == Data("PNG".utf8))
    let context = try JSONDecoder().decode(
      FeedbackContext.self, from: Data(contentsOf: kept.folder.appending(path: "context.json")))
    #expect(context == .sample)
  }

  @Test func feedbackGivenInTheSameSecondKeepsBoth() throws {
    let first = try folder.keep(.sample, context: .sample, at: given)
    let second = try folder.keep(.sample, context: .sample, at: given)
    #expect(first.folder != second.folder)
    #expect(folder.waiting().count == 2)
  }

  @Test func feedbackWaitsOldestFirstUntilItsIssueIsRecorded() throws {
    let later = try folder.keep(.sample, context: .sample, at: given.addingTimeInterval(60))
    let earlier = try folder.keep(.sample, context: .sample, at: given)
    #expect(folder.waiting().map(\.folder) == [earlier.folder, later.folder])
    try folder.recordIssue(URL(string: "https://github.com/o/r/issues/1")!, for: earlier)
    #expect(folder.waiting().map(\.folder) == [later.folder])
  }

  @Test func anUploadedScreenIsRememberedWhileTheIssueWaits() throws {
    let kept = try folder.keep(.sample, context: .sample, at: given)
    _ = try folder.recordScreen(at: URL(string: "https://fb.example.com/a.png")!, for: kept)
    #expect(folder.waiting().first?.screenAddress == URL(string: "https://fb.example.com/a.png"))
  }
}

extension Feedback {
  fileprivate static let sample = Feedback(
    note: "  The sidebar jumps\n", screen: Data("PNG".utf8),
    window: FeedbackWindow(place: "talk", machine: nil, width: 1440, height: 900, dark: true))!
}

extension FeedbackContext {
  fileprivate static let sample = FeedbackContext(
    window: FeedbackWindow(place: "talk", machine: nil, width: 1440, height: 900, dark: true), version: "1.8.20",
    build: "2101", system: "Version 26.2", log: "a line")
}
