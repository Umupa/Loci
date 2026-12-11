import AppKit
import Foundation
import LociModel
import Observation
import SwiftUI
import Testing
import os

@testable import LociUI

/// Verifies page-switch isolation, single-mount conversations, cached host dispatch, and non-destructive tabs.
@MainActor
@Suite(.onStage(alone: true))
struct PageSwitchPerfTests {
  private static let noNextUpActions = NextUpActions(
    start: { _ in }, set: { _, _ in }, approve: { _, _ in }, undo: { _, _ in })

  @Test func nextUpBoardUpdatesOnlyTheHomeWhoseCardsChanged() {
    let board = NextUpBoard()
    let alpha = Home.project(EntityID())
    let beta = Home.project(EntityID())
    let card = NextUp(
      id: EntityID(), home: alpha, key: "k", kind: .ask(question: "q"), what: "event",
      shownAt: Timestamp(millisecondsSince1970: 1_000))
    let initial = NextUpDeckState(cards: [card], projects: [:], actions: Self.noNextUpActions)
    board.update(initial, for: alpha)
    board.update(NextUpDeckState(cards: [], projects: [:], actions: Self.noNextUpActions), for: beta)

    let betaNotified = OSAllocatedUnfairLock(initialState: false)
    withObservationTracking {
      _ = board.deck(for: beta)
    } onChange: {
      betaNotified.withLock { $0 = true }
    }
    board.update(NextUpDeckState(cards: [], projects: [:], actions: Self.noNextUpActions), for: alpha)
    #expect(!betaNotified.withLock { $0 })

    let alphaNotified = OSAllocatedUnfairLock(initialState: false)
    let sameEmpty = NextUpDeckState(cards: [], projects: [:], actions: Self.noNextUpActions)
    withObservationTracking {
      _ = board.deck(for: alpha)
    } onChange: {
      alphaNotified.withLock { $0 = true }
    }
    board.update(sameEmpty, for: alpha)
    #expect(!alphaNotified.withLock { $0 })
  }

  @Test func pageActivityRegistryLeavesUnrelatedKeptPagesUntouched() {
    let registry = PageActivityRegistry()
    let chat = SlidePage.home(.chat)
    let alpha = SlidePage.home(.project(EntityID()))
    let beta = SlidePage.home(.project(EntityID()))
    let kept: Set<SlidePage> = [chat, alpha, beta]

    registry.update(front: chat, onScreen: [chat], sliding: false, kept: kept)
    #expect(registry.activity(for: chat).isFront)
    #expect(registry.activity(for: chat).isOnScreen)
    #expect(!registry.activity(for: beta).isOnScreen)

    let betaChanged = OSAllocatedUnfairLock(initialState: false)
    withObservationTracking {
      let activity = registry.activity(for: beta)
      _ = (activity.isFront, activity.isOnScreen, activity.isSliding)
    } onChange: {
      betaChanged.withLock { $0 = true }
    }

    registry.update(front: alpha, onScreen: [chat, alpha], sliding: true, kept: kept)
    #expect(!betaChanged.withLock { $0 })
    #expect(registry.activity(for: alpha).isSliding)
    #expect(registry.activity(for: chat).isSliding)
    #expect(!registry.activity(for: beta).isSliding)

    registry.update(front: alpha, onScreen: [alpha], sliding: false, kept: kept)
    #expect(!registry.activity(for: chat).isOnScreen)
    #expect(!registry.activity(for: alpha).isSliding)
    #expect(registry.activity(for: alpha).isFront)
  }

  @Test func focusHubNotifiesOnlyTheTargetHome() {
    let hub = FocusHub()
    let alpha = Home.project(EntityID())
    let chatSlot = hub.slot(for: Home.chat.conversation)
    let alphaSlot = hub.slot(for: alpha.conversation)

    let chatNotified = OSAllocatedUnfairLock(initialState: false)
    withObservationTracking {
      _ = chatSlot.serial
    } onChange: {
      chatNotified.withLock { $0 = true }
    }

    hub.request(for: alpha)
    #expect(alphaSlot.serial == 1)
    #expect(chatSlot.serial == 0)
    #expect(!chatNotified.withLock { $0 })
  }

  @Test func keptTalkPageShortCircuitsDiffingWhenOnlyTheOpenHomeChanges() {
    let home = Home.project(EntityID())
    let visit = ConversationVisit()
    let callbacks = TalkPageCallbacks()
    let preferred = Binding.constant(true)

    let first = KeptTalkPage(
      home: home, pinned: ["a"], projectName: "Investing", projectsByID: [:],
      columnPreferredValue: true, columnPreferred: preferred, visit: visit, callbacks: callbacks)
    let second = KeptTalkPage(
      home: home, pinned: ["a"], projectName: "Investing", projectsByID: [:],
      columnPreferredValue: true, columnPreferred: preferred, visit: visit, callbacks: callbacks)
    let renamed = KeptTalkPage(
      home: home, pinned: ["a"], projectName: "Finance", projectsByID: [:],
      columnPreferredValue: true, columnPreferred: preferred, visit: visit, callbacks: callbacks)

    #expect(first == second)
    #expect(first != renamed)
  }

  @Test func deferredHostFastPathDeliversImmediatelyOnceResolved() async throws {
    let deferred = DeferredHost()
    let fake = FakeHost(try Sample(problems: false))
    await deferred.resolve(fake)

    var iterator = deferred.subscribe(CompanionName()).makeAsyncIterator()
    let first = await iterator.next()
    #expect(first?.value != nil)
  }

  @Test func runtimeCatalogDetectsAgentsOnlyOnceAcrossLoads() async throws {
    let activity = Activity()
    let fake = FakeHost(try Sample(problems: false), activity: activity)
    let catalog = RuntimeCatalog()

    await catalog.load(from: fake)
    let firstCount = activity.now.begun
    await catalog.load(from: fake)

    #expect(firstCount == 1)
    #expect(activity.now.begun == firstCount)
    #expect(!catalog.installations.isEmpty)
  }

  @Test func replyTextAndRichTextConformToEquatable() {
    #expect(
      ReplyText(text: "Hello", streaming: false, size: 15) == ReplyText(text: "Hello", streaming: false, size: 15))
    #expect(
      ReplyText(text: "Hello", streaming: false, size: 15) != ReplyText(text: "World", streaming: false, size: 15))
    #expect(RichText(markdown: "# Title", tables: .grid) == RichText(markdown: "# Title", tables: .grid))
    #expect(RichText(markdown: "# Title", tables: .grid) != RichText(markdown: "# Title", tables: .headerRule))
  }

  @Test func lateConversationArrivalKeepsTheSameComposerMounted() async throws {
    let feed = LateConversationFeed()
    let size = CGSize(width: 640, height: 600)
    let host = NSHostingView(
      rootView: LateConversationHost(feed: feed).frame(width: size.width, height: size.height)
        .lociHost(FakeHost(try Sample(problems: false))))
    let window = NSWindow(
      contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.contentView = host
    window.orderBack(nil)
    defer { window.orderOut(nil) }

    var beforeInput: NSView?
    try await eventually("the composer input view to appear") {
      beforeInput = Self.editableInput(in: host)
      return beforeInput != nil
    }
    let initialInput = try #require(beforeInput)
    let beforeScrollCount = Self.scrollViews(in: host).count

    let message = Message(
      id: EntityID(), at: Timestamp(millisecondsSince1970: 1_763_400_000_000),
      body: .prompt(Prompt(text: "Hello", purpose: .chat)))
    feed.conversation = Conversation(ref: .main, entries: [.message(message)], turn: nil)

    try await eventually("the conversation message scroll view to appear") {
      Self.scrollViews(in: host).count == beforeScrollCount + 1
    }
    let afterInput = try #require(Self.editableInput(in: host))
    #expect(initialInput === afterInput)
  }

  @Test func switchingBetweenLociScreenTabsKeepsVisitedSubscriptionsAlive() async throws {
    let activity = Activity()
    let fake = FakeHost(try Sample(problems: false), activity: activity)
    let suite = "loci-perf-tabs-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defaults.removePersistentDomain(forName: suite)
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(LociTab.models.rawValue, forKey: LociTab.key)

    let size = CGSize(width: 960, height: 760)
    let host = NSHostingView(
      rootView: LociScreen()
        .frame(width: size.width, height: size.height)
        .environment(\.locale, Locale(identifier: "en"))
        .environment(\.suppressMotion, true)
        .defaultAppStorage(defaults)
        .lociHost(fake))
    let window = NSWindow(
      contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.contentView = host
    window.orderBack(nil)
    defer { window.orderOut(nil) }

    try await eventually("the models tab subscription to start", within: .seconds(5)) {
      activity.watches(of: RuntimeOverview()) == 1
    }

    defaults.set(LociTab.timers.rawValue, forKey: LociTab.key)
    try await eventually("the timers tab subscription to start", within: .seconds(5)) {
      activity.watches(of: WatchTimers()) == 1
    }

    defaults.set(LociTab.models.rawValue, forKey: LociTab.key)
    try await Task.sleep(for: .milliseconds(250))

    #expect(activity.watches(of: RuntimeOverview()) == 1)
    #expect(activity.watches(of: WatchTimers()) == 1)
  }

  private static func editableInput(in view: NSView) -> NSView? {
    if let textView = view as? NSTextView, textView.isEditable { return textView }
    if let field = view as? NSTextField, field.isEditable { return field }
    return view.subviews.lazy.compactMap(editableInput(in:)).first
  }

  private static func scrollViews(in view: NSView) -> [NSScrollView] {
    var result: [NSScrollView] = []
    if let scroll = view as? NSScrollView { result.append(scroll) }
    for child in view.subviews { result.append(contentsOf: scrollViews(in: child)) }
    return result
  }
}

@MainActor
@Observable
private final class LateConversationFeed {
  var conversation: Conversation?
}

private struct LateConversationHost: View {
  let feed: LateConversationFeed

  var body: some View {
    ConversationView(
      conversation: feed.conversation, draft: .constant(nil), revealPassage: { _ in },
      send: { (_: OutgoingMessage) async throws(HostError) -> Done in Done() }, stop: {})
  }
}
