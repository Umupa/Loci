import AppKit
import LociModel
import SwiftUI

/// Snapshot of value-typed environment keys that should trigger an update on a hosted page or tab.
/// Reference-typed `@Observable` stores and `UserDefaults` propagate directly without reassigning `rootView`.
struct PageEnvironmentKey: Equatable {
  let colorScheme: ColorScheme
  let locale: Locale
  let reducesMotion: Bool
  let suppressMotion: Bool
  let changesAllowed: Bool
  let sidebarShown: Bool
  let companionName: String
  let lociFace: LociFace
  let companionNow: CompanionNow
  let companionHomeShown: Bool
  let controlActiveState: ControlActiveState
  let dynamicTypeSize: DynamicTypeSize
  let displayScale: CGFloat
  let fixedNow: Date?
  let hasStandIns: Bool
  let offlineName: String?
  let machineAway: Bool

  init(_ env: EnvironmentValues) {
    colorScheme = env.colorScheme
    locale = env.locale
    reducesMotion = env.reducesMotion
    suppressMotion = env.suppressMotion
    changesAllowed = env.changesAllowed
    sidebarShown = env.sidebarShown
    companionName = env.companionName
    lociFace = env.lociFace
    companionNow = env.companionNow
    companionHomeShown = env.companionHomeShown
    controlActiveState = env.controlActiveState
    dynamicTypeSize = env.dynamicTypeSize
    displayScale = env.displayScale
    fixedNow = env.fixedNow
    hasStandIns = env.standIns != nil
    offlineName = env.machineChoice?.offline?.name
    machineAway = env.machineChoice?.away == true
  }
}

/// Drives the AppKit layer stage hosting each kept companion page in its own isolated `NSHostingView`.
@MainActor
protocol PageDeckDriver: AnyObject {
  func applyImmediate(front: SlidePage, slots: [SlidePage: Double], position: Double, resignOffscreen: Bool)
  func animateSlide(front: SlidePage, slots: [SlidePage: Double], flight: PageFlight) -> Double
}

/// Bridge from `SlidingPages` to its `PageDeckView` so swipes and slides move page `CALayer`s directly on the
/// GPU without re-evaluating SwiftUI or touching any kept page's `ViewGraph`.
@MainActor
final class PageDeckController {
  weak var driver: (any PageDeckDriver)?
  private var pendingFront: SlidePage = .home(.chat)
  private var pendingSlots: [SlidePage: Double] = [.home(.chat): 0]
  private var pendingPosition: Double = 0

  func attach(_ driver: any PageDeckDriver) {
    self.driver = driver
    driver.applyImmediate(
      front: pendingFront, slots: pendingSlots, position: pendingPosition, resignOffscreen: false)
  }

  func applyImmediate(
    front: SlidePage, slots: [SlidePage: Double], position: Double, resignOffscreen: Bool = true
  ) {
    pendingFront = front
    pendingSlots = slots
    pendingPosition = position
    driver?.applyImmediate(front: front, slots: slots, position: position, resignOffscreen: resignOffscreen)
  }

  func animateSlide(front: SlidePage, slots: [SlidePage: Double], flight: PageFlight) -> Double {
    pendingFront = front
    pendingSlots = slots
    pendingPosition = flight.to
    return driver?.animateSlide(front: front, slots: slots, flight: flight) ?? Motion.pageSpring.settlingDuration
  }
}

/// Hosts every kept companion page in its own child `NSHostingView` inside one clipped AppKit stage so turning
/// between kept homes or dragging two fingers across the trackpad never diffs or lays out untouched pages.
struct PageDeckStage<Content: View, Key: Equatable>: NSViewRepresentable {
  let pages: [SlidePage]
  let controller: PageDeckController
  let activities: PageActivityRegistry
  let travel: PageTravel
  let contentKey: (SlidePage) -> Key
  let onMade: (SlidePage) -> Void
  let content: (SlidePage) -> Content

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: PageDeckView<Content, Key>, context: Context) -> CGSize? {
    proposal.replacingUnspecifiedDimensions()
  }

  func makeNSView(context: Context) -> PageDeckView<Content, Key> {
    let view = PageDeckView<Content, Key>()
    controller.attach(view)
    sync(view, context: context)
    return view
  }

  func updateNSView(_ view: PageDeckView<Content, Key>, context: Context) {
    if controller.driver !== view { controller.attach(view) }
    sync(view, context: context)
  }

  private func sync(_ view: PageDeckView<Content, Key>, context: Context) {
    view.sync(
      pages: pages, environment: context.environment, envKey: PageEnvironmentKey(context.environment),
      activities: activities, travel: travel, contentKey: contentKey, onMade: onMade, content: content)
  }
}

/// Root wrapper inside each isolated page `NSHostingView`, forwarding the window's `EnvironmentValues`, that
/// page's `PageActivity`, and a matching `CompanionPage.space` coordinate space.
struct HostedPage<Content: View>: View {
  let content: Content
  let environment: EnvironmentValues
  let activity: PageActivity

  var body: some View {
    content
      .environment(\.self, environment)
      .environment(\.pageActivity, activity)
      .coordinateSpace(.named(CompanionPage.space))
  }
}

/// Lightweight layer-backed container isolating a hosted page's `CALayer` transform and visibility from
/// AppKit's `NSHostingView` geometry updates so slides move purely on the GPU with zero child relayout.
final class PageSlotContainer: NSView {
  private static let noActions: [String: any CAAction] = [
    "transform": NSNull(),
    "hidden": NSNull(),
    "opacity": NSNull(),
    "position": NSNull(),
    "bounds": NSNull(),
  ]

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.actions = Self.noActions
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  override var isFlipped: Bool { true }

  override func makeBackingLayer() -> CALayer {
    let layer = CALayer()
    layer.actions = Self.noActions
    return layer
  }
}

final class PageDeckView<Content: View, Key: Equatable>: NSView, PageDeckDriver {
  private struct Slot {
    let container: PageSlotContainer
    let host: NSHostingView<HostedPage<Content>>
    var envKey: PageEnvironmentKey
    var contentKey: Key
  }

  private var hosted: [SlidePage: Slot] = [:]
  private var frontPage: SlidePage = .home(.chat)
  private var activeSlots: [SlidePage: Double] = [.home(.chat): 0]
  private var currentPosition: Double = 0
  private var isSliding = false
  private var lastSize = CGSize.zero

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    clipsToBounds = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  override var isFlipped: Bool { true }

  override func hitTest(_ point: NSPoint) -> NSView? {
    guard !isSliding else { return nil }
    let local = convert(point, from: superview)
    guard bounds.contains(local) else { return nil }
    return hosted[frontPage]?.container.hitTest(local)
  }

  override func accessibilityChildren() -> [Any]? {
    hosted[frontPage].map { [$0.host] } ?? []
  }

  func sync(
    pages: [SlidePage], environment: EnvironmentValues, envKey: PageEnvironmentKey,
    activities: PageActivityRegistry, travel: PageTravel, contentKey: (SlidePage) -> Key,
    onMade: @escaping (SlidePage) -> Void, content: (SlidePage) -> Content
  ) {
    let wanted = Set(pages)
    for existing in Array(hosted.keys) where !wanted.contains(existing) {
      hosted.removeValue(forKey: existing)?.container.removeFromSuperview()
      travel.made.remove(existing)
    }

    var newlyMade: [SlidePage] = []
    for page in pages {
      let key = contentKey(page)
      let activity = activities.activity(for: page)
      if var slot = hosted[page] {
        if page == .newProject || slot.envKey != envKey || slot.contentKey != key {
          slot.host.rootView = HostedPage(content: content(page), environment: environment, activity: activity)
          slot.envKey = envKey
          slot.contentKey = key
          hosted[page] = slot
        }
      } else {
        let slotPos = activeSlots[page]
        let initialX = slotPos.map { CGFloat($0 - currentPosition) * bounds.width } ?? 0
        let container = PageSlotContainer(frame: CGRect(x: initialX, y: 0, width: bounds.width, height: bounds.height))
        let host = NSHostingView(
          rootView: HostedPage(content: content(page), environment: environment, activity: activity))
        host.sizingOptions = []
        host.wantsLayer = true
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        addSubview(container)
        applySlotState(container: container, host: host, slotIndex: slotPos, position: currentPosition)
        hosted[page] = Slot(container: container, host: host, envKey: envKey, contentKey: key)
        travel.made.insert(page)
        newlyMade.append(page)
        if page == frontPage { resignOffscreenResponder() }
      }
    }

    if !newlyMade.isEmpty {
      Task { @MainActor in
        for page in newlyMade { onMade(page) }
      }
    }
  }

  override func layout() {
    super.layout()
    let sizeChanged = bounds.size != lastSize
    lastSize = bounds.size
    guard sizeChanged else { return }
    for (page, slot) in hosted {
      guard let slotIndex = activeSlots[page] else { continue }
      if slot.container.frame.size != bounds.size {
        slot.container.setFrameSize(bounds.size)
        if slot.host.frame != slot.container.bounds { slot.host.frame = slot.container.bounds }
      }
      if slot.container.layer?.animation(forKey: "pageSlide") == nil {
        let origin = NSPoint(x: CGFloat(slotIndex - currentPosition) * bounds.width, y: 0)
        if slot.container.frame.origin != origin { slot.container.setFrameOrigin(origin) }
      }
    }
  }

  func applyImmediate(front: SlidePage, slots: [SlidePage: Double], position: Double, resignOffscreen: Bool) {
    let frontChanged = front != frontPage
    frontPage = front
    activeSlots = slots
    currentPosition = position
    isSliding = slots.count > 1
    for (page, entry) in hosted {
      entry.container.layer?.removeAnimation(forKey: "pageSlide")
      applySlotState(container: entry.container, host: entry.host, slotIndex: slots[page], position: position)
    }
    if resignOffscreen && (frontChanged || front == .newProject) {
      resignOffscreenResponder()
    }
  }

  func animateSlide(front: SlidePage, slots: [SlidePage: Double], flight: PageFlight) -> Double {
    let frontChanged = front != frontPage
    frontPage = front
    activeSlots = slots
    currentPosition = flight.to
    isSliding = slots.count > 1
    let width = bounds.width
    let spring = Motion.pageSpring
    var settleDuration = spring.settlingDuration

    for (page, entry) in hosted {
      guard let layer = entry.container.layer else { continue }
      layer.removeAnimation(forKey: "pageSlide")
      if let slotIndex = slots[page] {
        if entry.container.frame.size != bounds.size {
          entry.container.setFrameSize(bounds.size)
          if entry.host.frame != entry.container.bounds { entry.host.frame = entry.container.bounds }
        }
        let fromX = CGFloat(slotIndex - flight.from) * width
        let toX = CGFloat(slotIndex - flight.to) * width
        let targetOrigin = NSPoint(x: toX, y: 0)
        if entry.container.frame.origin != targetOrigin { entry.container.setFrameOrigin(targetOrigin) }
        if layer.isHidden { layer.isHidden = false }
        if layer.opacity != 1 { layer.opacity = 1 }
        if abs(toX - fromX) > 0.5 {
          let anim = CASpringAnimation(keyPath: "transform.translation.x")
          anim.isAdditive = true
          anim.mass = spring.mass
          anim.stiffness = spring.stiffness
          anim.damping = spring.damping
          anim.initialVelocity = CGFloat(flight.relativeSpeed)
          anim.fromValue = fromX - toX
          anim.toValue = 0.0
          anim.duration = anim.settlingDuration
          anim.fillMode = .backwards
          layer.add(anim, forKey: "pageSlide")
          settleDuration = max(settleDuration, anim.settlingDuration)
        }
      } else {
        if !layer.isHidden { layer.isHidden = true }
        if layer.opacity != 0 { layer.opacity = 0 }
        if entry.container.frame.origin != .zero { entry.container.setFrameOrigin(.zero) }
      }
    }
    if frontChanged || front == .newProject {
      resignOffscreenResponder()
    }
    return min(0.5, max(0.25, settleDuration))
  }

  private func applySlotState(
    container: PageSlotContainer, host: NSHostingView<HostedPage<Content>>, slotIndex: Double?, position: Double
  ) {
    guard let layer = container.layer else { return }
    if let slotIndex {
      if container.frame.size != bounds.size {
        container.setFrameSize(bounds.size)
        if host.frame != container.bounds { host.frame = container.bounds }
      }
      let origin = NSPoint(x: CGFloat(slotIndex - position) * bounds.width, y: 0)
      if container.frame.origin != origin { container.setFrameOrigin(origin) }
      if layer.isHidden { layer.isHidden = false }
      if layer.opacity != 1 { layer.opacity = 1 }
    } else {
      if !layer.isHidden { layer.isHidden = true }
      if layer.opacity != 0 { layer.opacity = 0 }
      if container.frame.origin != .zero { container.setFrameOrigin(.zero) }
    }
  }

  private func resignOffscreenResponder() {
    guard let window, let frontHost = hosted[frontPage]?.host else { return }
    if let responder = window.firstResponder as? NSView {
      if responder.isDescendant(of: frontHost) { return }
      if responder.isDescendant(of: self) || frontPage == .newProject {
        window.makeFirstResponder(frontHost)
      }
    } else if frontPage == .newProject {
      window.makeFirstResponder(frontHost)
    }
  }
}
