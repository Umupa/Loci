import LociModel
import SwiftUI

/// Beside the play button of an episode in another language. Before there is a translation it is a round
/// translate button; while translating or paused it opens a compact progress card with pause, resume and
/// cancel controls; once translated it shows only the clean three-segment language switch.
struct EpisodeLanguageControl: View {
  let language: EpisodeState.Language
  @Binding var mode: SubtitleMode
  let translate: () -> Void
  var pauseTranslation: () -> Void = {}
  var resumeTranslation: () -> Void = {}
  var cancelTranslation: () -> Void = {}
  @Environment(\.openPlace) private var openPlace
  @Environment(\.reducesMotion) private var reduceMotion
  @State private var hovering = false
  @State private var popoverOpen = false
  @State private var options: Feed<ModelOptions>?

  private var translated: Bool { language == .translated }

  var body: some View {
    HStack(spacing: 2) {
      if !translated {
        Button(action: handleTap) { face }
          .buttonStyle(PressStyle())
          .changesData()
          .onHover { hovering = $0 }
          .help(Text(help))
          .accessibilityLabel(Text(help))
          .popover(isPresented: $popoverOpen, arrowEdge: .bottom) { progressPopover }
      } else {
        ForEach(SubtitleMode.allCases, id: \.self) { choice in
          ModeSegment(title: choice.name, chosen: mode == choice) { mode = choice }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
      }
    }
    .padding(.horizontal, translated ? 3 : 0)
    .frame(height: Size.episodePlay)
    .background(Capsule().fill(Palette.fillStrong))
    .clipShape(Capsule())
    .animation(reduceMotion ? nil : Motion.standard, value: translated)
    .onChange(of: inFlight) { _, active in
      if !active { popoverOpen = false }
    }
    .subscribing(AvailableModels(), into: $options)
  }

  private var face: some View {
    ZStack {
      if let progress = activeProgress {
        Circle().stroke(Palette.line, lineWidth: 2)
        Circle()
          .trim(from: 0, to: max(progress.value, 0.04))
          .stroke(
            isPaused ? Palette.inkMuted : Palette.accent,
            style: StrokeStyle(lineWidth: 2, lineCap: .round)
          )
          .rotationEffect(.degrees(-90))
          .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: progress)
      }
      Image(systemName: symbol)
        .font(.system(size: isPaused ? 11 : 14, weight: .medium))
        .foregroundStyle(
          isTranslating ? Palette.accentInk : hovering ? Palette.ink : Palette.inkMuted
        )
        .contentTransition(.symbolEffect(.replace))
    }
    .padding(2)
    .frame(width: Size.episodePlay, height: Size.episodePlay)
    .background(Circle().fill(hovering ? Palette.fillStrong : .clear))
    .contentShape(Circle())
  }

  private var progressPopover: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      HStack(spacing: Spacing.xs) {
        Text(statusLine)
          .font(.system(size: 12.5, weight: .medium))
          .monospacedDigit()
          .foregroundStyle(Palette.ink)
        Spacer(minLength: Spacing.s)
      }
      GeometryReader { frame in
        Meter(share: activeProgress?.value ?? 0, width: frame.size.width)
      }
      .frame(height: Size.meterHeight)
      HStack(spacing: Spacing.xs) {
        if isPaused {
          Button {
            resumeTranslation()
            popoverOpen = false
          } label: {
            Label {
              Text(.loci("job.resume"))
            } icon: {
              Image(systemName: Symbols.play)
            }
            .font(.system(size: 12, weight: .semibold))
          }
          .buttonStyle(AmberButtonStyle())
          .changesData()
        } else {
          Button {
            pauseTranslation()
          } label: {
            Label {
              Text(.loci("job.pause"))
            } icon: {
              Image(systemName: Symbols.pause)
            }
            .font(.system(size: 12, weight: .medium))
          }
          .buttonStyle(QuietButtonStyle())
          .changesData()
        }
        Spacer(minLength: 0)
        Button {
          cancelTranslation()
          popoverOpen = false
        } label: {
          Text(.loci("dialog.cancel")).font(.system(size: 12, weight: .medium))
        }
        .buttonStyle(QuietButtonStyle())
        .changesData()
      }
    }
    .padding(Spacing.s)
    .frame(width: 240)
  }

  private var statusLine: String {
    let percent = Int(((activeProgress?.value ?? 0) * 100).rounded())
    if isPaused {
      if let step = activeStep, step.total > 0 {
        let label = String(localized: .loci("translation.pausedSteps \(step.done) \(step.total)"))
        return "\(label) · \(percent)%"
      }
      return "\(String(localized: .loci("job.paused"))) · \(percent)%"
    }
    if let step = activeStep, step.total > 0 {
      let label = String(localized: .loci("translation.translatedSteps \(step.done) \(step.total)"))
      return "\(label) · \(percent)%"
    }
    if activeProgress != nil {
      return "\(String(localized: .loci("article.translating"))) · \(percent)%"
    }
    return String(localized: .loci("article.translating"))
  }

  private func handleTap() {
    if inFlight {
      popoverOpen.toggle()
      return
    }
    guard configured else {
      openPlace(.settings(.models))
      return
    }
    mode = .both
    translate()
  }

  private var symbol: String {
    if failed { return Symbols.retry }
    if isPaused { return Symbols.pause }
    return Symbols.translate
  }

  private var isTranslating: Bool {
    if case .translating = language { true } else { false }
  }

  private var isPaused: Bool {
    if case .paused = language { true } else { false }
  }

  private var inFlight: Bool { isTranslating || isPaused }

  private var activeProgress: Fraction? {
    switch language {
    case .translating(let share, _): share ?? Fraction(0)
    case .paused(let share, _): share ?? Fraction(0)
    default: nil
    }
  }

  private var activeStep: Job.WorkStep? {
    switch language {
    case .translating(_, let step), .paused(_, let step): step
    default: nil
    }
  }

  private var failed: Bool {
    if case .failed = language { true } else { false }
  }

  private var configured: Bool {
    guard let options = options?.value else { return true }
    return options.model(preferring: nil, for: .translation) != nil
  }

  private var help: LocalizedStringResource {
    switch language {
    case .translating: .loci("article.translating")
    case .paused: .loci("job.paused")
    case .failed(let reason): .loci("article.translationFailed \(reason)")
    case .translated: .loci("article.languages")
    case .offer, .none: configured ? .loci("article.translate") : .loci("keypoints.configureModels")
    }
  }
}

/// One of the original, both and the translation; the chosen one is a raised chip.
private struct ModeSegment: View {
  let title: LocalizedStringResource
  let chosen: Bool
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 12.5, weight: chosen ? .semibold : .medium))
        .foregroundStyle(chosen || hovering ? Palette.ink : Palette.inkMuted)
        .padding(.horizontal, 11)
        .frame(height: Size.episodePlay - 6)
        .background {
          if chosen {
            Capsule().fill(Palette.floating).shadow(color: .black.opacity(0.12), radius: 2, y: 1)
          }
        }
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .animation(Motion.quick, value: chosen)
  }
}
