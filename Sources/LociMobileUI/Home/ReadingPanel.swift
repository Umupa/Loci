import LociGlance
import LociModel
import SwiftUI

/// The app's own 「接着读」: what was read partway, with its cover, how much is left and how far along it is.
struct ReadingPanel: View {
  let items: [ReadingNow]

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(.mobile("panel.reading")).font(Typeface.panelTitle).foregroundStyle(Ink.ink)
        .frame(minHeight: 32)
      ForEach(items, id: \.item.id) { reading in
        ReadingLine(reading: reading)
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
  @State private var cover: Feed<Data?>?

  var body: some View {
    HStack(spacing: 14) {
      face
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
    .subscribing(ItemCover(item: reading.item.id), into: $cover)
  }

  /// `21 分钟`, `1 小时 5 分钟`, as the locale writes them.
  static func duration(minutes: Int, locale: Locale) -> String {
    Duration.seconds(minutes * 60).formatted(
      .units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale))
  }

  /// Every cover takes the same room, so the titles and bars beside them line up.
  @ViewBuilder private var face: some View {
    let size = CGSize(width: 52, height: 62)
    let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
    Group {
      if let data = cover?.value ?? nil, let image = Picture.image(data) {
        image.resizable().scaledToFill()
      } else {
        Rectangle().fill(Ink.nest).overlay {
          Text(verbatim: reading.item.title.first.map(String.init) ?? "")
            .font(.system(size: 20, weight: .semibold, design: .serif)).foregroundStyle(Ink.inkMuted)
        }
      }
    }
    .frame(width: size.width, height: size.height)
    .clipShape(shape)
    .overlay(shape.strokeBorder(Ink.line, lineWidth: Metrics.hairline))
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
