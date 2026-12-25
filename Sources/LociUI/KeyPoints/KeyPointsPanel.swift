import LociModel
import SwiftUI

/// The key points page of the panel beside a video, a podcast or an article: a button to pick them until
/// they are, or to configure the model services when nothing can pick them, a live progress bar with pause,
/// resume and cancel controls while picking is under way or paused, then the list with what they were picked
/// with.
struct KeyPointsPanel: View {
  @Environment(\.host) private var host
  @Environment(\.locale) private var locale
  @Environment(\.openPlace) private var openPlace
  let item: EntityID
  /// The video or audio item whose pictures the rows show; `nil` for an article.
  let media: Item?
  let page: KeyPointsPage?
  /// The key point playing, or the passage in view, with how far through it is.
  let current: (index: Int, progress: Double?)?
  let frames: KeyPointFrames?
  let open: (KeyPoint) -> Void
  @State private var choice: KeyPointChoice?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if let page, page.keyPoints != nil || page.picking != nil {
        KeyPointChoiceBar(choice: chosen, model: model(page), picking: page.picking?.isRunning == true) {
          pick(choice ?? page.choice)
        }
        .changesData()
        if let picking = page.picking, picking.isRunning || picking.isPaused {
          KeyPointProgressCard(
            picking: picking,
            locale: locale,
            pause: pause,
            resume: resume,
            cancel: cancel
          )
          .changesData()
        }
        if page.picking?.isRunning != true, let points = page.keyPoints?.points {
          summary(points)
        }
        list(page)
      } else if let page {
        empty(page)
      }
    }
    .padding(.horizontal, Spacing.m)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }

  private var isVideo: Bool {
    if case .video = media?.kind { true } else { false }
  }

  /// What the face of the model menu shows: the model chosen here, else what picking would use.
  private func model(_ page: KeyPointsPage) -> ModelChoice? {
    choice?.model ?? page.model
  }

  private var chosen: Binding<KeyPointChoice> {
    Binding {
      choice ?? page?.keyPoints?.choice ?? page?.choice ?? .standard
    } set: {
      choice = $0
    }
  }

  private func pick(_ choice: KeyPointChoice) {
    Task { _ = try? await host.run(PickKeyPoints(item: item, choice: choice)) }
  }

  private func pause() {
    Task { _ = try? await host.run(PauseKeyPoints(item: item)) }
  }

  private func resume() {
    Task { _ = try? await host.run(ResumeKeyPoints(item: item)) }
  }

  private func cancel() {
    Task { _ = try? await host.run(CancelKeyPoints(item: item)) }
  }

  private func summary(_ points: [KeyPoint]) -> some View {
    HStack(spacing: 6) {
      Image(systemName: Symbols.keyPoints).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.inkMuted)
      Text(verbatim: KeyPointWords.summary(points, in: locale))
    }
    .font(.system(size: 12).monospacedDigit())
    .foregroundStyle(Palette.inkMuted)
  }

  @ViewBuilder private func list(_ page: KeyPointsPage) -> some View {
    if page.picking?.isRunning == true {
      VStack(spacing: 2) {
        ForEach(0..<(page.keyPoints?.choice ?? chosen.wrappedValue).count.range.lowerBound, id: \.self) { _ in
          KeyPointPlaceholder(video: isVideo)
        }
      }
      .transition(.opacity)
    } else {
      if case .failed(let reason) = page.picking {
        Text(verbatim: reason)
          .font(.system(size: 12))
          .foregroundStyle(Palette.inkMuted)
          .lineLimit(3)
          .padding(.horizontal, Spacing.xs)
      }
      if let points = page.keyPoints?.points, !points.isEmpty {
        ScrollView {
          LazyVStack(spacing: 2) {
            ForEach(Array(points.enumerated()), id: \.offset) { index, point in
              KeyPointRow(
                media: media, point: point, number: index + 1,
                progress: current?.index == index ? (current?.progress ?? 0) : nil, frames: frames
              ) { open(point) }
              .rising(after: Double(index) * 0.06)
            }
          }
          .padding(.bottom, Spacing.l)
        }
        .scrollIndicators(.never)
      }
    }
  }

  private func empty(_ page: KeyPointsPage) -> some View {
    VStack(spacing: 18) {
      if page.model == nil {
        Image(systemName: Symbols.models)
          .font(.system(size: 28, weight: .regular))
          .foregroundStyle(Palette.inkMuted)
          .frame(width: 64, height: 64)
          .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.fill))
          .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(
              Palette.lineStrong, lineWidth: Size.hairline))
        Button {
          openPlace(.settings(.models))
        } label: {
          Label {
            Text(.loci("keypoints.configureModels"))
          } icon: {
            Image(systemName: Symbols.models)
          }
        }
        .buttonStyle(AmberButtonStyle())
      } else {
        Image(systemName: Symbols.keyPoints)
          .font(.system(size: 28, weight: .regular))
          .foregroundStyle(Palette.inkFaint)
          .frame(width: 64, height: 64)
          .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.fill))
          .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(
              Palette.lineStrong, lineWidth: Size.hairline))
        Button {
          pick(page.choice)
        } label: {
          Text(.loci("keypoints.pick"))
        }
        .buttonStyle(AmberButtonStyle())
        .changesData()
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

/// Live picking status, progress bar and inline pause, resume and cancel controls.
private struct KeyPointProgressCard: View {
  let picking: KeyPointPicking
  let locale: Locale
  let pause: () -> Void
  let resume: () -> Void
  let cancel: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      HStack(spacing: Spacing.xs) {
        Image(systemName: picking.isPaused ? Symbols.pause : Symbols.keyPoints)
          .font(.system(size: 11.5, weight: .semibold))
          .foregroundStyle(picking.isPaused ? Palette.inkMuted : Palette.Active.fill)
        Text(verbatim: KeyPointWords.status(picking, in: locale) ?? "")
          .font(.system(size: 12.5, weight: .medium).monospacedDigit())
          .foregroundStyle(Palette.ink)
          .lineLimit(1)
        Spacer(minLength: 4)
        controls
      }
      progressBar
      if picking.isPaused {
        Text(.loci("keypoints.pausedHint"))
          .font(.system(size: 11.5))
          .foregroundStyle(Palette.inkMuted)
      }
    }
    .padding(.horizontal, Spacing.s)
    .padding(.vertical, 10)
    .background(RoundedRectangle(cornerRadius: Radius.group, style: .continuous).fill(Palette.surface))
    .overlay(
      RoundedRectangle(cornerRadius: Radius.group, style: .continuous)
        .strokeBorder(Palette.lineStrong, lineWidth: Size.hairline)
    )
  }

  @ViewBuilder private var controls: some View {
    HStack(spacing: Spacing.xxs) {
      if picking.isPaused {
        Button(action: resume) {
          HStack(spacing: 4) {
            Image(systemName: Symbols.play).font(.system(size: 9.5, weight: .bold))
            Text(.loci("keypoints.resume")).font(.system(size: 11.5, weight: .semibold))
          }
          .foregroundStyle(Palette.Primary.label)
          .padding(.horizontal, 9)
          .frame(height: 24)
          .background(Capsule().fill(Palette.Primary.fill))
          .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .help(Text(.loci("keypoints.resume")))
      } else {
        ProgressIconButton(symbol: Symbols.pause, label: .loci("keypoints.pause"), action: pause)
      }
      ProgressIconButton(symbol: Symbols.cancel, label: .loci("keypoints.cancel"), action: cancel)
    }
  }

  private var progressBar: some View {
    Group {
      if let fraction = picking.progress?.value {
        GeometryReader { frame in
          Capsule()
            .fill(Palette.fillStrong)
            .overlay(alignment: .leading) {
              Capsule()
                .fill(picking.isPaused ? Palette.inkMuted.opacity(0.65) : Palette.Active.fill)
                .frame(width: max(frame.size.width * fraction, fraction > 0 ? 4 : 0))
            }
        }
      } else if picking.isRunning {
        Shimmer().clipShape(Capsule())
      } else {
        Capsule().fill(Palette.fillStrong)
      }
    }
    .frame(height: Size.meterHeight)
  }
}

private struct ProgressIconButton: View {
  let symbol: String
  let label: LocalizedStringResource
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundStyle(hovering ? Palette.ink : Palette.inkMuted)
        .frame(width: 24, height: 24)
        .background(Circle().fill(hovering ? Palette.fillStrong : Palette.fill))
        .contentShape(Circle())
    }
    .buttonStyle(PressStyle())
    .onHover { hovering = $0 }
    .help(Text(label))
    .accessibilityLabel(Text(label))
  }
}

extension View {
  /// Rises into place as it fades in, `delay` seconds after it appears.
  fileprivate func rising(after delay: Double) -> some View {
    modifier(Rising(delay: delay))
  }
}

private struct Rising: ViewModifier {
  let delay: Double
  @Environment(\.reducesMotion) private var reduceMotion
  @State private var shown = false

  func body(content: Content) -> some View {
    let visible = reduceMotion || shown
    content
      .opacity(visible ? 1 : 0)
      .offset(y: visible ? 0 : Motion.riseDistance)
      .onAppear {
        guard !reduceMotion else { return }
        withAnimation(Motion.rise.delay(delay)) { shown = true }
      }
  }
}

/// A key point's row while it is still being picked: its shapes, shimmering.
private struct KeyPointPlaceholder: View {
  let video: Bool

  var body: some View {
    HStack(alignment: .top, spacing: Spacing.s) {
      if video {
        Shimmer().frame(width: 104, height: 58.5)
      } else {
        Shimmer().frame(width: 18, height: 14)
      }
      VStack(alignment: .leading, spacing: 7) {
        Shimmer().frame(height: 13).frame(maxWidth: 170, alignment: .leading)
        Shimmer().frame(height: 11).frame(maxWidth: 220, alignment: .leading)
        Shimmer().frame(width: 90, height: 10)
      }
      .padding(.top, 2)
      Spacer(minLength: 0)
    }
    .padding(Spacing.xs)
    .accessibilityHidden(true)
  }
}
