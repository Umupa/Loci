import Foundation
import LociMedia
import LociModel
import LociStore
import Synchronization
import Testing

@testable import LociHost

struct FeedbackOutboxTests {
  private let folder = FeedbackFolder(
    root: FileManager.default.temporaryDirectory.appending(path: "loci-feedback-\(UUID().uuidString)"))

  @Test func feedbackBecomesAnIssueWithItsScreenAndWhereTheWindowWas() async throws {
    let network = FeedbackNetwork()
    let outbox = FeedbackOutbox(environment: environment(network))
    try await outbox.file(.sample)
    await outbox.sendWaiting()
    #expect(network.uploads == ["https://r2.example.com/loci-feedback/screen-1.png"])
    let issue = try #require(network.issues.first)
    #expect(issue.title == "The sidebar jumps when a reply streams")
    #expect(issue.labels == ["feedback"])
    #expect(issue.body.hasPrefix("The sidebar jumps when a reply streams\nTwice today."))
    #expect(issue.body.contains("![screen](https://fb.example.com/screen-1.png)"))
    #expect(issue.body.contains("| Version | 1.8.20 (2101) |"))
    #expect(issue.body.contains("| Place | `library(article)` |"))
    #expect(issue.body.contains("| Window | 1440×900, dark |"))
    #expect(issue.body.contains("[updates] looked"))
    #expect(folder.waiting().isEmpty)
  }

  @Test func feedbackGivenOfflineIsKeptAndSentNextTime() async throws {
    let network = FeedbackNetwork()
    network.offline = true
    let outbox = FeedbackOutbox(environment: environment(network))
    try await outbox.file(.sample)
    await outbox.sendWaiting()
    #expect(folder.waiting().count == 1)
    network.offline = false
    await outbox.sendWaiting()
    #expect(network.issues.count == 1)
    #expect(folder.waiting().isEmpty)
  }

  @Test func aScreenAlreadyUploadedIsNotUploadedAgainWhenOnlyTheIssueFailed() async throws {
    let network = FeedbackNetwork()
    let signedIn = Mutex(false)
    let outbox = FeedbackOutbox(environment: environment(network, token: { signedIn.withLock { $0 } ? "t0k" : nil }))
    try await outbox.file(.sample)
    await outbox.sendWaiting()
    #expect(network.issues.isEmpty)
    signedIn.withLock { $0 = true }
    await outbox.sendWaiting()
    #expect(network.uploads.count == 1)
    #expect(network.issues.count == 1)
  }

  @Test func withoutTheBucketFeedbackStaysKept() async throws {
    let network = FeedbackNetwork()
    let outbox = FeedbackOutbox(environment: environment(network, bucket: nil))
    try await outbox.file(.sample)
    await outbox.sendWaiting()
    #expect(network.uploads.isEmpty)
    #expect(folder.waiting().count == 1)
  }

  @Test func aVeryLongLogIsCutSoTheIssueStaysUnderGitHubsLimit() {
    let context = FeedbackContext(
      window: Feedback.sample.window, version: "1", build: "1", system: "26",
      log: String(repeating: "x", count: 100_000))
    let body = FeedbackIssue.body(note: "n", screen: URL(string: "https://fb.example.com/a.png")!, context: context)
    #expect(body.count < 65_536)
  }

  private func environment(
    _ network: FeedbackNetwork, bucket: FeedbackBucket.Settings? = .sample,
    token: @escaping @Sendable () -> String? = { "t0k" }
  ) -> FeedbackEnvironment {
    let names = Mutex(0)
    return FeedbackEnvironment(
      folder: folder, bucket: { bucket }, token: { token() }, network: network, repository: "o/r",
      about: .init(version: "1.8.20", build: "2101", system: "Version 26.2"),
      log: { "2026-12-01T03:02:05Z [updates] looked" }, now: { Date(timeIntervalSince1970: 1_764_558_125) },
      name: { "screen-\(names.withLock { $0 += 1; return $0 }).png" })
  }
}

extension Feedback {
  fileprivate static let sample = Feedback(
    note: "The sidebar jumps when a reply streams\nTwice today.", screen: Data("PNG".utf8),
    window: FeedbackWindow(place: "library(article)", machine: nil, width: 1440, height: 900, dark: true))!
}

extension FeedbackBucket.Settings {
  fileprivate static let sample = FeedbackBucket.Settings(
    bucket: "loci-feedback", endpoint: URL(string: "https://r2.example.com")!,
    publicOrigin: URL(string: "https://fb.example.com")!, accessKeyId: "id", secretAccessKey: "secret")
}

/// The bucket and GitHub, which can both go offline.
private final class FeedbackNetwork: Network {
  struct Issue: Decodable {
    let title: String
    let body: String
    let labels: [String]
  }

  private let state = Mutex<(offline: Bool, uploads: [String], issues: [Issue])>((false, [], []))

  var offline: Bool {
    get { state.withLock { $0.offline } }
    set { state.withLock { $0.offline = newValue } }
  }

  var uploads: [String] { state.withLock { $0.uploads } }
  var issues: [Issue] { state.withLock { $0.issues } }

  func data(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse) {
    guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil)
    else { throw FetchError(reason: "no address") }
    if offline { throw FetchError(reason: "offline") }
    if url.host() == "api.github.com" {
      guard let body = request.httpBody, let issue = try? JSONDecoder().decode(Issue.self, from: body) else {
        throw FetchError(reason: "HTTP 422")
      }
      let number = state.withLock { state in
        state.issues.append(issue)
        return state.issues.count
      }
      return (Data(#"{"html_url":"https://github.com/o/r/issues/\#(number)"}"#.utf8), response)
    }
    state.withLock { $0.uploads.append(url.absoluteString) }
    return (Data(), response)
  }

  func download(_ request: URLRequest, progress: @escaping @Sendable (Fraction?) -> Void) async throws(FetchError)
    -> URL
  {
    throw FetchError(reason: "no downloads here")
  }
}
