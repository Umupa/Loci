import AppKit
import Foundation
import LociModel
import SwiftUI
import Testing
import os

@testable import LociUI

/// Verifies Round 2 fixes: flipped stage hit-testing, per-home card anchors, runtime catalog retries,
/// dynamic spinning border colors, offscreen composer focus isolation, and cached tab decks.
@MainActor
@Suite(.onStage(alone: true))
struct PageDeckRegressionTests {
  @Test func pageDeckHitTestMatchesBottomControlAndRejectsMirroredTopCoordinate() async throws {
    let size = CGSize(width: 600, height: 500)
    let probe = HitProbeTarget()
    let controller = PageDeckController()
    let activities = PageActivityRegistry()
    let travel = PageTravel()

    let root = PageDeckStage(
      pages: [.home(.chat)], controller: controller, activities: activities, travel: travel,
      contentKey: { $0 }, onMade: { _ in }
    ) { _ in
      VStack(spacing: 0) {
        Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        HitProbeView(target: probe).frame(height: 60)
      }
    }
    .frame(width: size.width, height: size.height)

    let host = NSHostingView(rootView: root)
    let window = NSWindow(
      contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.contentView = host
    window.orderBack(nil)
    defer { window.orderOut(nil) }

    try await eventually("the bottom probe view to mount") {
      host.layoutSubtreeIfNeeded()
      return probe.view?.window != nil
    }
    let mountedProbe = try #require(probe.view)

    let bottomPoint = host.convert(
      NSPoint(x: size.width / 2, y: host.isFlipped ? size.height - 30 : 30), to: host.superview)
    let mirroredTopPoint = host.convert(
      NSPoint(x: size.width / 2, y: host.isFlipped ? 30 : size.height - 30), to: host.superview)

    let hitBottom = host.hitTest(bottomPoint)
    let hitMirroredTop = host.hitTest(mirroredTopPoint)

    #expect(hitBottom === mountedProbe || hitBottom?.isDescendant(of: mountedProbe) == true)
    #expect(hitMirroredTop !== mountedProbe && hitMirroredTop?.isDescendant(of: mountedProbe) != true)
  }

  @Test func tabDeckHitTestMatchesActiveTabBottomAndRejectsMirroredTopCoordinate() async throws {
    let size = CGSize(width: 400, height: 480)
    let probe = HitProbeTarget()
    let root = TabDeckStage(active: 0, tabs: [0, 1], contentKey: { $0 }) { tab in
      VStack(spacing: 0) {
        Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        if tab == 0 {
          HitProbeView(target: probe).frame(height: 60)
        } else {
          Color.clear.frame(height: 60)
        }
      }
    }
    .frame(width: size.width, height: size.height)

    let host = NSHostingView(rootView: root)
    let window = NSWindow(
      contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.contentView = host
    window.orderBack(nil)
    defer { window.orderOut(nil) }

    try await eventually("the tab deck probe view to mount") {
      host.layoutSubtreeIfNeeded()
      return probe.view?.window != nil
    }
    let mountedProbe = try #require(probe.view)

    let bottomPoint = host.convert(
      NSPoint(x: size.width / 2, y: host.isFlipped ? size.height - 30 : 30), to: host.superview)
    let mirroredTopPoint = host.convert(
      NSPoint(x: size.width / 2, y: host.isFlipped ? 30 : size.height - 30), to: host.superview)

    let hitBottom = host.hitTest(bottomPoint)
    let hitMirroredTop = host.hitTest(mirroredTopPoint)

    #expect(hitBottom === mountedProbe || hitBottom?.isDescendant(of: mountedProbe) == true)
    #expect(hitMirroredTop !== mountedProbe && hitMirroredTop?.isDescendant(of: mountedProbe) != true)
  }

  @Test func flightAnchorsIsolateCardFramesByHomeAndOffsetSealFramesByBarOrigin() {
    let anchors = FlightAnchors()
    let card = EntityID()
    let project = Home.project(EntityID())
    let chatFrame = CGRect(x: 40, y: 500, width: 260, height: 120)
    let projectFrame = CGRect(x: 900, y: 320, width: 260, height: 120)

    anchors.cards[CardAnchorKey(home: .chat, card: card)] = chatFrame
    anchors.cards[CardAnchorKey(home: project, card: card)] = projectFrame
    #expect(anchors.cardFrame(card, in: .chat) == chatFrame)
    #expect(anchors.cardFrame(card, in: project) == projectFrame)

    anchors.barOrigin = CGPoint(x: 420, y: 11)
    anchors.seals[project] = CGRect(x: 80, y: 5, width: 30, height: 30)
    anchors.newSeal = CGRect(x: 120, y: 5, width: 30, height: 30)
    #expect(anchors.sealFrame(for: project) == CGRect(x: 500, y: 16, width: 30, height: 30))
    #expect(anchors.newSealFrame == CGRect(x: 540, y: 16, width: 30, height: 30))
  }

  @Test func runtimeCatalogRetriesDetectAgentsAfterTransientFailure() async throws {
    let fake = FakeHost(try Sample(problems: false))
    let flaky = FlakyDetectHost(inner: fake)
    let catalog = RuntimeCatalog()

    await catalog.load(from: flaky)
    #expect(catalog.installations.isEmpty)
    #expect(flaky.attempts == 1)

    await catalog.load(from: flaky)
    #expect(!catalog.installations.isEmpty)
    #expect(flaky.attempts == 2)
  }

  @Test func spinningBorderViewReappliesColorsWhenConfiguredWithNewPalette() {
    let view = SpinningBorderView(
      cornerRadius: 12, lineWidth: 2, period: 1.5, colors: [.red, .blue], locations: [0, 1], paused: true)
    let initialLocations = (view.layer?.sublayers?.first as? CAGradientLayer)?.locations

    view.configure(
      cornerRadius: 12, lineWidth: 2, period: 1.5, colors: [.green, .yellow, .clear], locations: [0, 0.5, 1],
      paused: true)
    let updated = view.layer?.sublayers?.first as? CAGradientLayer

    #expect(initialLocations?.count == 2)
    #expect(updated?.locations?.count == 3)
    #expect(updated?.colors?.count == 3)
  }

  @Test func lociCopyCachesDistinctTranslationsPerLocale() {
    let zh = LociCopy.string("projects.chat", locale: Locale(identifier: "zh-Hans"))
    let en = LociCopy.string("projects.chat", locale: Locale(identifier: "en"))
    #expect(!zh.isEmpty)
    #expect(!en.isEmpty)
    #expect(zh != en)
    #expect(LociCopy.string("projects.chat", locale: Locale(identifier: "en")) == en)
  }

  @Test func companionPageHitTestHitsBottomComposerAndNotMirroredTopY() async throws {
    let size = CGSize(width: 900, height: 640)
    let fake = FakeHost(try Sample(problems: false))
    let memory = WindowMemory(
      recall: { WindowState() }, remember: { _ in }, recallProject: { nil }, rememberProject: { _ in })
    let root = CompanionPage(
      focusRequest: 0, attach: {}, opened: { _ in }, failed: { _ in }, columnPreferred: .constant(false),
      memory: memory, visits: ConversationVisits()
    )
    .frame(width: size.width, height: size.height)
    .environment(\.locale, Locale(identifier: "en"))
    .environment(\.suppressMotion, true)
    .lociHost(fake)

    let host = NSHostingView(rootView: root)
    let window = NSWindow(
      contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.contentView = host
    window.orderBack(nil)
    defer { window.orderOut(nil) }

    var input: NSView?
    try await eventually("the companion composer input to appear") {
      host.layoutSubtreeIfNeeded()
      input = Self.editableInput(in: host)
      return input?.window != nil && (input?.bounds.height ?? 0) > 0
    }
    let composer = try #require(input)
    let rectInHost = composer.convert(composer.bounds, to: host)
    let composerCenter = NSPoint(x: rectInHost.midX, y: rectInHost.midY)
    let mirroredCenter = NSPoint(x: rectInHost.midX, y: host.bounds.height - rectInHost.midY)

    let hitComposer = host.hitTest(host.convert(composerCenter, to: host.superview))
    let hitMirrored = host.hitTest(host.convert(mirroredCenter, to: host.superview))

    #expect(
      hitComposer === composer || hitComposer?.isDescendant(of: composer) == true
        || composer.isDescendant(of: hitComposer ?? NSView()))
    #expect(hitMirrored !== composer && hitMirrored?.isDescendant(of: composer) != true)
  }

  @Test func pageDeckSwipePreservesSublayerTransformAcrossRunLoopAndDisplayPasses() async throws {
    let size = CGSize(width: 1000, height: 600)
    let project = SlidePage.home(.project(EntityID()))
    let controller = PageDeckController()
    let activities = PageActivityRegistry()
    let travel = PageTravel()

    let root = PageDeckStage(
      pages: [.home(.chat), project], controller: controller, activities: activities, travel: travel,
      contentKey: { $0 }, onMade: { _ in }
    ) { _ in
      Color.clear
    }
    .frame(width: size.width, height: size.height)

    let host = NSHostingView(rootView: root)
    let window = NSWindow(
      contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.contentView = host
    window.orderBack(nil)
    defer { window.orderOut(nil) }

    try await eventually("both page containers to mount") {
      host.layoutSubtreeIfNeeded()
      return Self.slotContainers(in: host).count == 2
    }
    controller.applyImmediate(
      front: .home(.chat), slots: [.home(.chat): 0, project: 1], position: 0.55, resignOffscreen: false)
    for _ in 0..<3 {
      try await Task.sleep(for: .milliseconds(25))
      host.layoutSubtreeIfNeeded()
      host.displayIfNeeded()
    }

    let translations = Self.slotContainers(in: host).map { Int(($0.layer?.sublayerTransform.m41 ?? 0).rounded()) }
      .sorted()
    #expect(translations == [-550, 450])
  }

  private static func slotContainers(in view: NSView) -> [PageSlotContainer] {
    var result: [PageSlotContainer] = []
    if let container = view as? PageSlotContainer { result.append(container) }
    for child in view.subviews { result.append(contentsOf: slotContainers(in: child)) }
    return result
  }

  private static func editableInput(in view: NSView) -> NSView? {
    if let textView = view as? NSTextView, textView.isEditable { return textView }
    if let field = view as? NSTextField, field.isEditable { return field }
    return view.subviews.lazy.compactMap(editableInput(in:)).first
  }
}

@MainActor
private final class HitProbeTarget {
  weak var view: NSView?
}

private struct HitProbeView: NSViewRepresentable {
  let target: HitProbeTarget

  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    target.view = view
    return view
  }

  func updateNSView(_ nsView: NSView, context: Context) {
    target.view = nsView
  }
}

private final class FlakyDetectHost: LociModel.Host {
  private let inner: FakeHost
  private let state = OSAllocatedUnfairLock(initialState: 0)

  init(inner: FakeHost) {
    self.inner = inner
  }

  var attempts: Int {
    state.withLock { $0 }
  }

  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
    if command is DetectAgents {
      let attempt = state.withLock { count -> Int in
        count += 1
        return count
      }
      if attempt == 1 {
        throw HostError.storage("temporary detection error")
      }
    }
    return try await inner.run(command)
  }

  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> {
    inner.subscribe(subscription)
  }

  func upload(_ file: LocalFile) async throws(HostError) -> Upload { try await inner.upload(file) }

  func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload {
    try await inner.upload(bytes, named: name)
  }

  func localFile(_ place: LocalPlace) async -> LocalFile? { await inner.localFile(place) }
  func modelSettingsAccess() async -> (any ModelSettingsAccess)? { await inner.modelSettingsAccess() }
}
