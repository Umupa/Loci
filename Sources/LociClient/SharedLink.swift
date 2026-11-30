import Foundation
import LociModel

/// A link shared to Loci from another app, waiting for a Mac to take it into its library.
public struct SharedLink: Hashable, Codable, Sendable, Identifiable {
  public let id: EntityID
  public let machine: MachineID
  public let url: URL
  /// Why the person keeps it, in their own sentence.
  public let why: String?
  public let at: Timestamp
  /// A delivery went out, so the Mac may have it even though no answer came back.
  public var attempted: Bool
  /// What the Mac answered when it would not take it; it then waits for the person to try again.
  public var failure: HostError?

  public init(
    id: EntityID, machine: MachineID, url: URL, why: String?, at: Timestamp, attempted: Bool = false,
    failure: HostError? = nil
  ) {
    self.id = id
    self.machine = machine
    self.url = url
    self.why = why
    self.at = at
    self.attempted = attempted
    self.failure = failure
  }

  var command: AddLink { AddLink(url: url, why: why) }
}

extension MachineFolder {
  var sharesFile: URL { root.appending(path: "shares.json") }

  /// The links waiting, oldest first.
  public func shares() -> [SharedLink] {
    list(sharesFile)
  }

  public func queue(_ link: SharedLink) throws {
    try change(sharesFile) { (links: [SharedLink]) in links + [link] }
  }

  public func remove(_ link: EntityID) throws {
    try change(sharesFile) { (links: [SharedLink]) in links.filter { $0.id != link } }
  }

  /// Lets a link the Mac refused be sent again.
  public func retry(_ link: EntityID) throws {
    try changeShare(link) { $0.failure = nil }
  }

  public func markAttempted(_ link: EntityID) throws {
    try changeShare(link) { $0.attempted = true }
  }

  func refuse(_ link: EntityID, with error: HostError) throws {
    try changeShare(link) { $0.failure = error }
  }

  private func changeShare(_ id: EntityID, _ change: (inout SharedLink) -> Void) throws {
    try self.change(sharesFile) { (links: [SharedLink]) in
      links.map { link in
        guard link.id == id else { return link }
        var changed = link
        change(&changed)
        return changed
      }
    }
  }
}

/// Delivers shared links to a Mac.
public enum ShareSender {
  /// What becomes of a link after one try.
  enum Outcome {
    case taken
    case refused(HostError)
    case waiting
    case offline
  }

  /// Sends the links waiting for a Mac, in order, skipping those it refused until they are tried again. A link
  /// that may have arrived already counts as taken when the library has an item from its address; the first
  /// that finds the Mac offline stops the sending.
  public static func send(from folder: MachineFolder, on machine: MachineID, to host: any LociModel.Host) async {
    var library: Set<URL>?
    for link in folder.shares() where link.machine == machine && link.failure == nil {
      if link.attempted {
        if library == nil { library = await addresses(on: host) }
        guard let known = library else { return }
        if known.contains(link.url) {
          try? folder.remove(link.id)
          continue
        }
      }
      if case .offline = await settle(link.id, outcome: await attempt(link, on: host), in: folder) { return }
    }
  }

  /// Delivers one link at once, as the share extension does after its card closes. It is marked as attempted
  /// before it goes out, so a delivery cut short is checked against the library before it is sent again.
  public static func deliver(_ id: EntityID, from folder: MachineFolder, to host: any LociModel.Host) async {
    guard let link = folder.shares().first(where: { $0.id == id }) else { return }
    try? folder.markAttempted(id)
    _ = await settle(id, outcome: await attempt(link, on: host), in: folder)
  }

  private static func attempt(_ link: SharedLink, on host: any LociModel.Host) async -> Outcome {
    do throws(HostError) {
      _ = try await host.run(link.command)
      return .taken
    } catch .offline {
      return .offline
    } catch .invalidRequest(let reason) {
      return .refused(.invalidRequest(reason))
    } catch .notFound(let what) {
      return .refused(.notFound(what))
    } catch .olderMac {
      return .refused(.olderMac)
    } catch {
      return .waiting
    }
  }

  private static func settle(_ id: EntityID, outcome: Outcome, in folder: MachineFolder) async -> Outcome {
    switch outcome {
    case .taken: try? folder.remove(id)
    case .refused(let error): try? folder.refuse(id, with: error)
    case .waiting, .offline: break
    }
    return outcome
  }

  private static func addresses(on host: any LociModel.Host) async -> Set<URL>? {
    guard let items = try? await host.run(ListItems()) else { return nil }
    return Set(items.compactMap(\.source))
  }
}
