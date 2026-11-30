import LociModel
import SwiftUI

/// A panel as a full-width card: the sites it reads and its title, then its rows. A tall panel stays folded at
/// `Metrics.foldedPanel`, fading out at its foot, until it is opened out.
struct PanelCard: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let panel: Panel
  let refreshing: Bool
  @State private var open = false
  @State private var height: CGFloat = 0

  private var folds: Bool { height > Metrics.foldedPanel + 1 }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      header
      PanelBodyView(content: panel.body)
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        .frame(height: folds && !open ? Metrics.foldedPanel : nil, alignment: .top)
        .clipped()
        .mask {
          LinearGradient(
            stops: [.init(color: .black, location: folds && !open ? 0.78 : 1), .init(color: .clear, location: 1)],
            startPoint: .top, endPoint: .bottom)
        }
    }
    .padding(.horizontal, 16)
    .padding(.top, 16)
    .padding(.bottom, 18)
    .frame(maxWidth: .infinity, alignment: .leading)
    .cardFace()
  }

  private var header: some View {
    HStack(spacing: 10) {
      if !panel.sources.isEmpty {
        HStack(spacing: -8) {
          ForEach(panel.sources.prefix(3), id: \.self) { SiteBadge(site: $0) }
        }
      }
      Text(verbatim: panel.title).font(Typeface.panelTitle).foregroundStyle(Ink.ink).lineLimit(1)
      if refreshing {
        ProgressView().controlSize(.small).tint(Ink.inkFaint)
      }
      Spacer(minLength: 0)
      if folds {
        Button {
          withAnimation(Motion.glide(reduced: reduceMotion)) { open.toggle() }
        } label: {
          Image(systemName: open ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Ink.inkFaint)
            .frame(width: 32, height: 32)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(open ? .mobile("panel.fold") : .mobile("panel.open")))
      }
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
        .accessibilityAddTraits(index == chosen ? .isSelected : [])
      }
    }
    .padding(3)
    .background(Ink.fill, in: .rect(cornerRadius: 16, style: .continuous))
    .sensoryFeedback(.selection, trigger: chosen)
  }
}
