import LociModel
import SwiftUI

/// A large number over a line, with spans to switch between. Hovering puts a crosshair on the nearest
/// point and the large number follows it.
struct PanelLineView: View, Equatable {
  let chart: PanelLineChart
  /// What each span draws, never empty.
  private let fields: [(span: PanelRange, field: SourceField)]
  @Environment(\.host) private var host
  @Environment(\.panelReadingsStore) private var readingsStore
  @Environment(\.panelReadingsHome) private var readingsHome
  @Environment(\.panelData) private var fallbackData
  @Environment(\.sourceHistoryCache) private var injectedHistoryCache
  @Environment(\.reducesMotion) private var reduceMotion
  @State private var chosen = 0
  @State private var sink = HistorySink()
  @State private var pointed: SourcePoint?

  private struct WatchRequest: Equatable {
    let key: SourceHistoryCache.Key
    let fetched: Timestamp?
  }

  /// `nil` for a chart with no span to draw.
  init?(chart: PanelLineChart) {
    let fields = chart.spans.compactMap { span in chart.ranges[span].map { (span, $0) } }
    guard !fields.isEmpty else { return nil }
    self.chart = chart
    self.fields = fields
  }

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.chart == rhs.chart
  }

  var body: some View {
    let data = PanelDataAccess(store: readingsStore, home: readingsHome, fallback: fallbackData)
    let (span, field) = fields[min(chosen, fields.count - 1)]
    let key = SourceHistoryCache.Key(source: data.key(field), field: field, range: span)
    let fetched = data.fetched(of: key.source)
    let cache = injectedHistoryCache ?? SourceHistoryCache.shared
    let resolved = resolveSeries(key: key, fetched: fetched, cache: cache)
    let points = resolved.points
    let change =
      pointed.flatMap { point in points.first.map { (point.value - $0.value) / $0.value } }
      ?? data.number(chart.change)
    VStack(alignment: .leading, spacing: Spacing.xs) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
        Text(verbatim: PanelFigures.number(pointed?.value ?? data.number(chart.value), style: chart.style))
          .font(.system(size: 28, weight: .semibold)).kerning(-0.5).monospacedDigit()
          .foregroundStyle(Palette.ink)
          .contentTransition(.numericText())
        Text(verbatim: PanelFigures.change(change))
          .font(.system(size: 14, weight: .semibold)).monospacedDigit()
          .foregroundStyle(PanelFigures.tone(change))
          .contentTransition(.numericText())
      }
      .lineLimit(1)
      .animation(reduceMotion ? nil : Motion.quick, value: pointed == nil)
      ZStack {
        PanelLineCanvas(points: points).equatable()
        PanelLineHoverOverlay(points: points, pointed: $pointed, style: chart.style)
      }
      .frame(height: 150)
      if fields.count > 1 {
        PanelSpans(spans: fields.map(\.span), chosen: $chosen)
      }
    }
    .onChange(of: chosen) { pointed = nil }
    .task(id: resolved.request) {
      let targetCache = injectedHistoryCache ?? SourceHistoryCache.shared
      if let request = resolved.request {
        let store = readingsStore
        let fallback = fallbackData
        targetCache.attach(sink, to: request.key, fetched: request.fetched, host: host) {
          store?.fetched(of: request.key.source) ?? fallback.readings.snapshots[request.key.source]?.fetched
        }
      } else {
        targetCache.detach(sink, allowBackgroundFill: true)
      }
    }
    .onDisappear {
      (injectedHistoryCache ?? SourceHistoryCache.shared).detach(sink, allowBackgroundFill: false)
    }
    .padding(.bottom, Spacing.xs)
  }

  private func resolveSeries(
    key: SourceHistoryCache.Key, fetched: Timestamp?, cache: SourceHistoryCache
  ) -> (points: [SourcePoint], request: WatchRequest?) {
    let deliveredPoints = sink.key == key ? sink.points : nil
    let cached = cache.entry(for: key)
    let points = cached?.points ?? deliveredPoints ?? []
    let isFresh = cached != nil && cached?.fetched == fetched
    if !cache.isWatching(sink, key: key), isFresh {
      return (points, nil)
    }
    return (points, WatchRequest(key: key, fetched: fetched))
  }
}

/// Geometry helper shared by `PanelLineCanvas` and `PanelLineHoverOverlay` for consistent point placement.
private struct LineMetrics {
  let yMin: Double
  let ySpan: Double
  let startMs: Double
  let msSpan: Double
  let tone: Color

  init(points: [SourcePoint]) {
    if let first = points.first {
      var low = first.value
      var high = first.value
      for point in points.dropFirst() {
        if point.value < low { low = point.value }
        if point.value > high { high = point.value }
      }
      let pad = max((high - low) * 0.08, abs(high) * 0.0005)
      yMin = low - pad
      ySpan = max((high + pad) - yMin, 0.0001)
      startMs = Double(first.at.millisecondsSince1970)
      let endMs = Double((points.last ?? first).at.millisecondsSince1970)
      msSpan = endMs - startMs
      tone = PanelFigures.tone(points.last.map { $0.value - first.value })
    } else {
      yMin = 0
      ySpan = 1
      startMs = 0
      msSpan = 0
      tone = Palette.ink
    }
  }

  func pointPosition(for point: SourcePoint, in size: CGSize) -> CGPoint {
    let x: CGFloat =
      msSpan > 0
      ? size.width * CGFloat((Double(point.at.millisecondsSince1970) - startMs) / msSpan)
      : size.width / 2
    let y = yPosition(for: point.value, in: size)
    return CGPoint(x: x, y: y)
  }

  func yPosition(for value: Double, in size: CGSize) -> CGFloat {
    let normalized = (value - yMin) / ySpan
    return size.height * (1 - CGFloat(normalized))
  }
}

/// Direct `Canvas` renderer for the line curve, gradient fill, and dashed start baseline; avoids rebuilding
/// SwiftUI `Charts.Chart` on range switches and skips redraws completely while scrubbing the hover crosshair.
private struct PanelLineCanvas: View, Equatable {
  let points: [SourcePoint]

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.points == rhs.points
  }

  var body: some View {
    Canvas { context, size in
      guard let first = points.first, size.width > 0, size.height > 0 else { return }
      let metrics = LineMetrics(points: points)
      let startY = metrics.yPosition(for: first.value, in: size)
      var baseline = Path()
      baseline.move(to: CGPoint(x: 0, y: startY))
      baseline.addLine(to: CGPoint(x: size.width, y: startY))
      context.stroke(baseline, with: .color(Palette.inkFaint), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))

      guard points.count > 1 else { return }
      var line = Path()
      var area = Path()
      var minY = size.height
      for (index, point) in points.enumerated() {
        let location = metrics.pointPosition(for: point, in: size)
        if location.y < minY { minY = location.y }
        if index == 0 {
          line.move(to: location)
          area.move(to: CGPoint(x: location.x, y: size.height))
          area.addLine(to: location)
        } else {
          line.addLine(to: location)
          area.addLine(to: location)
        }
      }
      if let last = points.last {
        let endX = metrics.pointPosition(for: last, in: size).x
        area.addLine(to: CGPoint(x: endX, y: size.height))
        area.closeSubpath()
      }
      context.fill(
        area,
        with: .linearGradient(
          Gradient(colors: [metrics.tone.opacity(0.22), metrics.tone.opacity(0)]),
          startPoint: CGPoint(x: 0, y: minY), endPoint: CGPoint(x: 0, y: size.height)))
      context.stroke(
        line, with: .color(metrics.tone), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
    }
  }
}

/// Interactive hover crosshair, highlight dot, and value pill overlaid over `PanelLineCanvas`.
private struct PanelLineHoverOverlay: View {
  let points: [SourcePoint]
  @Binding var pointed: SourcePoint?
  let style: PanelStyle

  var body: some View {
    GeometryReader { proxy in
      let size = proxy.size
      ZStack(alignment: .topLeading) {
        Rectangle().fill(.clear).contentShape(Rectangle())
          .onContinuousHover { phase in
            switch phase {
            case .active(let location):
              let nearest = nearestPoint(atX: location.x, width: size.width)
              if pointed != nearest { pointed = nearest }
            case .ended:
              if pointed != nil { pointed = nil }
            }
          }
        if let pointed, !points.isEmpty, size.width > 0, size.height > 0 {
          let metrics = LineMetrics(points: points)
          let position = metrics.pointPosition(for: pointed, in: size)
          Rectangle().fill(Palette.lineStrong)
            .frame(width: 1, height: size.height)
            .position(x: position.x, y: size.height / 2)
            .allowsHitTesting(false)
          Circle().fill(Palette.surface).stroke(metrics.tone, lineWidth: 2)
            .frame(width: 9, height: 9)
            .position(position)
            .allowsHitTesting(false)
          let pillX = min(max(position.x, 36), max(36, size.width - 36))
          let pillY = position.y > 28 ? position.y - 18 : position.y + 18
          Text(verbatim: PanelFigures.number(pointed.value, style: style))
            .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
            .foregroundStyle(Palette.canvas)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Palette.ink, in: .rect(cornerRadius: 7, style: .continuous))
            .fixedSize()
            .position(x: pillX, y: pillY)
            .allowsHitTesting(false)
        }
      }
    }
  }

  private func nearestPoint(atX x: CGFloat, width: CGFloat) -> SourcePoint? {
    guard !points.isEmpty, width > 0 else { return nil }
    guard points.count > 1 else { return points[0] }
    let clamped = min(max(Double(x / width), 0), 1)
    let startMs = Double(points[0].at.millisecondsSince1970)
    let endMs = Double(points[points.count - 1].at.millisecondsSince1970)
    let target = startMs + clamped * (endMs - startMs)
    var low = 0
    var high = points.count - 1
    while low < high {
      let mid = low + (high - low) / 2
      if Double(points[mid].at.millisecondsSince1970) < target {
        low = mid + 1
      } else {
        high = mid
      }
    }
    guard low > 0 else { return points[0] }
    let before = points[low - 1]
    let after = points[low]
    let distBefore = abs(Double(before.at.millisecondsSince1970) - target)
    let distAfter = abs(Double(after.at.millisecondsSince1970) - target)
    return distBefore < distAfter ? before : after
  }
}

/// The spans a line switches between, as a row of tabs; animates only the selection thumb locally.
private struct PanelSpans: View {
  let spans: [PanelRange]
  /// The index of the span shown.
  @Binding var chosen: Int
  @Environment(\.reducesMotion) private var reduceMotion
  @Namespace private var thumb

  var body: some View {
    HStack(spacing: 0) {
      ForEach(Array(spans.enumerated()), id: \.offset) { index, span in
        let on = index == chosen
        Button {
          chosen = index
        } label: {
          Text(.loci(span.label))
            .font(.system(size: 12))
            .foregroundStyle(on ? Palette.ink : Palette.inkMuted)
            .frame(maxWidth: .infinity, minHeight: 24)
            .background {
              if on {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.surface)
                  .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
                  .matchedGeometryEffect(id: "thumb", in: thumb)
              }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
      }
    }
    .padding(2)
    .background(Palette.fillStrong, in: .rect(cornerRadius: 10, style: .continuous))
    .animation(reduceMotion ? nil : Motion.quick, value: chosen)
  }
}

extension PanelRange {
  var label: String.LocalizationValue {
    switch self {
    case .day: "panels.rangeDay"
    case .fiveDays: "panels.rangeFiveDays"
    case .month: "panels.rangeMonth"
    case .year: "panels.rangeYear"
    case .fiveYears: "panels.rangeFiveYears"
    }
  }
}
