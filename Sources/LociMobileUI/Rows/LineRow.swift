import Charts
import LociGlance
import LociModel
import SwiftUI

/// A large number over a line, with spans to switch between. Touching the line puts a crosshair on the
/// nearest point and the large number follows the finger.
struct LineRow: View {
  @Environment(\.panelContext) private var context
  @Environment(\.chartHeight) private var chartHeight
  @Environment(\.colorScheme) private var scheme
  let chart: PanelLineChart
  @State private var chosen = 0
  @State private var history: Feed<SourceHistory?>?
  @State private var touched: SourcePoint?

  private var fields: [(span: PanelRange, field: SourceField)] {
    chart.spans.compactMap { span in chart.ranges[span].map { (span, $0) } }
  }

  var body: some View {
    let points = self.points
    let change =
      touched.flatMap { point in points.first.map { (point.value - $0.value) / $0.value } }
      ?? context.number(chart.change)
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        Text(verbatim: Figures.number(touched?.value ?? context.number(chart.value), style: chart.style))
          .font(.system(size: 30, weight: .semibold)).monospacedDigit().kerning(-0.6)
          .foregroundStyle(Ink.ink)
          .contentTransition(.numericText())
        Text(verbatim: Figures.change(change)).font(Typeface.mono).foregroundStyle(Figures.tone(change))
        Spacer(minLength: 0)
        if let touched {
          Text(touched.at.date, format: .dateTime.month().day().hour().minute())
            .font(Typeface.monoSmall).foregroundStyle(Ink.inkFaint)
        }
      }
      .lineLimit(1)
      chartView(points)
        .frame(height: chartHeight)
      if fields.count > 1 {
        Segments(names: fields.map(\.span.rawValue.localizedUppercase), chosen: $chosen)
      }
    }
    .padding(.horizontal, 2)
    .subscribing(subscription, into: $history)
    .onChange(of: chosen) { touched = nil }
    .sensoryFeedback(.selection, trigger: touched?.at)
  }

  private func chartView(_ points: [SourcePoint]) -> some View {
    let first = points.first?.value
    let tone = Figures.tone(first.flatMap { start in points.last.map { $0.value - start } }).color(in: scheme)
    let values = points.map(\.value)
    let low = values.min() ?? 0
    let high = values.max() ?? 1
    let pad = max((high - low) * 0.08, abs(high) * 0.0005)
    return Chart {
      if let first {
        RuleMark(y: .value("start", first))
          .foregroundStyle(Ink.inkFaint)
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
      }
      ForEach(points, id: \.at) { point in
        AreaMark(x: .value("at", point.at.date), yStart: .value("low", low - pad), yEnd: .value("value", point.value))
          .foregroundStyle(
            LinearGradient(colors: [tone.opacity(0.28), tone.opacity(0)], startPoint: .top, endPoint: .bottom))
        LineMark(x: .value("at", point.at.date), y: .value("value", point.value))
          .foregroundStyle(tone)
          .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
      }
      if let touched {
        RuleMark(x: .value("at", touched.at.date)).foregroundStyle(Ink.lineStrong)
        PointMark(x: .value("at", touched.at.date), y: .value("value", touched.value))
          .symbol { Circle().fill(Ink.card).stroke(tone, lineWidth: 2).frame(width: 10, height: 10) }
      }
    }
    .chartXAxis(.hidden)
    .chartYAxis(.hidden)
    .chartYScale(domain: (low - pad)...(high + pad))
    .chartOverlay { proxy in
      Rectangle().fill(.clear).contentShape(.rect)
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              guard let date: Date = proxy.value(atX: value.location.x) else { return }
              touched = points.min { abs($0.at.date.timeIntervalSince(date)) < abs($1.at.date.timeIntervalSince(date)) }
            }
            .onEnded { _ in touched = nil }
        )
        .onContinuousHover { phase in
          switch phase {
          case .active(let location):
            guard let date: Date = proxy.value(atX: location.x) else { return }
            touched = points.min { abs($0.at.date.timeIntervalSince(date)) < abs($1.at.date.timeIntervalSince(date)) }
          case .ended: touched = nil
          }
        }
    }
  }

  private var subscription: WatchSourceHistory? {
    guard !fields.isEmpty else { return nil }
    let (span, field) = fields[min(chosen, fields.count - 1)]
    return WatchSourceHistory(SourceKey(context.home, field.source), field: field, range: span)
  }

  private var points: [SourcePoint] {
    guard case .value(.points(let points)?) = history else { return [] }
    return points
  }
}
