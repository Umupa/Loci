import Foundation

/// A problem met in Loci, as the window hands it over: what was said, what the window looked like with the boxes
/// drawn on it, and where the window was.
public struct Feedback: Codable, Hashable, Sendable {
  /// What was said, trimmed and never empty.
  public let note: String
  /// A PNG of Loci's windows as they were, with the boxes drawn in.
  public let screen: Data
  public let window: FeedbackWindow

  /// `nil` when nothing was said.
  public init?(note: String, screen: Data, window: FeedbackWindow) {
    let said = note.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !said.isEmpty else { return nil }
    self.note = said
    self.screen = screen
    self.window = window
  }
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

/// Everything feedback carries besides what was said and the screen: the window, which Loci and macOS, and what
/// Loci logged just before.
public struct FeedbackContext: Codable, Hashable, Sendable {
  public let window: FeedbackWindow
  public let version: String
  public let build: String
  public let system: String
  public let log: String

  public init(window: FeedbackWindow, version: String, build: String, system: String, log: String) {
    self.window = window
    self.version = version
    self.build = build
    self.system = system
    self.log = log
  }
}

/// Where the window hands feedback to.
public protocol FeedbackDesk: Sendable {
  /// Keeps the feedback on this Mac and sends it on in the background. Throws only when it could not be kept.
  func file(_ feedback: Feedback) async throws(HostError)
}

/// Feedback that goes nowhere: previews and snapshots.
public struct NoFeedbackDesk: FeedbackDesk {
  public init() {}

  public func file(_ feedback: Feedback) async throws(HostError) {}
}
