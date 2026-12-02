import Foundation
import LociAgents
import LociMedia
import LociModel
import LociStore
import OSLog

/// What sending feedback takes from the outside world, so tests can choose it.
public struct FeedbackEnvironment: Sendable {
  public let folder: FeedbackFolder
  /// Where screens go; `nil` while `secrets/feedback-bucket.json` is missing or unreadable.
  public let bucket: @Sendable () -> FeedbackBucket.Settings?
  /// The token `gh` is signed in with; `nil` when it is not.
  public let token: @Sendable () async -> String?
  public let network: any Network
  public let repository: String
  public let about: About
  /// What Loci logged in the last few minutes.
  public let log: @Sendable () async -> String
  public let now: @Sendable () -> Date
  /// A new name for a screen in the bucket.
  public let name: @Sendable () -> String

  public init(
    folder: FeedbackFolder, bucket: @escaping @Sendable () -> FeedbackBucket.Settings?,
    token: @escaping @Sendable () async -> String?, network: any Network, repository: String = IssueTracker.loci,
    about: About, log: @escaping @Sendable () async -> String, now: @escaping @Sendable () -> Date = Date.init,
    name: @escaping @Sendable () -> String = {
      var generator = SystemRandomNumberGenerator()
      return FeedbackBucket.name(using: &generator)
    }
  ) {
    self.folder = folder
    self.bucket = bucket
    self.token = token
    self.network = network
    self.repository = repository
    self.about = about
    self.log = log
    self.now = now
    self.name = name
  }

  /// Which Loci and which macOS.
  public struct About: Hashable, Sendable {
    public let version: String
    public let build: String
    public let system: String

    public init(version: String, build: String, system: String) {
      self.version = version
      self.build = build
      self.system = system
    }
  }

  /// This Mac: feedback in the data folder at `data`, the bucket in `secrets`, `gh`'s login, and Loci's own log.
  public static func system(data: URL, secrets: Secrets, bundle: Bundle = .main) -> FeedbackEnvironment {
    FeedbackEnvironment(
      folder: .inData(data),
      bucket: {
        (try? secrets.folder.feedbackBucket()).flatMap {
          try? JSONDecoder().decode(FeedbackBucket.Settings.self, from: $0)
        }
      },
      token: { await GitHubCLI(search: await AgentSearch.forThisMac()).login()?.token },
      network: SystemNetwork(),
      about: About(
        version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown",
        build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown",
        system: ProcessInfo.processInfo.operatingSystemVersionString),
      log: { RecentLog.read(since: Date.now.addingTimeInterval(-5 * 60)) })
  }
}

/// Loci's own log entries since a moment, one line each.
enum RecentLog {
  static func read(since start: Date) -> String {
    guard let store = try? OSLogStore(scope: .currentProcessIdentifier),
      let entries = try? store.getEntries(
        at: store.position(date: start),
        matching: NSPredicate(format: "subsystem BEGINSWITH %@ OR subsystem == %@", "com.loci", "Loci"))
    else { return "" }
    return entries.compactMap { entry -> String? in
      guard let entry = entry as? OSLogEntryLog else { return nil }
      return "\(entry.date.formatted(.iso8601)) [\(entry.category)] \(entry.composedMessage)"
    }
    .joined(separator: "\n")
  }
}
