import LociModel
import SwiftUI

/// A panel opened full screen. It grows out of its card, its rows following a beat later, and shrinks back
/// into the card when closed. Its charts are taller here; holding one reads it, and its spans switch below it.
struct PanelSheet: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.chromeInsets) private var insets
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let expanded: ExpandedPanel
  @State private var column: Feed<PanelColumn>?
  @State private var grown = false
  @State private var settled = false
  @State private var chartHeight = SheetFill.least
  @State private var room: CGFloat = 0

  private var panel: Panel { column?.value.flatMap { find(in: $0) } ?? expanded.panel }

  var body: some View {
    ZStack(alignment: .top) {
      Backdrop()
      ScrollView {
        PanelBodyView(content: panel.body)
          .environment(\.chartHeight, chartHeight)
          .padding(.horizontal, 16)
          .padding(.vertical, 18)
          .onGeometryChange(for: CGFloat.self, of: \.size.height) { fill(measured: $0) }
          .frame(maxWidth: .infinity, minHeight: room, alignment: .topLeading)
          .background(Ink.card, in: .rect(cornerRadius: Metrics.panelCorner, style: .continuous))
      }
      .onScrollGeometryChange(for: CGFloat.self) { geometry in
        geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom
      } action: { _, height in
        room = height
      }
      .contentMargins(.top, insets.top + Metrics.chrome + 26, for: .scrollContent)
      .contentMargins(.bottom, insets.bottom + 40, for: .scrollContent)
      .contentMargins(.horizontal, Metrics.gutter, for: .scrollContent)
      .scrollIndicators(.hidden)
      .opacity(settled ? 1 : 0)
      .offset(y: settled ? 0 : 16)
      TopVeil(height: insets.top + Metrics.chrome + 26)
      PanelHeader(
        panel: panel, refreshing: column?.value?.refreshing.contains(expanded.key) == true,
        titleFont: .system(size: 20, weight: .semibold)
      ) {
        GlassCircleButton(symbol: "chevron.down", label: .mobile("panel.fold"), action: close)
      }
      .padding(.leading, 20)
      .padding(.trailing, 16)
      .padding(.top, insets.top + 4)
    }
    .clipShape(SheetClip(card: expanded.card, progress: grown ? 1 : 0))
    .ignoresSafeArea()
    .environment(\.panelRef, expanded.ref)
    .environment(\.panelKey, expanded.key)
    .environment(
      \.panelContext,
      PanelContext(
        home: expanded.ref.home, readings: column?.value?.readings ?? PanelReadings(),
        marks: column?.value?.marks ?? [:])
    )
    .subscribing(WatchPanelColumn(of: expanded.page), into: $column)
    .onAppear(perform: open)
  }

  private func find(in column: PanelColumn) -> Panel? {
    column.slots.lazy.compactMap { slot -> Panel? in
      switch slot {
      case .reading: nil
      case .panel(let panel): panel.name == expanded.key ? panel : nil
      case .pinned(let project, let panel):
        PanelRef(panel.name, in: .project(project)).key == expanded.key ? panel : nil
      }
    }.first
  }

  /// Gives the panel's charts what room the screen has left under its rows.
  private func fill(measured: CGFloat) {
    let next = SheetFill.chartHeight(
      now: chartHeight, measured: measured, room: room, charts: SheetFill.charts(in: panel.body))
    if abs(next - chartHeight) >= 1 { chartHeight = next }
  }

  private func open() {
    withAnimation(Motion.glide(reduced: reduceMotion)) { grown = true }
    withAnimation(Motion.glide(reduced: reduceMotion).delay(reduceMotion ? 0 : 0.12)) { settled = true }
  }

  private func close() {
    withAnimation(.easeOut(duration: 0.18)) { settled = false }
    withAnimation(Motion.glide(reduced: reduceMotion), completionCriteria: .logicallyComplete) {
      grown = false
    } completion: {
      shell.expanded = nil
    }
  }
}

/// How a panel opened full screen uses the screen: its card reaches the foot of the screen, and its charts
/// share whatever room the rows leave, never shorter than `least`.
enum SheetFill {
  static let least: CGFloat = 240

  /// How many rows of the body are charts that can grow; for pages, the most on any page.
  static func charts(in body: PanelBody) -> Int {
    switch body {
    case .rows(let rows): charts(in: rows)
    case .pages(let pages): pages.map { charts(in: $0.rows) }.max() ?? 0
    }
  }

  /// The next chart height: what it is `now`, grown or shrunk by the gap between the rows' `measured` height and
  /// the `room` on screen, shared among the charts. Repeating it settles where the rows fill the room.
  static func chartHeight(now: CGFloat, measured: CGFloat, room: CGFloat, charts: Int) -> CGFloat {
    guard charts > 0, room > 0 else { return least }
    return max(least, now + (room - measured) / CGFloat(charts))
  }

  private static func charts(in rows: [PanelRow]) -> Int {
    rows.count { row in
      switch row {
      case .line, .candles, .heat: true
      default: false
      }
    }
  }
}

/// The screen cut down to the card it grows out of: at 0 the card's rectangle and corners, at 1 the whole
/// screen with the screen's own corners.
struct SheetClip: Shape {
  let card: CGRect
  var progress: CGFloat

  /// Close to the corners of the iPhone's screen.
  static let screenCorner: CGFloat = 56

  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  func path(in rect: CGRect) -> Path {
    let from = card.isEmpty ? rect : card
    let mix = { (start: CGFloat, end: CGFloat) in start + (end - start) * progress }
    let shown = CGRect(
      x: mix(from.minX, rect.minX), y: mix(from.minY, rect.minY), width: mix(from.width, rect.width),
      height: mix(from.height, rect.height))
    let corner = mix(Metrics.panelCorner, Self.screenCorner)
    return Path(roundedRect: shown, cornerRadius: corner, style: .continuous)
  }
}

/// The paper over the top of what scrolls under a sheet's title, fading out below it.
private struct TopVeil: View {
  let height: CGFloat

  var body: some View {
    Backdrop()
      .mask {
        VStack(spacing: 0) {
          LinearGradient(
            stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
            startPoint: .top, endPoint: .bottom
          )
          .frame(height: height)
          Spacer(minLength: 0)
        }
        .ignoresSafeArea()
      }
      .allowsHitTesting(false)
  }
}
