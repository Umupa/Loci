import Foundation
import LociAgents
import LociMedia
import LociModel
import LociStore
import os

/// Takes feedback from the window: keeps it in `feedback/` first, then uploads its pictures and opens an issue for
/// it. What cannot be sent now stays kept and goes, oldest first, when Loci starts and the next time feedback is
/// given.
public actor FeedbackOutbox: FeedbackDesk {
  private let environment: FeedbackEnvironment
  private var sending: Task<Void, Never>?
  private var listeners: [UUID: AsyncStream<URL>.Continuation] = [:]
  /// Kept feedback whose sender waits to hear what became of it, by folder name.
  private var awaited: Set<String> = []
  private var opened: [String: URL] = [:]

  private static let log = Logger(subsystem: "com.loci.native.dev", category: "feedback")

  public init(environment: FeedbackEnvironment) {
    self.environment = environment
  }

  public nonisolated func sentLater() -> AsyncStream<URL> {
    let (stream, continuation) = AsyncStream<URL>.makeStream()
    let id = UUID()
    Task { await listen(id, continuation) }
    continuation.onTermination = { _ in Task { await self.stopListening(id) } }
    return stream
  }

  private func listen(_ id: UUID, _ continuation: AsyncStream<URL>.Continuation) {
    listeners[id] = continuation
  }

  private func stopListening(_ id: UUID) {
    listeners[id] = nil
  }

  public func file(_ feedback: Feedback) async -> FeedbackOutcome {
    let context = FeedbackContext(
      kind: feedback.kind, window: feedback.window, version: environment.about.version, build: environment.about.build,
      system: environment.about.system, log: await environment.log())
    let name: String
    do {
      name = try environment.folder.keep(feedback, context: context, at: environment.now()).folder.lastPathComponent
    } catch {
      Self.log.error("feedback could not be kept: \(error.localizedDescription, privacy: .public)")
      return .lost
    }
    awaited.insert(name)
    await sendWaiting()
    awaited.remove(name)
    return opened.removeValue(forKey: name).map(FeedbackOutcome.opened) ?? .waiting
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
    let bucket = environment.bucket().map { FeedbackBucket(settings: $0, network: environment.network) }
    let issues = IssueTracker(network: environment.network, repository: environment.repository)
    for kept in waiting {
      let name = kept.folder.lastPathComponent
      do throws(FeedbackSendError) {
        let issue = try await send(kept, bucket: bucket, issues: issues)
        if awaited.contains(name) {
          opened[name] = issue
        } else {
          for listener in listeners.values { listener.yield(issue) }
        }
      } catch {
        Self.log.error("feedback \(name, privacy: .public) waits: \(error.reason, privacy: .public)")
        return
      }
    }
  }

  private func send(_ kept: KeptFeedback, bucket: FeedbackBucket?, issues: IssueTracker) async throws(FeedbackSendError)
    -> URL
  {
    var kept = kept
    for picture in kept.pictures.dropFirst(kept.uploaded.count) {
      guard let bucket else { throw FeedbackSendError(reason: "the bucket is not set up") }
      guard let png = try? Data(contentsOf: picture) else {
        throw FeedbackSendError(reason: "\(picture.lastPathComponent) unreadable")
      }
      do {
        let address = try await bucket.upload(png: png, named: environment.name(), at: environment.now())
        kept = try environment.folder.recordUpload(at: address, for: kept)
      } catch let error as FetchError {
        throw FeedbackSendError(reason: "upload: \(error.reason)")
      } catch {
        throw FeedbackSendError(reason: "upload: \(error.localizedDescription)")
      }
    }
    guard let token = await environment.token() else { throw FeedbackSendError(reason: "gh is not signed in") }
    let issue: URL
    do {
      issue = try await issues.open(
        title: FeedbackIssue.title(of: kept.title),
        body: FeedbackIssue.body(details: kept.details, pictures: kept.uploaded, context: kept.context),
        labels: [FeedbackIssue.label] + [kept.context.kind.label].compactMap { $0 }, token: token)
    } catch {
      throw FeedbackSendError(reason: "issue: \(error.reason)")
    }
    do {
      try environment.folder.recordIssue(issue, for: kept)
    } catch {
      throw FeedbackSendError(reason: "\(issue) opened, not recorded: \(error.localizedDescription)")
    }
    return issue
  }
}

struct FeedbackSendError: Error {
  let reason: String
}
