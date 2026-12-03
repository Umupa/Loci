import LociGlance
import LociModel
import SwiftUI

/// A panel as a full-width card: the sites it reads and its title, then its rows. A tall panel is folded at
/// `Metrics.foldedPanel`, fading out at its foot. The button at its top right opens it full screen, growing out
/// of the card.
struct PanelCard: View {
  let panel: Panel
  let refreshing: Bool
  /// Opens the panel full screen from the card's frame on the screen.
  let expand: (CGRect) -> Void
  @State private var height: CGFloat = 0
  @State private var frame = CGRect.zero

  private var folds: Bool { height > Metrics.foldedPanel + 1 }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      PanelHeader(panel: panel, refreshing: refreshing) {
        Button {
          expand(frame)
        } label: {
          Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Ink.inkFaint)
            .frame(width: 32, height: 32)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .pointerHighlight()
        .accessibilityLabel(Text(.mobile("panel.open")))
      }
      PanelBodyView(content: panel.body)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        .frame(height: folds ? Metrics.foldedPanel : nil, alignment: .top)
        .clipped()
        .mask {
          LinearGradient(
            stops: [.init(color: .black, location: folds ? 0.78 : 1), .init(color: .clear, location: 1)],
            startPoint: .top, endPoint: .bottom)
        }
    }
    .padding(.horizontal, 16)
    .padding(.top, 16)
    .padding(.bottom, 18)
    .frame(maxWidth: .infinity, alignment: .leading)
    .cardFace()
    .onGeometryChange(
      for: CGRect.self,
      of: { $0.frame(in: .global) },
      action: { frame = $0 }
    )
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
    .frame(minHeight: 32)
  }
}

/// What a panel shows under its title: its rows, or its pages under a segmented control.
struct PanelBodyView: View {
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
    VStack(alignment: .leading, spacing: 14) {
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
            .frame(height: 34)
            .background {
              if index == chosen {
                RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Ink.segmentThumb)
                  .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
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
    .background(Ink.fill, in: .rect(cornerRadius: 16, style: .continuous))
    .sensoryFeedback(.selection, trigger: chosen)
  }
}
