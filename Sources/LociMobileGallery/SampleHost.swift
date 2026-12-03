import Foundation
import LociModel

/// A host with the gallery's made-up library: every subscription delivers its sample once, every command is
/// taken and changes nothing.
struct SampleHost: LociModel.Host {
  let samples: Samples

  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
    if let preview = command as? ReadLinkPreview, let reply = samples.preview(of: preview.url) as? C.Reply {
      return reply
    }
    if let reply = samples.shelf?.reply(to: command) { return reply }
    if let reply = Done() as? C.Reply { return reply }
    throw .invalidRequest("the gallery only shows")
  }

  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> {
    let value = samples.value(for: subscription)
    return AsyncStream { continuation in
      if let value { continuation.yield(.value(value)) }
    }
  }

  func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .invalidRequest("the gallery only shows") }

  func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload {
    throw .invalidRequest("the gallery only shows")
  }

  func localFile(_ place: LocalPlace) async -> LocalFile? { nil }

  func modelSettingsAccess() async -> (any ModelSettingsAccess)? { nil }
}

extension Samples {
  func value<S: Subscription>(for subscription: S) -> S.Value? {
    let value: Any? =
      switch subscription {
      case let watch as WatchPanelColumn: column(of: watch.home)
      case let watch as WatchNextUps: deck(of: watch.home)
      case let watch as OneConversation: conversation(watch.conversation)
      case is WatchProjects: bar
      case is CompanionName: "Loci"
      case let watch as WatchSourceHistory: history(watch.field, range: watch.range)
      case is AllItems: shelf?.items
      case let watch as OneItem: shelf?.page(of: watch.item)
      case let watch as NotesOn: watch.content == .item(SampleShelf.articleID) ? shelf?.notes : []
      default: nil
      }
    return value as? S.Value
  }
}
