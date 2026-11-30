import Foundation
import LociModel

/// What the phone last saw of its Mac, kept in the shared container for the widgets and live activities to
/// show while the app is not running: a few home panels reduced to what a widget draws, and the next-up cards
/// that have a deadline.
public struct Glance: Hashable, Codable, Sendable {
  public let mac: Machine
  /// Whether the Mac could be reached when this was written.
  public let online: Bool
  public let companion: String
  /// The companion's picture, small enough for a widget; `nil` when there is none or it was too large.
  public let avatar: Data?
  public let panels: [GlancePanel]
  /// Cards that can still be acted on and have a deadline, soonest first.
  public let deadlines: [GlanceDeadline]
  public let writtenAt: Timestamp

  /// The most panels kept; a widget is set to one of them.
  public static let mostPanels = 6
  public static let mostLines = 8
  public static let largestAvatar = 64 * 1024

  public func encoded() throws -> Data {
    try JSONEncoder().encode(self)
  }

  public static func decoded(from data: Data) throws -> Glance {
    try JSONDecoder().decode(Glance.self, from: data)
  }
}

/// A panel as a widget draws it.
public struct GlancePanel: Hashable, Codable, Sendable, Identifiable {
  public let ref: PanelRef
  public let title: String
  /// The first site the panel reads, by domain.
  public let source: String?
  public let rows: [GlanceRow]

  public var id: String { ref.key }
}

/// The rows a widget can draw. Charts, pictures and the rest stay in the app.
public enum GlanceRow: Hashable, Codable, Sendable {
  case sentence(String)
  case cells([PanelCell])
  case prominent(title: String, subtitle: String?)
  /// The titles of a list's first lines.
  case lines([String])
  case items(section: String, checks: Bool, [PanelItem])
}

/// A next-up card with a deadline, as the countdown shows it.
public struct GlanceDeadline: Hashable, Codable, Sendable, Identifiable {
  public let id: EntityID
  public let what: String
  public let deadline: Timestamp
  /// When it came to the top; the countdown's bar starts here.
  public let since: Timestamp

  public init(id: EntityID, what: String, deadline: Timestamp, since: Timestamp) {
    self.id = id
    self.what = what
    self.deadline = deadline
    self.since = since
  }
}
