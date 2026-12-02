import Foundation

/// A problem met in Loci, as the window hands it over: what kind it is, a title, what else was said, the pictures
/// that go with it, and where the window was.
public struct Feedback: Codable, Hashable, Sendable {
  public let kind: FeedbackKind
  /// Trimmed and never empty.
  public let title: String
  /// Trimmed; empty when nothing more was said.
  public let details: String
  /// PNGs in the order they were attached: the window as it was with the boxes drawn on it, unless it was taken off,
  /// then any pasted or dropped in.
  public let pictures: [Data]
  public let window: FeedbackWindow

  /// `nil` without a title.
  public init?(
    kind: FeedbackKind, title: String, details: String = "", pictures: [Data] = [], window: FeedbackWindow
  ) {
    let named = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !named.isEmpty else { return nil }
    self.kind = kind
    self.title = named
    self.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
    self.pictures = pictures
    self.window = window
  }
}

/// What feedback is about, which becomes the issue's label beside `feedback`.
public enum FeedbackKind: String, Codable, CaseIterable, Hashable, Sendable {
  case bug, feature, performance, design, other

  /// The repository's label for it; `nil` when `feedback` alone says it.
  public var label: String? {
    switch self {
    case .bug: "bug"
    case .feature: "enhancement"
    case .performance: "performance"
    case .design: "design"
    case .other: nil
    }
  }
}

/// What became of feedback after it was handed over.
public enum FeedbackOutcome: Hashable, Sendable {
  /// It is an issue now.
  case opened(URL)
  /// It is kept on this Mac and goes again later.
  case waiting
  /// It could not even be kept.
  case lost
}

/// Where the window was when feedback was given.
public struct FeedbackWindow: Codable, Hashable, Sendable {
  /// What the sidebar had selected and the pages opened on it, as the window remembers them.
  public let place: String
  /// The Mac the window was showing; `nil` is this one.
  public let machine: String?
  public let width: Int
  public let height: Int
  public let dark: Bool

  public init(place: String, machine: String?, width: Int, height: Int, dark: Bool) {
    self.place = place
    self.machine = machine
    self.width = width
    self.height = height
    self.dark = dark
  }
}

/// Everything feedback carries besides what was said and the pictures: its kind, the window, which Loci and macOS,
/// and what Loci logged just before.
public struct FeedbackContext: Codable, Hashable, Sendable {
  public let kind: FeedbackKind
  public let window: FeedbackWindow
  public let version: String
  public let build: String
  public let system: String
  public let log: String

  public init(
    kind: FeedbackKind, window: FeedbackWindow, version: String, build: String, system: String, log: String
  ) {
    self.kind = kind
    self.window = window
    self.version = version
    self.build = build
    self.system = system
    self.log = log
  }
}

/// Where the window hands feedback to.
public protocol FeedbackDesk: Sendable {
  /// Keeps the feedback on this Mac, then sends it after anything kept earlier, and says what became of it.
  func file(_ feedback: Feedback) async -> FeedbackOutcome
  /// The issues opened from now on for feedback kept earlier and sent later.
  func sentLater() -> AsyncStream<URL>
}

/// Feedback that goes nowhere: previews and snapshots.
public struct NoFeedbackDesk: FeedbackDesk {
  public init() {}

  public func file(_ feedback: Feedback) async -> FeedbackOutcome { .waiting }

  public func sentLater() -> AsyncStream<URL> {
    AsyncStream { $0.finish() }
  }
}
