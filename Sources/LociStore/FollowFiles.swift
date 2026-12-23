import Foundation
import LociModel

/// HTTP conditional-request validators remembered for a followed feed so unchanged polls return 304.
public struct FollowValidator: Codable, Hashable, Sendable {
  public var etag: String?
  public var lastModified: String?

  public init(etag: String? = nil, lastModified: String? = nil) {
    self.etag = etag
    self.lastModified = lastModified
  }

  public var isEmpty: Bool { (etag ?? "").isEmpty && (lastModified ?? "").isEmpty }
}

/// `follows.json` at the top of the Loci folder: who the person follows. A file, so the follows outlive the
/// database; their episodes are in the database and are read again.
extension Store {
  static let followsFile = "follows.json"
  static let followValidatorsFile = ".follow-validators.json"

  private var followsURL: URL { root.appending(path: Self.followsFile) }
  private var followValidatorsURL: URL { root.appending(path: Self.followValidatorsFile) }

  /// The follows in the order they were followed; none when the file is missing or cannot be read.
  public func follows() -> [Follow] {
    (try? decodeJSON([Follow].self, at: followsURL)) ?? []
  }

  /// Rewrites `follows.json` with the change, and gives the follows after it.
  @discardableResult
  public func changeFollows(_ change: (inout [Follow]) throws -> Void) throws -> [Follow] {
    var follows = follows()
    try change(&follows)
    try write(Formats.document(follows), to: followsURL)
    return follows
  }

  public func followValidator(for follow: EntityID) -> FollowValidator {
    let all = (try? decodeJSON([String: FollowValidator].self, at: followValidatorsURL)) ?? [:]
    return all[follow.description] ?? FollowValidator()
  }

  public func saveFollowValidator(_ validator: FollowValidator, for follow: EntityID) {
    var all = (try? decodeJSON([String: FollowValidator].self, at: followValidatorsURL)) ?? [:]
    if validator.isEmpty {
      guard all.removeValue(forKey: follow.description) != nil else { return }
    } else {
      guard all[follow.description] != validator else { return }
      all[follow.description] = validator
    }
    try? write(Formats.document(all), to: followValidatorsURL)
  }

  public func forgetFollowValidator(_ follow: EntityID) {
    saveFollowValidator(FollowValidator(), for: follow)
  }
}
