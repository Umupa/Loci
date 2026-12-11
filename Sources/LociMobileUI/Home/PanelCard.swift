import LociGlance
import LociModel
import SwiftUI

/// A panel as a full-width card: the sites it reads and its title, then its rows. A tall panel is folded at
/// `Metrics.foldedPanel`, fading out at its foot. When it has more to show, the mark at its top right opens it
/// out where it is: all its rows, its charts taller, the panels under it pushed down.
struct PanelCard: View {
  let panel: Panel
  let refreshing: Bool
  let open: Bool
  let toggle: () -> Void
  @State private var height: CGFloat = 0

  private var long: Bool { height > Metrics.foldedPanel + 1 }
  private var folds: Bool { long && !open }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      PanelHeader(panel: panel, refreshing: refreshing) {
        if long || open || PanelOpening.grows(panel.body) {
          Button(action: toggle) {
            CornerMark(progress: open ? 1 : 0)
              .stroke(Ink.inkMuted, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
              .frame(width: 13, height: 13)
              .frame(width: 32, height: 32)
              .contentShape(.rect)
          }
          .buttonStyle(.plain)
          .pointerHighlight()
          .accessibilityLabel(Text(.mobile(open ? "panel.fold" : "panel.open")))
        }
      }
      PanelBodyView(content: panel.body)
        .transformEnvironment(\.chartHeight) { if open { $0 = Metrics.openChart } }
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        .frame(height: folds ? Metrics.foldedPanel : nil, alignment: .top)
        .clipped()
        .overlay(alignment: .bottom) {
          FoldOverlay(active: folds)
        }
    }
    .padding(.horizontal, 16)
    .padding(.top, 14)
    .padding(.bottom, 16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .cardFace()
  }
}

private struct FoldOverlay: View {
  @Environment(\.colorScheme) private var scheme
  let active: Bool

  var body: some View {
    if active {
      let surface = Ink.cardSolid.color(in: scheme)
      LinearGradient(colors: [surface.opacity(0), surface], startPoint: .top, endPoint: .bottom)
        .frame(height: Metrics.foldedPanel * 0.22)
        .allowsHitTesting(false)
    }
  }
}

/// A panel's sites and title, with what sits at the end of the line.
struct PanelHeader<Trailing: View>: View {
  let panel: Panel
  let refreshing: Bool
  var titleFont = Typeface.panelTitle
  @ViewBuilder var trailing: Trailing

  var body: some View {
    HStack(spacing: 10) {
      if !panel.sources.isEmpty {
        HStack(spacing: -8) {
          ForEach(panel.sources.prefix(3), id: \.self) { SiteBadge(site: $0) }
        }
      }
      Text(verbatim: panel.title).font(titleFont).foregroundStyle(Ink.ink).lineLimit(1)
      if refreshing {
        ProgressView().controlSize(.small).tint(Ink.inkFaint)
      }
      Spacer(minLength: 0)
      trailing
    }
    .frame(minHeight: 30)
  }
}

/// What a panel shows under its title: its rows, or its pages under a segmented control.
struct PanelBodyView: View, Equatable {
  let content: PanelBody

  var body: some View {
    switch content {
    case .rows(let rows): PanelRowsView(rows: rows)
    case .pages(let pages): PanelPagesView(pages: pages)
    }
  }
}

/// A paged panel: a segmented control naming the pages, keeping each visited page mounted so turning back
/// preserves charts and subscriptions without tearing down subviews.
struct PanelPagesView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let pages: [PanelPage]
  @State private var chosen = 0
  @State private var forward = true
  @State private var visited = VisitedPages(initial: 0)

  var body: some View {
    let shown = visited.activeIndex(chosen: chosen, count: pages.count)
    VStack(alignment: .leading, spacing: 12) {
      Segments(names: pages.map(\.name), chosen: Binding(get: { shown }, set: turn))
      if !pages.isEmpty {
        ActivePageLayout {
          ForEach(Array(pages.indices), id: \.self) { index in
            if visited.isMounted(index, active: shown) {
              let active = index == shown
              PanelRowsView(rows: pages[index].rows)
                .layoutValue(key: ActivePageKey.self, value: active)
                .opacity(active ? 1 : 0)
                .offset(x: reduceMotion || active ? 0 : (index < shown ? -14 : 14))
                .allowsHitTesting(active)
                .accessibilityHidden(!active)
                .transition(
                  .asymmetric(
                    insertion: .offset(x: forward ? 14 : -14).combined(with: .opacity),
                    removal: .opacity))
            }
          }
        }
        .clipped()
      }
    }
    .onChange(of: pages.count, initial: true) { _, count in
      let clamped = visited.activeIndex(chosen: chosen, count: count)
      if chosen != clamped { chosen = clamped }
      visited.reconcile(chosen: clamped, count: count)
    }
  }

  private func turn(to page: Int) {
    let target = visited.activeIndex(chosen: page, count: pages.count)
    forward = target >= chosen
    withAnimation(Motion.glide(reduced: reduceMotion)) {
      visited.visit(target, count: pages.count)
      chosen = target
    }
  }
}

private struct ActivePageKey: LayoutValueKey {
  static let defaultValue = false
}

/// Lays out visited pages in place while reporting only the active page's height, so a tall hidden page never
/// inflates a shorter active page or alters card fold detection.
private struct ActivePageLayout: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    if let active = subviews.first(where: { $0[ActivePageKey.self] }) {
      return active.sizeThatFits(proposal)
    }
    return subviews.first?.sizeThatFits(proposal) ?? .zero
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let widthProposal = ProposedViewSize(width: bounds.width, height: nil)
    for subview in subviews {
      subview.place(at: bounds.origin, anchor: .topLeading, proposal: widthProposal)
    }
  }
}

/// A segmented control on a soft track, its thumb springing to the chosen segment.
struct Segments: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let names: [String]
  @Binding var chosen: Int
  @Namespace private var thumb

  var body: some View {
    HStack(spacing: 0) {
      ForEach(names.indices, id: \.self) { index in
        Button {
          withAnimation(Motion.spring(reduced: reduceMotion)) { chosen = index }
        } label: {
          Text(verbatim: names[index])
            .font(Typeface.segment)
            .foregroundStyle(index == chosen ? AnyShapeStyle(Ink.ink) : AnyShapeStyle(Ink.inkMuted))
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background {
              if index == chosen {
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Ink.segmentThumb)
                  .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                      .strokeBorder(
                        LinearGradient(colors: [Ink.rim.dark, .clear], startPoint: .top, endPoint: .center),
                        lineWidth: Metrics.hairline)
                  }
                  .shadow(color: .black.opacity(0.14), radius: 3, y: 1.5)
                  .matchedGeometryEffect(id: "thumb", in: thumb)
              }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .pointerHighlight()
        .accessibilityAddTraits(index == chosen ? .isSelected : [])
      }
    }
    .padding(3)
    .background(Ink.nestVeil, in: .rect(cornerRadius: 14, style: .continuous))
    .sensoryFeedback(.selection, trigger: chosen)
  }
}
