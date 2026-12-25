import LociModel
import SwiftUI

/// One quiet line over the marks saying where the key points stand: how many and how long once picked, how far
/// picking has got with pause and cancel, why it failed, or setting up a model service when there is none. Picking
/// again with another model or count is in the menu at its end.
struct KeyPointsLine: View {
  @Environment(\.host) private var host
  @Environment(\.locale) private var locale
  @Environment(\.openPlace) private var openPlace
  let item: EntityID
  let page: KeyPointsPage

  var body: some View {
    HStack(spacing: 6) {
      if page.model == nil {
        configure
      } else if let picking = page.picking, picking.isRunning || picking.isPaused {
        progress(picking)
      } else if case .failed(let reason) = page.picking {
        failed(reason)
      } else if let points = page.keyPoints?.points {
        Image(systemName: Symbols.keyPoints).foregroundStyle(Palette.Marked.text)
        Text(verbatim: KeyPointWords.summary(points, in: locale)).foregroundStyle(Palette.inkMuted)
      } else {
        LineButton(symbol: Symbols.keyPoints, title: .loci("keypoints.pick")) {
          run(PickKeyPoints(item: item, choice: page.choice))
        }
      }
      Spacer(minLength: 4)
      if page.model != nil, page.picking?.isRunning != true, page.picking?.isPaused != true {
        KeyPointMenu(item: item, page: page)
      }
    }
    .font(.system(size: 12).monospacedDigit())
    .lineLimit(1)
    .frame(height: 24)
    .padding(.leading, 6)
    .changesData()
  }

  private var configure: some View {
    LineButton(symbol: Symbols.models, title: .loci("keypoints.configureModels")) { openPlace(.settings(.models)) }
  }

  private func progress(_ picking: KeyPointPicking) -> some View {
    HStack(spacing: 8) {
      Text(verbatim: KeyPointWords.status(picking, in: locale) ?? "")
        .foregroundStyle(picking.isPaused ? Palette.inkMuted : Palette.Active.text)
        .layoutPriority(1)
      Group {
        if let fraction = picking.progress?.value {
          GeometryReader { frame in Meter(share: fraction, width: frame.size.width) }
        } else {
          Shimmer().clipShape(Capsule())
        }
      }
      .frame(height: Size.meterHeight)
      .frame(maxWidth: 90)
      if picking.isPaused {
        LineIcon(symbol: Symbols.play, title: .loci("keypoints.resume")) { run(ResumeKeyPoints(item: item)) }
      } else {
        LineIcon(symbol: Symbols.pause, title: .loci("keypoints.pause")) { run(PauseKeyPoints(item: item)) }
      }
      LineIcon(symbol: Symbols.cancel, title: .loci("keypoints.cancel")) { run(CancelKeyPoints(item: item)) }
    }
  }

  private func failed(_ reason: String) -> some View {
    HStack(spacing: 6) {
      Image(systemName: Symbols.problem).foregroundStyle(Palette.inkFaint)
      Text(verbatim: reason).foregroundStyle(Palette.inkMuted).truncationMode(.tail)
        .help(Text(verbatim: reason))
      LineButton(symbol: nil, title: .loci("keypoints.pickAgain")) {
        run(PickKeyPoints(item: item, choice: page.choice))
      }
    }
  }

  private func run<C: Command>(_ command: C) {
    Task { _ = try? await host.run(command) }
  }
}

/// Words in the key points line that do something: muted, inked under the pointer.
private struct LineButton: View {
  let symbol: String?
  let title: LocalizedStringResource
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 5) {
        if let symbol { Image(systemName: symbol) }
        Text(title)
      }
      .foregroundStyle(hovering ? Palette.ink : Palette.inkMuted)
      .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
    .onHover { hovering = $0 }
  }
}

/// A small round control in the key points line.
private struct LineIcon: View {
  let symbol: String
  let title: LocalizedStringResource
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 9, weight: .bold))
        .foregroundStyle(hovering ? Palette.ink : Palette.inkMuted)
        .frame(width: 20, height: 20)
        .background(Circle().fill(hovering ? Palette.fillStrong : Palette.fill))
        .contentShape(Circle())
    }
    .buttonStyle(PressStyle())
    .onHover { hovering = $0 }
    .help(Text(title))
    .accessibilityLabel(Text(title))
  }
}
