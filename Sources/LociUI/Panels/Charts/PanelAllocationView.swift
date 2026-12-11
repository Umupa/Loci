import LociModel
import SwiftUI

/// What is held against what was meant: a thick ring of the shares held, a thin ring of the targets around
/// it, and a line for each with the drifted ones in amber.
struct PanelAllocationView: View, Equatable {
  let allocation: PanelAllocation
  @Environment(\.panelReadingsStore) private var readingsStore
  @Environment(\.panelReadingsHome) private var readingsHome
  @Environment(\.panelData) private var fallbackData
  @Environment(\.reducesMotion) private var reduceMotion
  private static let tones = [Palette.ink, Palette.inkMuted, Palette.accent, Palette.inkFaint]

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.allocation == rhs.allocation
  }

  var body: some View {
    let data = PanelDataAccess(store: readingsStore, home: readingsHome, fallback: fallbackData)
    let slices = allocation.slices.map { (slice: $0, actual: data.number($0.actual), target: data.number($0.target)) }
    HStack(spacing: Spacing.m) {
      ZStack {
        PanelGrowRing(
          shares: slices.map { $0.actual ?? 0 }, lineWidth: 12, inset: 6, colors: Self.tones,
          reduceMotion: reduceMotion)
        PanelGrowRing(
          shares: slices.map { $0.target ?? 0 }, lineWidth: 2.5, inset: 0, colors: Self.tones,
          reduceMotion: reduceMotion)
        VStack(spacing: 1) {
          if let total = data.number(allocation.total) {
            Text(verbatim: PanelFigures.number(total, style: allocation.style, defaultDigits: 1))
              .font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
          }
          if let change = data.number(allocation.change) {
            Text(verbatim: PanelFigures.change(change)).font(.system(size: 11)).foregroundStyle(
              PanelFigures.tone(change))
          }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(Spacing.m)
      }
      .frame(width: 112, height: 112)
      VStack(alignment: .leading, spacing: 7) {
        ForEach(Array(slices.enumerated()), id: \.offset) { index, entry in
          legend(entry.slice, actual: entry.actual, target: entry.target, tone: Self.tones[index % Self.tones.count])
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.bottom, Spacing.xxs)
  }

  private func legend(_ slice: PanelSlice, actual: Double?, target: Double?, tone: Color) -> some View {
    let drifted = actual.map { allocation.drifted(actual: $0, target: target) } ?? false
    return HStack(spacing: Spacing.xs) {
      RoundedRectangle(cornerRadius: 3).fill(tone).frame(width: 8, height: 8)
      Text(verbatim: slice.name).foregroundStyle(Palette.ink).lineLimit(1)
      Spacer(minLength: Spacing.xxs)
      Text(verbatim: PanelFigures.number(actual, style: PanelStyle(format: .percent), defaultDigits: 0))
        .fontWeight(.semibold)
        .foregroundStyle(drifted ? Palette.accentInk : Palette.ink)
      if drifted, let target {
        Text(verbatim: PanelFigures.plain(target * 100, digits: 0)).foregroundStyle(Palette.inkFaint)
      }
    }
    .font(.system(size: 12.5))
    .monospacedDigit()
  }
}
