import Foundation
import LociAgents
import LociMedia
import LociModel
import LociStore
import os

/// Takes feedback from the window: keeps it in `feedback/` first, then uploads its screen and opens an issue for
/// it. What cannot be sent now stays kept and goes, oldest first, when Loci starts and the next time feedback is
/// given.
public actor FeedbackOutbox: FeedbackDesk {
  private let environment: FeedbackEnvironment
  private var sending: Task<Void, Never>?

  private static let log = Logger(subsystem: "com.loci.native.dev", category: "feedback")

  public init(environment: FeedbackEnvironment) {
    self.environment = environment
  }

  public func file(_ feedback: Feedback) async throws(HostError) {
    let context = FeedbackContext(
      window: feedback.window, version: environment.about.version, build: environment.about.build,
      system: environment.about.system, log: await environment.log())
    do {
      _ = try environment.folder.keep(feedback, context: context, at: environment.now())
    } catch {
      throw .storage(error.localizedDescription)
    }
    Task { await sendWaiting() }
  }

  /// Sends whatever is kept and has no issue yet, after any sending already under way.
  public func sendWaiting() async {
    let previous = sending
    let next = Task {
      await previous?.value
      await sendAll()
    }
    sending = next
    await next.value
  }

  private func sendAll() async {
    let waiting = environment.folder.waiting()
    guard !waiting.isEmpty else { return }
    guard let settings = environment.bucket() else {
      Self.log.notice("\(waiting.count) feedback waiting: the bucket is not set up")
      return
    }
    let bucket = FeedbackBucket(settings: settings, network: environment.network)
    let issues = IssueTracker(network: environment.network, repository: environment.repository)
    for kept in waiting {
      do throws(FeedbackSendError) {
        try await send(kept, bucket: bucket, issues: issues)
      } catch {
        Self.log.error("feedback \(kept.folder.lastPathComponent, privacy: .public) waits: \(error.reason, privacy: .public)")
        return
      }
    }
  }

  private func send(_ kept: KeptFeedback, bucket: FeedbackBucket, issues: IssueTracker) async throws(FeedbackSendError) {
    var kept = kept
    if kept.screenAddress == nil {
      guard let png = try? Data(contentsOf: kept.screen) else { throw FeedbackSendError(reason: "no screen.png") }
      do {
        let address = try await bucket.upload(png: png, named: environment.name(), at: environment.now())
        kept = try environment.folder.recordScreen(at: address, for: kept)
      } catch let error as FetchError {
        throw FeedbackSendError(reason: "upload: \(error.reason)")
      } catch {
        throw FeedbackSendError(reason: "upload: \(error.localizedDescription)")
      }
    }
    guard let token = await environment.token() else { throw FeedbackSendError(reason: "gh is not signed in") }
    guard let screen = kept.screenAddress else { throw FeedbackSendError(reason: "no screen address") }
    let issue: URL
    do {
      issue = try await issues.open(
        title: FeedbackIssue.title(of: kept.note), body: FeedbackIssue.body(note: kept.note, screen: screen, context: kept.context),
        labels: [FeedbackIssue.label], token: token)
    } catch {
      throw FeedbackSendError(reason: "issue: \(error.reason)")
    }
    do {
      try environment.folder.recordIssue(issue, for: kept)
    } catch {
      throw FeedbackSendError(reason: "\(issue) opened, not recorded: \(error.localizedDescription)")
    }
  }
}

struct FeedbackSendError: Error {
  let reason: String
}
