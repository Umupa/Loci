import SwiftUI
import os

/// The boundary between readable rows and the strip hinting at more content.
struct PanelPreview: Equatable, Sendable {
  private static let slack: CGFloat = 40
  private static let rowPreviewHeight = Spacing.l + Spacing.s
  private let clearHeight: CGFloat
  let height: CGFloat
  let fadeHeight: CGFloat

  /// A panel at the usual height stands at about `Size.panelTallest`, letting a little more through rather
  /// than hiding a sliver, and is cut after a whole row.
  init?(height: CGFloat, rows: [ClosedRange<CGFloat>]) {
    let rowEnds = rows.map(\.upperBound)
    guard height > Size.panelTallest + Self.slack, let first = rowEnds.min() else { return nil }
    let clearHeight = rowEnds.filter { $0 <= Size.panelTallest }.max() ?? first
    let hidden = rows.filter { $0.upperBound > clearHeight }
    guard let next = hidden.min(by: { $0.lowerBound < $1.lowerBound }) else { return nil }
    let previewTop = max(clearHeight, next.lowerBound)
    self.clearHeight = clearHeight
    self.height = min(previewTop + Self.rowPreviewHeight, next.upperBound)
    fadeHeight = self.height - previewTop
  }

  /// A panel the person stood at `standing` is that tall, and what runs past it fades out over its foot.
  init?(height: CGFloat, standing: CGFloat) {
    guard height > standing else { return nil }
    self.height = standing
    fadeHeight = min(Self.rowPreviewHeight, standing / 3)
    clearHeight = standing - fadeHeight
  }

  func showsRow(endingAt end: CGFloat) -> Bool {
    end <= clearHeight
  }
}

/// Names the panel content coordinate space used for item-drag gestures and row frame reporting.
enum PanelRowBounds {
  static let space = "panelRows"
}

/// Identity-stable closure wrapper for toggling a panel open or shut without invalidating `Equatable` pages.
@MainActor
final class PanelToggleBox: Equatable {
  var action: () -> Void = {}

  func invoke() {
    action()
  }

  nonisolated static func == (lhs: PanelToggleBox, rhs: PanelToggleBox) -> Bool {
    lhs === rhs
  }
}

/// Non-observed layout measurements passed synchronously from `PanelClipLayout` to its enclosing
/// `PanelBodyAndButtonLayout` and `PanelBottomEdge` in the same layout pass without `@State` mutations.
final class PanelLayoutMetrics: Sendable, Equatable {
  private struct State: Sendable {
    var displayedHeight: CGFloat = 0
    var hasOverflow = false
  }

  private let state = OSAllocatedUnfairLock(initialState: State())

  var displayedHeight: CGFloat {
    get { state.withLock(\.displayedHeight) }
    set { state.withLock { $0.displayedHeight = newValue } }
  }

  var hasOverflow: Bool {
    get { state.withLock(\.hasOverflow) }
    set { state.withLock { $0.hasOverflow = newValue } }
  }

  func update(displayedHeight: CGFloat, hasOverflow: Bool) {
    state.withLock {
      $0.displayedHeight = displayedHeight
      $0.hasOverflow = hasOverflow
    }
  }

  static func == (lhs: PanelLayoutMetrics, rhs: PanelLayoutMetrics) -> Bool {
    lhs === rhs
  }
}

/// Role of a subview inside `PanelClipLayout`.
enum PanelClipRole: Equatable, Sendable {
  case row
  case fadeOverlay
  case tapOverlay
}

/// Layout value key tagging special overlay subviews inside `PanelClipLayout`.
struct PanelClipRoleKey: LayoutValueKey {
  static let defaultValue: PanelClipRole = .row
}

/// Per-row spacing and horizontal bleed passed to `PanelClipLayout` without wrapping rows in nested stacks.
struct PanelRowSpacing: Equatable, Sendable {
  var topGap: CGFloat = 0
  var bottomGap: CGFloat = 0
  var horizontalBleed: CGFloat = 0

  static let none = PanelRowSpacing()
}

/// Layout value key carrying per-row margins and bleed to `PanelClipLayout`.
struct PanelRowSpacingKey: LayoutValueKey {
  static let defaultValue = PanelRowSpacing.none
}

/// Identifies a row belonging to a `PanelItemsView` section so `PanelClipLayout` can report frames to
/// `ItemCarry` directly during `placeSubviews` without per-row `onGeometryChange` observers.
struct PanelRowCarryTag: Equatable, Sendable {
  let section: String
  let item: String?
  let carried: Bool
}

/// Layout value key carrying item-drag identity to `PanelClipLayout`.
struct PanelRowCarryKey: LayoutValueKey {
  static let defaultValue: PanelRowCarryTag? = nil
}

/// Layout value key tagging each page subview's index inside `PanelPageLayout`.
struct PanelPageIndexKey: LayoutValueKey {
  static let defaultValue = -1
}

/// Parameters shared by `PanelFrame` with `PanelClipLayout` and `PanelPager`.
struct PanelClipSpec: Equatable {
  let open: Bool
  let shut: Bool
  let standing: CGFloat?
  let metrics: PanelLayoutMetrics
  let carry: ItemCarry?
  let toggle: PanelToggleBox

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.open == rhs.open && lhs.shut == rhs.shut && lhs.standing == rhs.standing && lhs.metrics == rhs.metrics
      && lhs.carry === rhs.carry && lhs.toggle == rhs.toggle
  }
}

/// Clip shape that preserves horizontal bleed for item-row hover highlights while clipping vertical overflow.
struct PanelVerticalClip: Shape {
  let clipVertically: Bool

  func path(in rect: CGRect) -> Path {
    let insetY: CGFloat = clipVertically ? 0 : -Spacing.s
    let frame = CGRect(
      x: rect.minX - Spacing.s, y: rect.minY + insetY, width: rect.width + Spacing.s * 2,
      height: max(0, rect.height - insetY * 2))
    return Path(frame)
  }
}

/// Single-pass panel row layout that measures all rows once, caches row geometry across open/shut/page changes,
/// computes `PanelPreview` without `@State` or `PreferenceKey` feedback loops, places the bottom fade and tap
/// overlays, and reports item frames to `ItemCarry`.
struct PanelClipLayout: Layout {
  let open: Bool
  let shut: Bool
  let standing: CGFloat?
  let headerOffset: CGFloat
  let metrics: PanelLayoutMetrics?
  let carry: ItemCarry?
  var pageIndex: Int?
  var pageReport: PanelPageReport?

  struct Cache {
    var width: CGFloat = -1
    var subviewCount = -1
    var headerOffset: CGFloat = 0
    var rowsDirty = true
    var rowFrames: [(index: Int, frame: CGRect, carry: PanelRowCarryTag?)] = []
    var rowRanges: [ClosedRange<CGFloat>] = []
    var fadeIndex: Int?
    var tapIndex: Int?
    var totalHeight: CGFloat = 0
    var open = false
    var shut = false
    var standing: CGFloat?
    var previewValid = false
    var displayedHeight: CGFloat = 0
    var overflow: PanelPreview?
    var preview: PanelPreview?
  }

  func makeCache(subviews: Subviews) -> Cache {
    Cache()
  }

  func updateCache(_ cache: inout Cache, subviews: Subviews) {
    cache.rowsDirty = true
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
    let width = proposal.width ?? 0
    let needsMeasure =
      cache.rowsDirty || abs(cache.width - width) > 0.5 || cache.subviewCount != subviews.count
      || cache.headerOffset != headerOffset
    if needsMeasure {
      measureRows(width: width, subviews: subviews, cache: &cache)
    }
    let needsPreview =
      !cache.previewValid || cache.open != open || cache.shut != shut || cache.standing != standing
    if needsPreview {
      updatePreview(cache: &cache)
    }

    let reportedHeight = (shut ? (standing ?? cache.preview?.height) : nil) ?? cache.totalHeight
    let hasOverflow = cache.overflow != nil
    if let pageReport, let pageIndex {
      pageReport.record(page: pageIndex, displayedHeight: reportedHeight, hasOverflow: hasOverflow)
    } else if let metrics {
      metrics.update(displayedHeight: reportedHeight, hasOverflow: hasOverflow)
    }
    return CGSize(width: width, height: cache.displayedHeight)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
    if cache.rowsDirty || abs(cache.width - bounds.width) > 0.5 || cache.subviewCount != subviews.count
      || !cache.previewValid
    {
      _ = sizeThatFits(proposal: ProposedViewSize(bounds.size), subviews: subviews, cache: &cache)
    }
    for entry in cache.rowFrames {
      let frame = entry.frame
      subviews[entry.index].place(
        at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
        proposal: ProposedViewSize(width: frame.width, height: frame.height))
    }
    let targetCarry = pageIndex.flatMap { pageReport?.activeCarry(for: $0) } ?? carry
    if let targetCarry {
      var sections: [String: CGRect] = [:]
      MainActor.assumeIsolated {
        for entry in cache.rowFrames {
          guard let tag = entry.carry else { continue }
          let frame = entry.frame
          let local = CGRect(
            x: frame.minX, y: headerOffset + frame.minY, width: frame.width, height: frame.height)
          if let item = tag.item, !tag.carried {
            targetCarry.report(row: item, in: tag.section, at: local)
          }
          sections[tag.section] = sections[tag.section].map { $0.union(local) } ?? local
        }
        for (section, rect) in sections {
          targetCarry.report(section: section, at: rect)
        }
      }
    }

    let fadeHeight = cache.preview?.fadeHeight ?? 0
    if let fadeIndex = cache.fadeIndex {
      let fadeY = bounds.maxY - fadeHeight
      subviews[fadeIndex].place(
        at: CGPoint(x: bounds.minX, y: fadeY),
        proposal: ProposedViewSize(width: bounds.width, height: fadeHeight))
    }
    if let tapIndex = cache.tapIndex {
      let tapY = bounds.maxY - fadeHeight
      subviews[tapIndex].place(
        at: CGPoint(x: bounds.minX, y: tapY),
        proposal: ProposedViewSize(width: fadeHeight > 0 ? bounds.width : 0, height: fadeHeight))
    }
  }

  private func measureRows(width: CGFloat, subviews: Subviews, cache: inout Cache) {
    cache.rowFrames.removeAll(keepingCapacity: true)
    cache.rowFrames.reserveCapacity(subviews.count)
    cache.rowRanges.removeAll(keepingCapacity: true)
    cache.rowRanges.reserveCapacity(subviews.count + (headerOffset > 0 ? 1 : 0))
    if headerOffset > 0 {
      cache.rowRanges.append(0...headerOffset)
    }
    var fadeIndex: Int?
    var tapIndex: Int?
    var y: CGFloat = 0

    for (index, subview) in subviews.enumerated() {
      switch subview[PanelClipRoleKey.self] {
      case .fadeOverlay:
        fadeIndex = index
      case .tapOverlay:
        tapIndex = index
      case .row:
        let spacing = subview[PanelRowSpacingKey.self]
        y += spacing.topGap
        let rowWidth = width + spacing.horizontalBleed * 2
        let measured = subview.sizeThatFits(ProposedViewSize(width: rowWidth, height: nil))
        let frame = CGRect(x: -spacing.horizontalBleed, y: y, width: rowWidth, height: measured.height)
        cache.rowFrames.append((index, frame, subview[PanelRowCarryKey.self]))
        if measured.height > 0 {
          cache.rowRanges.append((headerOffset + y)...(headerOffset + y + measured.height))
        }
        y += measured.height + spacing.bottomGap
      }
    }

    cache.width = width
    cache.subviewCount = subviews.count
    cache.headerOffset = headerOffset
    cache.fadeIndex = fadeIndex
    cache.tapIndex = tapIndex
    cache.totalHeight = headerOffset + y
    cache.rowsDirty = false
    cache.previewValid = false
  }

  private func updatePreview(cache: inout Cache) {
    let overflow =
      standing.flatMap { PanelPreview(height: cache.totalHeight, standing: $0) }
      ?? PanelPreview(height: cache.totalHeight, rows: cache.rowRanges)
    let preview = shut ? overflow : nil
    let frameHeight = shut ? standing ?? preview?.height : nil
    let localContent = max(0, cache.totalHeight - headerOffset)
    cache.open = open
    cache.shut = shut
    cache.standing = standing
    cache.overflow = overflow
    cache.preview = preview
    cache.displayedHeight = frameHeight.map { max(0, $0 - headerOffset) } ?? localContent
    cache.previewValid = true
  }
}
