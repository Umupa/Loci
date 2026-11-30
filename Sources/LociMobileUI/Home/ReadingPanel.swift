import LociGlance
import LociModel
import SwiftUI

/// The app's own 「接着读」: what was read partway, with its cover, how much is left and how far along it is.
/// Tapping one picks it up where it was left.
struct ReadingPanel: View {
  @Environment(MobileShell.self) private var shell
  let items: [ReadingNow]

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(.mobile("panel.reading")).font(Typeface.panelTitle).foregroundStyle(Ink.ink)
        .frame(minHeight: 32)
      ForEach(items, id: \.item.id) { reading in
        Button {
          Opening(reading.item).map(shell.open)
        } label: {
          ReadingLine(reading: reading).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .pointerHighlight()
      }
    }
    .padding(.horizontal, 16)
    .padding(.top, 16)
    .padding(.bottom, 18)
    .frame(maxWidth: .infinity, alignment: .leading)
    .cardFace()
  }
}

private struct ReadingLine: View {
  @Environment(\.locale) private var locale
  let reading: ReadingNow

  var body: some View {
    HStack(spacing: 14) {
      ItemFace(item: reading.item)
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: reading.item.title).font(.system(size: 15, weight: .medium)).foregroundStyle(Ink.ink)
          .lineLimit(2)
        if let minutes = reading.minutesLeft {
          Text(.mobile("reading.left \(Self.duration(minutes: minutes, locale: locale))"))
            .font(.system(size: 13)).foregroundStyle(Ink.inkFaint)
        }
        ProgressLine(fraction: reading.progress).padding(.top, 4)
      }
    }
    .accessibilityElement(children: .combine)
  }

  /// `21 分钟`, `1 小时 5 分钟`, as the locale writes them.
  static func duration(minutes: Int, locale: Locale) -> String {
    Duration.seconds(minutes * 60).formatted(
      .units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale))
  }
}

/// A thin amber bar on a soft track: how far along something is, from 0 to 1.
struct ProgressLine: View {
  let fraction: Double

  var body: some View {
    Capsule().fill(Ink.fillStrong)
      .frame(height: 3)
      .overlay(alignment: .leading) {
        GeometryReader { proxy in
          Capsule().fill(Ink.accent).frame(width: proxy.size.width * min(max(fraction, 0), 1))
        }
      }
  }
}
