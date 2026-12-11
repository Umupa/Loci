import AppKit
import Foundation
import SwiftUI
import os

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

/// Hosts visited tabs in isolated AppKit `NSHostingView` slots so switching tabs toggles only `CALayer.isHidden`
/// without diffing, laying out, or touching the SwiftUI `ViewGraph` of inactive tabs.
struct TabDeckStage<Tab: Hashable, Content: View, Key: Equatable>: NSViewRepresentable {
  let active: Tab
  let tabs: [Tab]
  /// When `true`, sizes the deck to the active tab's cached intrinsic height for vertical `ScrollView` hosting.
  var autoHeight = false
  let contentKey: (Tab) -> Key
  let content: (Tab) -> Content

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: TabDeckView<Tab, Content, Key>, context: Context) -> CGSize? {
    guard autoHeight else { return proposal.replacingUnspecifiedDimensions() }
    let width = proposal.width ?? max(nsView.bounds.width, 1)
    let height = nsView.measuredHeight(forWidth: width)
    return CGSize(width: width, height: height)
  }

  func makeNSView(context: Context) -> TabDeckView<Tab, Content, Key> {
    let view = TabDeckView<Tab, Content, Key>(active: active, autoHeight: autoHeight)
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
  let fixedWidth: CGFloat?

  var body: some View {
    if let fixedWidth {
      content
        .frame(width: fixedWidth, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.self, environment)
    } else {
      content.environment(\.self, environment)
    }
  }
}

private final class SizingTabHostingView<Content: View>: NSHostingView<HostedTab<Content>> {
  var onIntrinsicSizeInvalidated: (() -> Void)?

  override func invalidateIntrinsicContentSize() {
    super.invalidateIntrinsicContentSize()
    onIntrinsicSizeInvalidated?()
  }
}

final class TabDeckView<Tab: Hashable, Content: View, Key: Equatable>: NSView {
  private struct Slot {
    let container: PageSlotContainer
    let host: SizingTabHostingView<Content>
    var envKey: PageEnvironmentKey
    var contentKey: Key
    var measuredWidth: CGFloat
    var cachedHeight: CGFloat?
  }

  private let autoHeight: Bool
  private var activeTab: Tab
  private var hosted: [Tab: Slot] = [:]
  private var lastSize = CGSize.zero
  private var proposedWidth: CGFloat = 0
  private var latestEnvironment: EnvironmentValues?
  private var latestContent: ((Tab) -> Content)?
  private var notifyingHeight = false

  init(active: Tab, autoHeight: Bool = false) {
    self.activeTab = active
    self.autoHeight = autoHeight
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

  func measuredHeight(forWidth width: CGFloat) -> CGFloat {
    let targetWidth = max(width, 1)
    if abs(targetWidth - proposedWidth) > 0.5 {
      proposedWidth = targetWidth
      for tab in Array(hosted.keys) {
        hosted[tab]?.cachedHeight = nil
      }
    }
    guard var slot = hosted[activeTab] else { return 0 }
    if let cached = slot.cachedHeight, abs(slot.measuredWidth - targetWidth) <= 0.5 {
      return cached
    }
    if abs(slot.measuredWidth - targetWidth) > 0.5, let env = latestEnvironment, let build = latestContent {
      slot.host.rootView = HostedTab(content: build(activeTab), environment: env, fixedWidth: targetWidth)
      slot.measuredWidth = targetWidth
    }
    let height = max(1, ceil(slot.host.fittingSize.height))
    slot.cachedHeight = height
    hosted[activeTab] = slot
    let frame = CGRect(x: 0, y: 0, width: targetWidth, height: height)
    if slot.container.frame != frame { slot.container.frame = frame }
    if slot.host.frame != slot.container.bounds { slot.host.frame = slot.container.bounds }
    return height
  }

  func sync(
    active: Tab, tabs: [Tab], environment: EnvironmentValues, envKey: PageEnvironmentKey,
    contentKey: (Tab) -> Key, content: @escaping (Tab) -> Content
  ) {
    let previousActive = activeTab
    activeTab = active
    latestEnvironment = environment
    latestContent = content

    let wanted = Set(tabs)
    for existing in Array(hosted.keys) where !wanted.contains(existing) {
      hosted.removeValue(forKey: existing)?.container.removeFromSuperview()
    }

    let fixedWidth: CGFloat? = autoHeight && proposedWidth > 0 ? proposedWidth : nil
    for tab in tabs {
      let key = contentKey(tab)
      if var slot = hosted[tab] {
        let widthChanged =
          autoHeight && tab == active && fixedWidth != nil && abs(slot.measuredWidth - (fixedWidth ?? 0)) > 0.5
        if slot.envKey != envKey || slot.contentKey != key || widthChanged {
          let targetWidth = autoHeight ? (fixedWidth ?? (slot.measuredWidth > 0 ? slot.measuredWidth : nil)) : nil
          slot.host.rootView = HostedTab(content: content(tab), environment: environment, fixedWidth: targetWidth)
          slot.envKey = envKey
          slot.contentKey = key
          slot.measuredWidth = targetWidth ?? 0
          slot.cachedHeight = nil
          hosted[tab] = slot
        }
      } else {
        let initialWidth = fixedWidth ?? bounds.width
        let container = PageSlotContainer(frame: CGRect(x: 0, y: 0, width: initialWidth, height: bounds.height))
        let host = SizingTabHostingView(
          rootView: HostedTab(content: content(tab), environment: environment, fixedWidth: fixedWidth))
        host.sizingOptions = autoHeight ? [.intrinsicContentSize] : []
        host.wantsLayer = true
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        if autoHeight {
          host.onIntrinsicSizeInvalidated = { [weak self] in
            self?.handleIntrinsicSizeChange(for: tab)
          }
        }
        container.addSubview(host)
        addSubview(container)
        hosted[tab] = Slot(
          container: container, host: host, envKey: envKey, contentKey: key,
          measuredWidth: fixedWidth ?? 0, cachedHeight: nil)
      }
    }

    for (tab, slot) in hosted {
      let isCurrent = tab == active
      if isCurrent, !autoHeight, slot.container.frame != bounds {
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

  private func handleIntrinsicSizeChange(for tab: Tab) {
    guard autoHeight, hosted[tab] != nil else { return }
    hosted[tab]?.cachedHeight = nil
    guard tab == activeTab, !notifyingHeight else { return }
    notifyingHeight = true
    invalidateIntrinsicContentSize()
    notifyingHeight = false
  }

  private func resignInactiveResponder() {
    guard let window, let activeHost = hosted[activeTab]?.host else { return }
    guard let responder = window.firstResponder as? NSView, responder.isDescendant(of: self),
      !responder.isDescendant(of: activeHost)
    else { return }
    window.makeFirstResponder(activeHost)
  }
}
