import Foundation
import LociModel
import SwiftUI

/// The links shared to Loci that no Mac has taken yet, as the app shows them, and what the person can do with
/// one: try again after a refusal, or let it go.
public struct WaitingLinks: Sendable {
  public struct Entry: Hashable, Sendable, Identifiable {
    public let id: EntityID
    public let url: URL
    public let why: String?
    /// What the Mac answered when it would not take it.
    public let failure: HostError?

    public init(id: EntityID, url: URL, why: String?, failure: HostError?) {
      self.id = id
      self.url = url
      self.why = why
      self.failure = failure
    }

    /// Why the Mac would not take a link, in one line.
    static func reason(for failure: HostError) -> LocalizedStringResource {
      failure == .olderMac ? .share("share.olderMac") : .share("share.refused")
    }
  }

  /// What the line above the composer says.
  enum Summary: Hashable {
    case waiting(Int, mac: String)
    case refused(Int)
  }

  public let mac: String
  public let entries: [Entry]
  let retry: @MainActor @Sendable (EntityID) -> Void
  let remove: @MainActor @Sendable (EntityID) -> Void

  public init(
    mac: String, entries: [Entry], retry: @escaping @MainActor @Sendable (EntityID) -> Void = { _ in },
    remove: @escaping @MainActor @Sendable (EntityID) -> Void = { _ in }
  ) {
    self.mac = mac
    self.entries = entries
    self.retry = retry
    self.remove = remove
  }

  public static let none = WaitingLinks(mac: "", entries: [])

  /// A refusal is what needs the person, so it is what the line says when there is one.
  var summary: Summary? {
    let refused = entries.filter { $0.failure != nil }.count
    if refused > 0 { return .refused(refused) }
    return entries.isEmpty ? nil : .waiting(entries.count, mac: mac)
  }
}

extension EnvironmentValues {
  @Entry var waitingLinks = WaitingLinks.none
}

extension View {
  /// Shows the links shared to Loci that are still waiting, above the composer.
  public func waitingLinks(_ links: WaitingLinks) -> some View {
    environment(\.waitingLinks, links)
  }
}

extension LocalizedStringResource {
  /// Words of sharing to Loci, from their own table in this module.
  static func share(_ key: String.LocalizationValue) -> LocalizedStringResource {
    LocalizedStringResource(key, table: "Share", bundle: .atURL(Bundle.module.bundleURL))
  }
}
