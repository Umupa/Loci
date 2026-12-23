import SwiftUI

/// The bars a tap in the middle of a reading page brings: above, the way back and the title; below, the book's
/// contents, how far in the reader is to drag, and Aa. While they are away, a hairline at the foot keeps the place.
struct ReaderBars: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.chromeInsets) private var insets
  @Environment(\.mobileLayout) private var layout
  let chrome: ReaderChrome
  let title: String
  let back: () -> Void
  var foot: Foot?

  /// What the lower bar does; a reading without one, such as a paper's PDF, has only the upper bar.
  struct Foot {
    var contents: (() -> Void)?
    var look: () -> Void
    var preview: ((Double) -> String?)?
    var jump: (Double) -> Void
  }

  var body: some View {
    VStack(spacing: 0) {
      if chrome.shown {
        head.transition(.move(edge: .top).combined(with: .opacity))
      }
      Spacer(minLength: 0)
      if let foot {
        if chrome.shown {
          lower(foot).transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
          PlaceLine(chrome: chrome).transition(.opacity)
        }
      }
    }
    .background(alignment: .top) { veil(.top) }
    .background(alignment: .bottom) { if foot != nil { veil(.bottom) } }
    .animation(Motion.glide(reduced: reduceMotion), value: chrome.shown)
  }

  /// The paper over the status bar and the home indicator, so text scrolling under them does not run into the
  /// clock or the hairline.
  private func veil(_ edge: VerticalEdge) -> some View {
    Backdrop()
      .mask {
        LinearGradient(
          stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
          startPoint: edge == .top ? .top : .bottom, endPoint: edge == .top ? .bottom : .top)
      }
      .frame(height: (edge == .top ? insets.top : insets.bottom) + 12)
      .frame(maxHeight: .infinity, alignment: edge == .top ? .top : .bottom)
      .ignoresSafeArea()
      .allowsHitTesting(false)
  }

  private var head: some View {
    HStack(spacing: 0) {
      if layout.isSplit {
        Color.clear.frame(width: 44, height: 44)
      } else {
        Button(action: back) {
          Image(systemName: "chevron.left")
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Ink.ink)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .pointerHighlight()
        .accessibilityLabel(Text(.mobile("reader.back")))
      }
      Text(verbatim: title)
        .font(Typeface.line)
        .foregroundStyle(Ink.ink)
        .lineLimit(1)
        .frame(maxWidth: .infinity)
      if layout.isSplit {
        Button(action: back) {
          Image(systemName: "xmark")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Ink.inkMuted)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .pointerHighlight()
        .accessibilityLabel(Text(.mobile("reader.close")))
      } else {
        Color.clear.frame(width: 44, height: 44)
      }
    }
    .padding(.horizontal, 6)
    .padding(.bottom, 2)
    .background { BarFace(edge: .bottom) }
  }

  private func lower(_ foot: Foot) -> some View {
    HStack(spacing: 4) {
      if let contents = foot.contents {
        icon("list.bullet", label: .mobile("reader.contents"), action: contents)
      }
      ReadingSlider(chrome: chrome, preview: foot.preview, jump: foot.jump)
        .padding(.leading, foot.contents == nil ? 14 : 0)
      icon("textformat.size", label: .mobile("reader.look"), action: foot.look)
    }
    .padding(.horizontal, 6)
    .padding(.top, 4)
    .background { BarFace(edge: .top) }
  }

  private func icon(_ symbol: String, label: LocalizedStringResource, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 18))
        .foregroundStyle(Ink.ink)
        .environment(\.locale, ReadingLook.glyphs)
        .frame(width: 44, height: 44)
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .pointerHighlight()
    .accessibilityLabel(Text(label))
  }
}

/// The face of a reading bar: the paper, veiled over what scrolls under it, out to the screen's edge, with a
/// hairline toward the text.
private struct BarFace: View {
  let edge: VerticalEdge

  var body: some View {
    Rectangle()
      .fill(Ink.paperVeil)
      .background(.ultraThinMaterial)
      .overlay(alignment: edge == .top ? .top : .bottom) {
        Rectangle().fill(Ink.line).frame(height: Metrics.hairline)
      }
      .ignoresSafeArea(edges: edge == .top ? .bottom : .top)
  }
}

/// How far through the reading is, as a hairline at the foot of the page while the bars are away.
private struct PlaceLine: View {
  let chrome: ReaderChrome

  var body: some View {
    let share = chrome.share
    GeometryReader { proxy in
      ZStack(alignment: .leading) {
        Rectangle().fill(Ink.fill)
        Rectangle().fill(Ink.accent.opacity(0.8)).frame(width: proxy.size.width * min(max(share, 0), 1))
      }
    }
    .frame(height: 2)
    .clipShape(.capsule)
    .padding(.horizontal, ReadingMeasure.margin)
    .padding(.bottom, 4)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

/// How far in the reader is, to drag: the page goes there when the thumb is let go, not while it moves. A book
/// names the part the thumb is over.
struct ReadingSlider: View {
  @Environment(\.colorScheme) private var scheme
  let chrome: ReaderChrome
  let preview: ((Double) -> String?)?
  let jump: (Double) -> Void
  @State private var dragging: Double?

  private var share: Double { chrome.share }

  var body: some View {
    let value = min(max(dragging ?? share, 0), 1)
    GeometryReader { proxy in
      track(value, width: proxy.size.width)
    }
    .frame(height: 44)
    .overlay(alignment: .top) {
      if let dragging, let title = preview?(dragging) {
        Text(verbatim: title)
          .font(Typeface.small)
          .foregroundStyle(Ink.ink)
          .lineLimit(1)
          .padding(.horizontal, 12)
          .padding(.vertical, 7)
          .cardFace(corner: 14)
          .offset(y: -40)
          .transition(.opacity)
      }
    }
    .animation(.snappy(duration: 0.2), value: dragging == nil)
    .accessibilityElement()
    .accessibilityLabel(Text(.mobile("reader.progress")))
    .accessibilityValue(Text(verbatim: "\(Int((value * 100).rounded()))%"))
    .accessibilityAdjustableAction(adjust)
  }

  private func track(_ value: Double, width: CGFloat) -> some View {
    let thumb: CGFloat = dragging == nil ? 14 : 22
    let filled = max(3, width * value)
    let x = min(max(width * value - thumb / 2, -thumb / 4), width - thumb * 3 / 4)
    return ZStack(alignment: .leading) {
      Capsule().fill(Ink.fillStrong).frame(height: 3)
      Capsule().fill(Ink.accent).frame(width: filled, height: 3)
      Circle()
        .fill(Ink.thumb)
        .shadow(color: Ink.shadow.color(in: scheme).opacity(0.35), radius: 4, y: 1)
        .frame(width: thumb, height: thumb)
        .offset(x: x)
    }
    .frame(maxHeight: .infinity)
    .contentShape(.rect)
    .gesture(
      DragGesture(minimumDistance: 0)
        .onChanged { dragging = min(max($0.location.x / max(width, 1), 0), 1) }
        .onEnded { _ in
          if let dragging { jump(dragging) }
          dragging = nil
        })
  }

  private func adjust(_ direction: AccessibilityAdjustmentDirection) {
    switch direction {
    case .increment: jump(min(share + 0.05, 1))
    case .decrement: jump(max(share - 0.05, 0))
    @unknown default: break
    }
  }
}
