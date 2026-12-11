import SwiftUI
import os

/// The boundary between readable rows and the strip hinting at more content.
struct PanelPreview: Equatable {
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

/// Non-observed layout measurements passed synchronously from `PanelClipLayout` to its enclosing
/// `PanelBodyAndButtonLayout` and `PanelBottomEdge` in the same layout pass without `@State` mutations.
final class PanelLayoutMetrics: Sendable {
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
struct PanelClipSpec {
  let open: Bool
  let shut: Bool
  let standing: CGFloat?
  let metrics: PanelLayoutMetrics
  let carry: ItemCarry?
  let toggle: () -> Void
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

/// Single-pass panel row layout that measures all rows once, computes `PanelPreview` without `@State` or
/// `PreferenceKey` feedback loops, places the bottom fade and tap overlays, and reports item frames to `ItemCarry`.
struct PanelClipLayout: Layout {
  let open: Bool
  let shut: Bool
  let standing: CGFloat?
  let headerOffset: CGFloat
  let metrics: PanelLayoutMetrics?
  let carry: ItemCarry?

  struct Cache {
    var width: CGFloat = 0
    var rowFrames: [(index: Int, frame: CGRect, carry: PanelRowCarryTag?)] = []
    var fadeIndex: Int?
    var tapIndex: Int?
    var totalHeight: CGFloat = 0
    var displayedHeight: CGFloat = 0
    var overflow: PanelPreview?
    var preview: PanelPreview?
  }

  func makeCache(subviews: Subviews) -> Cache {
    Cache()
  }

  func updateCache(_ cache: inout Cache, subviews: Subviews) {
    cache = Cache()
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
    let width = proposal.width ?? 0
    var rowFrames: [(index: Int, frame: CGRect, carry: PanelRowCarryTag?)] = []
    rowFrames.reserveCapacity(subviews.count)
    var rowRanges: [ClosedRange<CGFloat>] = []
    rowRanges.reserveCapacity(subviews.count + (headerOffset > 0 ? 1 : 0))
    if headerOffset > 0 {
      rowRanges.append(0...headerOffset)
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
        rowFrames.append((index, frame, subview[PanelRowCarryKey.self]))
        if measured.height > 0 {
          rowRanges.append((headerOffset + y)...(headerOffset + y + measured.height))
        }
        y += measured.height + spacing.bottomGap
      }
    }

    let totalHeight = headerOffset + y
    let overflow =
      standing.flatMap { PanelPreview(height: totalHeight, standing: $0) }
      ?? PanelPreview(height: totalHeight, rows: rowRanges)
    let preview = shut ? overflow : nil
    let frameHeight = shut ? standing ?? preview?.height : nil
    let localDisplayed = frameHeight.map { max(0, $0 - headerOffset) } ?? y

    cache.width = width
    cache.rowFrames = rowFrames
    cache.fadeIndex = fadeIndex
    cache.tapIndex = tapIndex
    cache.totalHeight = totalHeight
    cache.displayedHeight = localDisplayed
    cache.overflow = overflow
    cache.preview = preview

    if let metrics {
      metrics.update(displayedHeight: frameHeight ?? totalHeight, hasOverflow: overflow != nil)
    }
    return CGSize(width: width, height: localDisplayed)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
    if cache.rowFrames.isEmpty && !subviews.isEmpty {
      _ = sizeThatFits(proposal: ProposedViewSize(bounds.size), subviews: subviews, cache: &cache)
    }
    for entry in cache.rowFrames {
      let frame = entry.frame
      subviews[entry.index].place(
        at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
        proposal: ProposedViewSize(width: frame.width, height: frame.height))
    }
    if let carry {
      var sections: [String: CGRect] = [:]
      MainActor.assumeIsolated {
        for entry in cache.rowFrames {
          guard let tag = entry.carry else { continue }
          let frame = entry.frame
          let local = CGRect(
            x: frame.minX, y: headerOffset + frame.minY, width: frame.width, height: frame.height)
          if let item = tag.item, !tag.carried {
            carry.report(row: item, in: tag.section, at: local)
          }
          sections[tag.section] = sections[tag.section].map { $0.union(local) } ?? local
        }
        for (section, rect) in sections {
          carry.report(section: section, at: rect)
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
}

/// Lays out the panel's clipped content above its expand/collapse button in one synchronous pass, reading
/// `metrics.hasOverflow` right after measuring the content subview.
struct PanelBodyAndButtonLayout: Layout {
  let reserveButton: Bool
  let buttonHeight: CGFloat
  let metrics: PanelLayoutMetrics

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let content = subviews.first else { return .zero }
    let width = proposal.width ?? 0
    let contentSize = content.sizeThatFits(ProposedViewSize(width: width, height: nil))
    let showSpace = metrics.hasOverflow || reserveButton
    guard showSpace, subviews.count > 1 else {
      return CGSize(width: width, height: contentSize.height)
    }
    return CGSize(width: width, height: contentSize.height + buttonHeight)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard let content = subviews.first else { return }
    let contentSize = content.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
    content.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: contentSize.height))
    guard subviews.count > 1 else { return }
    let buttonOrigin = CGPoint(x: bounds.minX, y: bounds.minY + contentSize.height)
    if metrics.hasOverflow {
      let placedHeight = max(0, bounds.height - contentSize.height)
      subviews[1].place(at: buttonOrigin, proposal: ProposedViewSize(width: bounds.width, height: placedHeight))
    } else {
      subviews[1].place(at: buttonOrigin, proposal: ProposedViewSize(width: 0, height: 0))
    }
  }
}

/// Keeps all visited pages of a `PanelPager` mounted while sizing the pager strictly to the active page.
struct PanelPageLayout: Layout {
  let activeIndex: Int

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? 0
    guard let active = subviews.first(where: { $0[PanelPageIndexKey.self] == activeIndex }) ?? subviews.first else {
      return CGSize(width: width, height: 0)
    }
    let size = active.sizeThatFits(ProposedViewSize(width: width, height: nil))
    return CGSize(width: width, height: size.height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for subview in subviews {
      let isActive = subview[PanelPageIndexKey.self] == activeIndex
      if isActive {
        subview.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
      } else {
        let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        subview.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: size.height))
      }
    }
  }
}
