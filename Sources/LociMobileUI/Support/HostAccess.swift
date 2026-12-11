import LociModel
import SwiftUI

extension EnvironmentValues {
  /// Where every view gets its data and sends its commands.
  @Entry var host: any LociModel.Host = AbsentHost()
}

/// The host before `MobileRoot` hands over the real one: nothing to show, and nothing can be changed.
struct AbsentHost: LociModel.Host {
  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply { throw .offline }

  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> {
    AsyncStream { $0.finish() }
  }

  func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .offline }

  func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload { throw .offline }

  func localFile(_ place: LocalPlace) async -> LocalFile? { nil }

  func modelSettingsAccess() async -> (any ModelSettingsAccess)? { nil }
}

extension View {
  /// Keeps `feed` current with the subscription for as long as the view is shown.
  func subscribing<S: Subscription>(_ subscription: S, into feed: Binding<Feed<S.Value>?>) -> some View {
    modifier(Subscribing(subscription: subscription, feed: feed))
  }

  /// As `subscribing(_:into:)` once there is a subscription; until then `feed` stays empty.
  func subscribing<S: Subscription>(_ subscription: S?, into feed: Binding<Feed<S.Value>?>) -> some View {
    modifier(OptionalSubscribing(subscription: subscription, feed: feed))
  }
}

private struct OptionalSubscribing<S: Subscription>: ViewModifier {
  @Environment(\.host) private var host
  let subscription: S?
  @Binding var feed: Feed<S.Value>?

  func body(content: Content) -> some View {
    content.task(id: subscription) {
      guard let subscription else {
        if feed != nil { feed = nil }
        return
      }
      for await delivered in host.subscribe(subscription) where feed != delivered {
        feed = delivered
      }
    }
  }
}

private struct Subscribing<S: Subscription>: ViewModifier {
  @Environment(\.host) private var host
  let subscription: S
  @Binding var feed: Feed<S.Value>?

  func body(content: Content) -> some View {
    content.task(id: subscription) {
      for await delivered in host.subscribe(subscription) where feed != delivered {
        feed = delivered
      }
    }
  }
}

/// Holds a conversation stream apart from the outer frame so streaming tokens invalidate only chat views,
/// and the composer reads `isRunning` without re-evaluating on every token.
@MainActor
@Observable
final class ConversationStore {
  var feed: Feed<Conversation>?
  var isRunning = false

  func update(_ next: Feed<Conversation>) {
    if feed != next { feed = next }
    let running = next.value?.turn != nil
    if isRunning != running { isRunning = running }
  }
}

extension View {
  /// Streams `conversation` into `store` without mutating the caller's `@State`.
  func followingConversation(_ conversation: ConversationRef, into store: ConversationStore) -> some View {
    modifier(ConversationFollower(conversation: conversation, store: store))
  }
}

private struct ConversationFollower: ViewModifier {
  @Environment(\.host) private var host
  let conversation: ConversationRef
  let store: ConversationStore

  func body(content: Content) -> some View {
    content.task(id: conversation) {
      for await delivered in host.subscribe(OneConversation(conversation)) {
        store.update(delivered)
      }
    }
  }
}

extension Feed {
  var value: Value? {
    if case .value(let value) = self { return value }
    return nil
  }
}
