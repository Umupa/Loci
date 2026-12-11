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
        .modifier(FoldMask(active: folds))
    }
    .padding(.horizontal, 16)
    .padding(.top, 14)
    .padding(.bottom, 16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .cardFace()
  }
}

private struct FoldMask: ViewModifier {
  let active: Bool

  @ViewBuilder func body(content: Content) -> some View {
    if active {
      content.mask {
        LinearGradient(
          stops: [.init(color: .black, location: 0.78), .init(color: .clear, location: 1)],
          startPoint: .top, endPoint: .bottom)
      }
    } else {
      content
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

/// A paged panel: a segmented control naming the pages, and the chosen page sliding in from the side it was
/// turned to.
struct PanelPagesView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let pages: [PanelPage]
  @State private var chosen = 0
  @State private var forward = true

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Segments(names: pages.map(\.name), chosen: Binding(get: { chosen }, set: turn))
      if pages.indices.contains(chosen) {
        PanelRowsView(rows: pages[chosen].rows)
          .id(chosen)
          .transition(
            .asymmetric(
              insertion: .offset(x: forward ? 14 : -14).combined(with: .opacity),
              removal: .opacity))
      }
    }
  }

  private func turn(to page: Int) {
    forward = page >= chosen
    withAnimation(Motion.glide(reduced: reduceMotion)) { chosen = page }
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
