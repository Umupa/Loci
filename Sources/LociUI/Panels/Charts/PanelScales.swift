import LociModel
import SwiftUI
import os

/// Where a value stands in its history: a ruler marked where it is, the lowest and highest at its ends.
struct PanelRulerView: View, Equatable {
  let ruler: PanelRuler
  @Environment(\.panelReadingsStore) private var readingsStore
  @Environment(\.panelReadingsHome) private var readingsHome
  @Environment(\.panelData) private var fallbackData
  @Environment(\.reducesMotion) private var reduceMotion

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.ruler == rhs.ruler
  }

  var body: some View {
    let data = PanelDataAccess(store: readingsStore, home: readingsHome, fallback: fallbackData)
    let share = data.number(ruler.share)
    VStack(alignment: .leading, spacing: Spacing.xs) {
      HStack(alignment: .firstTextBaseline) {
        Text(verbatim: ruler.label).font(.system(size: 12.5)).foregroundStyle(Palette.inkMuted).lineLimit(1)
        Spacer(minLength: Spacing.xs)
        Text(
          joining: Text(verbatim: PanelFigures.number(data.number(ruler.value), style: ruler.style))
            .fontWeight(.semibold).foregroundStyle(Palette.ink),
          Text(verbatim: share.map { " · \(PanelFigures.plain($0 * 100, digits: 0))%" } ?? "")
            .foregroundStyle(Palette.inkMuted)
        )
        .font(.system(size: 12.5))
      }
      .monospacedDigit()
      ZStack {
        Capsule().fill(
          LinearGradient(
            stops: [
              .init(color: Palette.fall.opacity(0.14), location: 0), .init(color: Palette.fill, location: 0.45),
              .init(color: Palette.fill, location: 0.55), .init(color: Palette.rise.opacity(0.14), location: 1),
            ], startPoint: .leading, endPoint: .trailing))
        Canvas { context, size in
          for tick in [0.2, 0.4, 0.6, 0.8] {
            let rect = CGRect(x: size.width * tick, y: (size.height - 4) / 2, width: 1, height: 4)
            context.fill(Path(rect), with: .color(Palette.lineStrong))
          }
        }
        PanelGrowThumb(
          share: share, diameter: 16, borderWidth: 3, borderColor: Palette.ink, shadowRadius: 3,
          reduceMotion: reduceMotion)
      }
      .frame(height: 16)
      HStack {
        Text(verbatim: PanelFigures.number(data.number(ruler.low), style: ruler.style))
        Spacer()
        Text(verbatim: PanelFigures.number(data.number(ruler.high), style: ruler.style))
      }
      .font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Palette.inkFaint)
    }
  }
}

/// A bar cut into zones, one line for each value, with the stops written under the bars.
struct PanelZonesView: View, Equatable {
  let zones: PanelZones
  @Environment(\.panelReadingsStore) private var readingsStore
  @Environment(\.panelReadingsHome) private var readingsHome
  @Environment(\.panelData) private var fallbackData
  @Environment(\.reducesMotion) private var reduceMotion
  private static let name: CGFloat = 64
  private static let value: CGFloat = 60
  nonisolated private static let widthCache = OSAllocatedUnfairLock(initialState: [String: CGFloat]())
  nonisolated private static let widthCacheCapacity = 512

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.zones == rhs.zones
  }

  var body: some View {
    let data = PanelDataAccess(store: readingsStore, home: readingsHome, fallback: fallbackData)
    let labels = zones.stops.map { PanelFigures.stop($0, style: zones.style) }
    let labelWidths = labels.map { Self.width(of: $0) }
    let stopPositions = zones.stops.map { position(of: $0) }
    VStack(spacing: 0) {
      ForEach(Array(zones.rows.enumerated()), id: \.offset) { _, row in
        line(row, data: data, stopPositions: stopPositions).padding(.vertical, 7)
      }
      HStack(spacing: 10) {
        Color.clear.frame(width: Self.name, height: 1)
        GeometryReader { scale in
          let shownStops = Self.shownStops(
            centers: stopPositions.map { scale.size.width * $0 },
            widths: labelWidths)
          ForEach(shownStops, id: \.self) { index in
            Text(verbatim: labels[index])
              .fixedSize()
              .position(x: scale.size.width * stopPositions[index], y: 7)
          }
        }
        .frame(height: 14)
        Color.clear.frame(width: Self.value, height: 1)
      }
      .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Palette.inkFaint)
    }
  }

  private func line(_ row: PanelZoneRow, data: PanelDataAccess, stopPositions: [Double]) -> some View {
    let value = data.number(row.value)
    let tone = tone(of: value)
    return HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 0) {
        Text(verbatim: row.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
        if let note = row.note { Text(verbatim: note).font(.system(size: 11)).foregroundStyle(Palette.inkFaint) }
      }
      .lineLimit(1)
      .frame(width: Self.name, alignment: .leading)
      ZStack {
        Canvas { context, size in
          for index in 0..<max(0, stopPositions.count - 1) {
            let x0 = size.width * stopPositions[index]
            let x1 = size.width * stopPositions[index + 1]
            context.fill(
              Path(CGRect(x: x0, y: 0, width: max(0, x1 - x0), height: size.height)), with: .color(fill(zone: index)))
          }
        }
        .clipShape(Capsule())
        PanelGrowThumb(
          share: value.map { position(of: $0) }, diameter: 13, borderWidth: 2.5, borderColor: tone, shadowRadius: 2,
          reduceMotion: reduceMotion)
      }
      .frame(height: 13)
      Text(verbatim: PanelFigures.number(value, style: zones.style))
        .font(.system(size: 12.5, weight: .semibold)).monospacedDigit().foregroundStyle(tone)
        .contentTransition(.numericText())
        .frame(width: Self.value, alignment: .trailing)
        .animation(reduceMotion ? nil : .default, value: value)
    }
  }

  private func position(of value: Double) -> Double {
    panelShare(value, from: zones.stops.first ?? 0, to: zones.stops.last ?? 1)
  }

  private static let stopFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)

  static func width(of label: String) -> CGFloat {
    if let hit = widthCache.withLock({ $0[label] }) {
      return hit
    }
    let measured = NSAttributedString(string: label, attributes: [.font: stopFont]).size().width
    widthCache.withLock { cache in
      if cache.count >= widthCacheCapacity {
        cache.removeAll(keepingCapacity: true)
      }
      cache[label] = measured
    }
    return measured
  }

  /// The stops whose labels can each be read: from the left, one too close to the last kept is left out, and
  /// the last stop is always kept, giving way to the ones before it.
  static func shownStops(centers: [CGFloat], widths: [CGFloat], gap: CGFloat = 6) -> [Int] {
    guard !centers.isEmpty else { return [] }
    func left(_ index: Int) -> CGFloat { centers[index] - widths[index] / 2 }
    func right(_ index: Int) -> CGFloat { centers[index] + widths[index] / 2 }
    var kept = [0]
    for index in centers.indices.dropFirst() where left(index) >= right(kept[kept.count - 1]) + gap {
      kept.append(index)
    }
    let last = centers.count - 1
    if kept.last != last {
      while kept.count > 1, let previous = kept.last, right(previous) + gap > left(last) { kept.removeLast() }
      kept.append(last)
    }
    return kept
  }

  /// The first zone is green, the last red, those between plain.
  private func fill(zone: Int) -> Color {
    if zone == 0 { return Palette.fall.opacity(0.14) }
    if zone == zones.stops.count - 2 { return Palette.rise.opacity(0.14) }
    return Palette.fill
  }

  private func tone(of value: Double?) -> Color {
    guard let value, let first = zones.stops.dropFirst().first, let last = zones.stops.dropLast().last else {
      return Palette.ink
    }
    if value < first { return Palette.fall }
    if value >= last { return Palette.rise }
    return Palette.ink
  }
}
