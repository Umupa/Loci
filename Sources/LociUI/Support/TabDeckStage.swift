import AppKit
import Foundation
import LociModel
import SwiftUI
import os

/// Snapshot of value-typed environment keys that should trigger an update on a hosted tab.
/// Reference-typed `@Observable` stores and `UserDefaults` propagate directly without reassigning `rootView`.
struct PageEnvironmentKey: Equatable {
  let colorScheme: ColorScheme
  let locale: Locale
  let reducesMotion: Bool
  let suppressMotion: Bool
  let changesAllowed: Bool
  let controlActiveState: ControlActiveState
  let dynamicTypeSize: DynamicTypeSize
  let displayScale: CGFloat
  let hasStandIns: Bool
  let offlineName: String?
  let machineAway: Bool

  init(_ env: EnvironmentValues) {
    colorScheme = env.colorScheme
    locale = env.locale
    reducesMotion = env.reducesMotion
    suppressMotion = env.suppressMotion
    changesAllowed = env.changesAllowed
    controlActiveState = env.controlActiveState
    dynamicTypeSize = env.dynamicTypeSize
    displayScale = env.displayScale
    hasStandIns = env.standIns != nil
    offlineName = env.machineChoice?.offline?.name
    machineAway = env.machineChoice?.away == true
  }
}

final class PageSlotContainer: NSView {
  private static let noActions: [String: any CAAction] = [
    "transform": NSNull(),
    "sublayerTransform": NSNull(),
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
}

/// Caches resolved string-catalog copy by locale and key so hot switch headers do not re-parse bundle tables.
enum LociCopy {
  private static let cache = OSAllocatedUnfairLock(initialState: [String: String]())

  static func string(_ key: String, locale: Locale) -> String {
    let cacheKey = "\(locale.identifier)\u{0}\(key)"
    if let hit = cache.withLock({ $0[cacheKey] }) { return hit }
    var resource = LocalizedStringResource.loci(String.LocalizationValue(key))
    resource.locale = locale
    let resolved = String(localized: resource)
    cache.withLock { $0[cacheKey] = resolved }
    return resolved
  }
}

/// Hosts visited tabs in isolated AppKit `NSHostingView` slots inside a fixed-height container so switching tabs
/// toggles only `CALayer.isHidden` without diffing, laying out, or touching the SwiftUI `ViewGraph` of inactive tabs.
struct TabDeckStage<Tab: Hashable, Content: View, Key: Equatable>: NSViewRepresentable {
  let active: Tab
  let tabs: [Tab]
  let contentKey: (Tab) -> Key
  let content: (Tab) -> Content

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: TabDeckView<Tab, Content, Key>, context: Context) -> CGSize? {
    proposal.replacingUnspecifiedDimensions()
  }

  func makeNSView(context: Context) -> TabDeckView<Tab, Content, Key> {
    let view = TabDeckView<Tab, Content, Key>(active: active)
    sync(view, context: context)
    return view
  }

  func updateNSView(_ view: TabDeckView<Tab, Content, Key>, context: Context) {
    sync(view, context: context)
  }

  private func sync(_ view: TabDeckView<Tab, Content, Key>, context: Context) {
    view.sync(
      active: active, tabs: tabs, environment: context.environment, envKey: PageEnvironmentKey(context.environment),
      contentKey: contentKey, content: content)
  }
}

private struct HostedTab<Content: View>: View {
  let content: Content
  let environment: EnvironmentValues

  var body: some View {
    content.environment(\.self, environment)
  }
}

final class TabDeckView<Tab: Hashable, Content: View, Key: Equatable>: NSView {
  private struct Slot {
    let container: PageSlotContainer
    let host: NSHostingView<HostedTab<Content>>
    var envKey: PageEnvironmentKey
    var contentKey: Key
  }

  private var activeTab: Tab
  private var hosted: [Tab: Slot] = [:]
  private var lastSize = CGSize.zero

  init(active: Tab) {
    self.activeTab = active
    super.init(frame: .zero)
    wantsLayer = true
    clipsToBounds = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  override var isFlipped: Bool { true }

  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    guard bounds.contains(local) else { return nil }
    return hosted[activeTab]?.container.hitTest(local)
  }

  override func accessibilityChildren() -> [Any]? {
    hosted[activeTab].map { [$0.host] } ?? []
  }

  func sync(
    active: Tab, tabs: [Tab], environment: EnvironmentValues, envKey: PageEnvironmentKey,
    contentKey: (Tab) -> Key, content: (Tab) -> Content
  ) {
    let previousActive = activeTab
    activeTab = active

    let wanted = Set(tabs)
    for existing in Array(hosted.keys) where !wanted.contains(existing) {
      hosted.removeValue(forKey: existing)?.container.removeFromSuperview()
    }

    for tab in tabs {
      let key = contentKey(tab)
      if var slot = hosted[tab] {
        if slot.envKey != envKey || slot.contentKey != key {
          slot.host.rootView = HostedTab(content: content(tab), environment: environment)
          slot.envKey = envKey
          slot.contentKey = key
          hosted[tab] = slot
        }
      } else {
        let container = PageSlotContainer(frame: bounds)
        let host = NSHostingView(rootView: HostedTab(content: content(tab), environment: environment))
        host.sizingOptions = []
        host.wantsLayer = true
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        addSubview(container)
        hosted[tab] = Slot(container: container, host: host, envKey: envKey, contentKey: key)
      }
    }

    for (tab, slot) in hosted {
      let isCurrent = tab == active
      if isCurrent, slot.container.frame != bounds {
        slot.container.frame = bounds
        if slot.host.frame != slot.container.bounds { slot.host.frame = slot.container.bounds }
      }
      if let layer = slot.container.layer {
        let hidden = !isCurrent
        if layer.isHidden != hidden { layer.isHidden = hidden }
        let targetOpacity: Float = isCurrent ? 1 : 0
        if layer.opacity != targetOpacity { layer.opacity = targetOpacity }
      }
    }

    if previousActive != active {
      resignInactiveResponder()
    }
  }

  override func layout() {
    super.layout()
    guard bounds.size != lastSize else { return }
    lastSize = bounds.size
    guard let activeSlot = hosted[activeTab] else { return }
    if activeSlot.container.frame != bounds { activeSlot.container.frame = bounds }
    if activeSlot.host.frame != activeSlot.container.bounds {
      activeSlot.host.frame = activeSlot.container.bounds
    }
  }

  private func resignInactiveResponder() {
    guard let window, let activeHost = hosted[activeTab]?.host else { return }
    guard let responder = window.firstResponder as? NSView, responder.isDescendant(of: self),
      !responder.isDescendant(of: activeHost)
    else { return }
    window.makeFirstResponder(activeHost)
  }
}
