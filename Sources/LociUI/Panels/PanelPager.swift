import LociModel
import SwiftUI

/// Pages turned with the arrows either side of the page's name; visited pages stay mounted behind an `Equatable`
/// boundary so turning pages skips diffing inactive rows and never tears down charts or history subscriptions.
struct PanelPager: View, Equatable {
  let pages: [PanelPage]
  let actions: PanelActions
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.panelClipSpec) private var clip
  @State private var index: Int
  @State private var visited: Set<Int>
  @State private var slideOffset: CGFloat = 0
  @State private var pageReport = PanelPageReport()

  /// Fixed vertical space taken by the `‹ name ›` bar above the active page's rows.
  static let headerHeight: CGFloat = Spacing.l + Spacing.s - 2

  init(pages: [PanelPage], actions: PanelActions, page: Int = 0) {
    self.pages = pages
    self.actions = actions
    let start = pages.isEmpty ? 0 : min(max(page, 0), pages.count - 1)
    _index = State(initialValue: start)
    _visited = State(initialValue: [start])
  }

  nonisolated static func == (lhs: PanelPager, rhs: PanelPager) -> Bool {
    lhs.pages == rhs.pages && lhs.actions == rhs.actions
  }

  var body: some View {
    let shown = pages.isEmpty ? 0 : min(index, pages.count - 1)
    let mounted = visited.union(pages.indices.contains(shown) ? [shown] : [])
    let _ = clip.map { pageReport.configure(activePage: shown, metrics: $0.metrics, carry: $0.carry) }
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        arrow(Symbols.back, label: "panels.previous", to: shown - 1)
        Spacer(minLength: Spacing.xs)
        Text(verbatim: pages.indices.contains(shown) ? pages[shown].name : "")
          .font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.ink).lineLimit(1)
          .transaction { $0.animation = nil }
        Spacer(minLength: Spacing.xs)
        arrow(Symbols.forward, label: "panels.next", to: shown + 1)
      }
      .frame(height: Spacing.l)
      .padding(.top, -2)
      .padding(.bottom, Spacing.s)
      PanelPageLayout(activeIndex: shown, report: clip == nil ? nil : pageReport) {
        ForEach(pages.indices, id: \.self) { pageIndex in
          if mounted.contains(pageIndex) {
            let active = pageIndex == shown
            PanelPagerPage(
              pageIndex: pageIndex, rows: pages[pageIndex].rows, actions: actions,
              clip: clip, report: pageReport
            )
            .equatable()
            .offset(x: active ? slideOffset : 0)
            .opacity(active ? 1 : 0)
            .allowsHitTesting(active)
            .accessibilityHidden(!active)
            .layoutValue(key: PanelPageIndexKey.self, value: pageIndex)
          }
        }
      }
    }
    .onChange(of: pages.count) { _, count in
      let valid = Set(0..<count)
      visited = visited.intersection(valid)
      if count > 0 {
        let clamped = min(index, count - 1)
        if clamped != index { index = clamped }
        visited.insert(clamped)
      }
    }
  }

  private func arrow(_ symbol: String, label: String.LocalizationValue, to page: Int) -> some View {
    Button {
      turn(to: page)
    } label: {
      Image(systemName: symbol)
        .font(.system(size: 9, weight: .bold))
        .foregroundStyle(Palette.ink)
        .frame(width: Spacing.l, height: Spacing.l)
        .background(Palette.ink.opacity(0.06), in: .circle)
        .contentShape(.circle)
    }
    .buttonStyle(PressStyle(scale: 0.94))
    .disabled(!pages.indices.contains(page))
    .opacity(pages.indices.contains(page) ? 1 : 0.35)
    .accessibilityLabel(Text(.loci(label)))
  }

  private func turn(to page: Int) {
    guard pages.indices.contains(page), page != index else { return }
    let direction = PageTurn(from: index, to: page)
    pageReport.setActivePage(page)
    visited.insert(page)
    index = page
    guard !reduceMotion else {
      slideOffset = 0
      return
    }
    slideOffset = direction == .forward ? 24 : -24
    withAnimation(.timingCurve(0.28, 0.67, 0.32, 1, duration: 0.38)) {
      slideOffset = 0
    }
  }
}

/// Equatable wrapper around one `PanelPager` page's `PanelClipLayout` so turning pages never re-evaluates
/// `PanelRows` while keeping individual rows flattened directly into `PanelClipLayout`.
private struct PanelPagerPage: View, Equatable {
  let pageIndex: Int
  let rows: [PanelRow]
  let actions: PanelActions
  let clip: PanelClipSpec?
  let report: PanelPageReport

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.pageIndex == rhs.pageIndex && lhs.rows == rhs.rows && lhs.actions == rhs.actions
      && lhs.clip == rhs.clip && lhs.report == rhs.report
  }

  var body: some View {
    if let clip {
      PanelClipLayout(
        open: clip.open, shut: clip.shut, standing: clip.standing, headerOffset: PanelPager.headerHeight,
        metrics: nil, carry: nil, pageIndex: pageIndex, pageReport: report
      ) {
        PanelRows(rows: rows, actions: actions)
        PanelFadeStrip()
          .layoutValue(key: PanelClipRoleKey.self, value: .fadeOverlay)
        Color.clear
          .contentShape(Rectangle())
          .onTapGesture { clip.toggle.invoke() }
          .layoutValue(key: PanelClipRoleKey.self, value: .tapOverlay)
      }
      .clipShape(PanelVerticalClip(clipVertically: clip.shut))
      .contentShape(PanelVerticalClip(clipVertically: clip.shut))
    } else {
      VStack(alignment: .leading, spacing: 0) {
        PanelRows(rows: rows, actions: actions).equatable()
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
