import SwiftUI
import os

/// Routes per-page layout metrics and item-carry reporting to the active page of a `PanelPager` without mutating
/// any `PanelClipLayout` inputs across page turns, allowing `PanelPagerPage` to remain `Equatable` and skipped.
final class PanelPageReport: Sendable, Equatable {
  private struct PageMetrics: Sendable {
    let displayedHeight: CGFloat
    let hasOverflow: Bool
  }

  private struct State: Sendable {
    var activePage = 0
    var pages: [Int: PageMetrics] = [:]
    var metrics: PanelLayoutMetrics?
  }

  private let state = OSAllocatedUnfairLock(initialState: State())
  @MainActor private var carry: ItemCarry?

  /// Wires the enclosing panel frame's metrics and item-carry coordinator for `activePage`.
  @MainActor
  func configure(activePage: Int, metrics: PanelLayoutMetrics, carry: ItemCarry?) {
    self.carry = carry
    let cached: PageMetrics? = state.withLock {
      $0.activePage = activePage
      $0.metrics = metrics
      return $0.pages[activePage]
    }
    if let cached {
      metrics.update(displayedHeight: cached.displayedHeight, hasOverflow: cached.hasOverflow)
    }
  }

  /// Marks `page` active and immediately publishes its cached metrics to the enclosing `PanelLayoutMetrics`.
  func setActivePage(_ page: Int) {
    let forward: (PanelLayoutMetrics, PageMetrics)? = state.withLock {
      $0.activePage = page
      guard let metrics = $0.metrics, let cached = $0.pages[page] else { return nil }
      return (metrics, cached)
    }
    if let (metrics, cached) = forward {
      metrics.update(displayedHeight: cached.displayedHeight, hasOverflow: cached.hasOverflow)
    }
  }

  /// Records layout metrics for `page` and forwards them immediately when `page` is currently active.
  func record(page: Int, displayedHeight: CGFloat, hasOverflow: Bool) {
    let activeMetrics: PanelLayoutMetrics? = state.withLock {
      $0.pages[page] = PageMetrics(displayedHeight: displayedHeight, hasOverflow: hasOverflow)
      return $0.activePage == page ? $0.metrics : nil
    }
    activeMetrics?.update(displayedHeight: displayedHeight, hasOverflow: hasOverflow)
  }

  /// Returns the item-carry coordinator only when `page` is the active page.
  func activeCarry(for page: Int) -> ItemCarry? {
    guard state.withLock({ $0.activePage == page }) else { return nil }
    return MainActor.assumeIsolated { carry }
  }

  static func == (lhs: PanelPageReport, rhs: PanelPageReport) -> Bool {
    lhs === rhs
  }
}

/// Lays out the panel's clipped content above its expand/collapse button in one cached pass, reading
/// `metrics.hasOverflow` right after measuring the content subview once.
struct PanelBodyAndButtonLayout: Layout {
  let reserveButton: Bool
  let buttonHeight: CGFloat
  let metrics: PanelLayoutMetrics

  struct Cache {
    var width: CGFloat = -1
    var contentHeight: CGFloat = 0
    var hasOverflow = false
    var valid = false
  }

  func makeCache(subviews: Subviews) -> Cache {
    Cache()
  }

  func updateCache(_ cache: inout Cache, subviews: Subviews) {
    cache.valid = false
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
    guard let content = subviews.first else { return .zero }
    let width = proposal.width ?? 0
    let contentSize = content.sizeThatFits(ProposedViewSize(width: width, height: nil))
    let hasOverflow = metrics.hasOverflow
    cache.width = width
    cache.contentHeight = contentSize.height
    cache.hasOverflow = hasOverflow
    cache.valid = true
    let showSpace = hasOverflow || reserveButton
    guard showSpace, subviews.count > 1 else {
      return CGSize(width: width, height: contentSize.height)
    }
    return CGSize(width: width, height: contentSize.height + buttonHeight)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
    guard let content = subviews.first else { return }
    if !cache.valid || abs(cache.width - bounds.width) > 0.5 {
      let measured = content.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
      cache.width = bounds.width
      cache.contentHeight = measured.height
      cache.hasOverflow = metrics.hasOverflow
      cache.valid = true
    }
    content.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: cache.contentHeight))
    guard subviews.count > 1 else { return }
    let buttonOrigin = CGPoint(x: bounds.minX, y: bounds.minY + cache.contentHeight)
    if cache.hasOverflow {
      let placedHeight = max(0, bounds.height - cache.contentHeight)
      subviews[1].place(at: buttonOrigin, proposal: ProposedViewSize(width: bounds.width, height: placedHeight))
    } else {
      subviews[1].place(at: buttonOrigin, proposal: ProposedViewSize(width: 0, height: 0))
    }
  }
}

/// Keeps all visited pages of a `PanelPager` mounted while sizing strictly to the active page and never
/// re-measuring inactive hidden pages during `placeSubviews`.
struct PanelPageLayout: Layout {
  let activeIndex: Int
  var report: PanelPageReport?

  struct Cache {
    var width: CGFloat = -1
    var pageSizes: [Int: CGSize] = [:]
  }

  func makeCache(subviews: Subviews) -> Cache {
    Cache()
  }

  func updateCache(_ cache: inout Cache, subviews: Subviews) {}

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
    let width = proposal.width ?? 0
    if abs(cache.width - width) > 0.5 {
      cache.pageSizes.removeAll(keepingCapacity: true)
      cache.width = width
    }
    guard let active = subviews.first(where: { $0[PanelPageIndexKey.self] == activeIndex }) ?? subviews.first else {
      return CGSize(width: width, height: 0)
    }
    let activeKey = active[PanelPageIndexKey.self]
    let size = active.sizeThatFits(ProposedViewSize(width: width, height: nil))
    cache.pageSizes[activeKey] = size
    report?.setActivePage(activeKey)
    return CGSize(width: width, height: size.height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
    for subview in subviews {
      let pageIndex = subview[PanelPageIndexKey.self]
      if pageIndex == activeIndex {
        cache.pageSizes[pageIndex] = bounds.size
        subview.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
      } else {
        let keptHeight = cache.pageSizes[pageIndex]?.height ?? bounds.height
        subview.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: keptHeight))
      }
    }
  }
}
