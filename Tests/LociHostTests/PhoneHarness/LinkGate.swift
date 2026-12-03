import Foundation
import LociModel
import Synchronization

@testable import LociHost

/// This Mac's host as the phone reaches it, except that while a refusal is set it will not take a link into
/// the library, answering as a Mac that cannot take it does.
final class LinkGate: LociModel.Host {
  private let base: LocalHost
  private let refusal = Mutex<String?>(nil)

  init(_ base: LocalHost) {
    self.base = base
  }

  /// Refuses every link from now on with `reason`; `nil` takes them again.
  func refuse(with reason: String?) {
    refusal.withLock { $0 = reason }
  }

  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
    if command is AddLink, let reason = refusal.withLock({ $0 }) { throw .invalidRequest(reason) }
    return try await base.run(command)
  }

  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> {
    base.subscribe(subscription)
  }

  func upload(_ file: LocalFile) async throws(HostError) -> Upload {
    try await base.upload(file)
  }

  func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload {
    try await base.upload(bytes, named: name)
  }

  func localFile(_ place: LocalPlace) async -> LocalFile? {
    await base.localFile(place)
  }

  func modelSettingsAccess() async -> (any ModelSettingsAccess)? {
    await base.modelSettingsAccess()
  }
}

extension HarnessCommand {
  /// Whether the Mac takes the links the phone shares.
  static let sharing: [HarnessCommand] = [
    doing("refuse-links") { mac, args in mac.links.refuse(with: try args.text("reason")) },
    doing("take-links") { mac, _ in mac.links.refuse(with: nil) },
  ]
}
