import LociModel
import SwiftUI

/// In the top bar of an episode in another language. Before there is a translation it is a translate button; while
/// translating or paused it rings with progress and opens a card with pause, resume and cancel; once translated it is
/// a menu of the original, both, and the translation.
struct EpisodeLanguageControl: View {
  let language: EpisodeState.Language
  @Binding var mode: SubtitleMode
  let translate: () -> Void
  var pauseTranslation: () -> Void = {}
  var resumeTranslation: () -> Void = {}
  var cancelTranslation: () -> Void = {}
  @Environment(\.openPlace) private var openPlace
  @Environment(\.reducesMotion) private var reduceMotion
  @State private var popoverOpen = false
  @State private var options: Feed<ModelOptions>?

  private var translated: Bool { language == .translated }

  var body: some View {
    Group {
      if translated {
        modes
      } else {
        Button(action: handleTap) { BarFace { face } }
          .buttonStyle(PressStyle())
          .changesData()
          .help(Text(help))
          .accessibilityLabel(Text(help))
          .popover(isPresented: $popoverOpen, arrowEdge: .bottom) { progressPopover }
      }
    }
    .onChange(of: inFlight) { _, active in
      if !active { popoverOpen = false }
    }
    .subscribing(AvailableModels(), into: $options)
  }

  /// Once translated: the original, both, or the translation, from one button that shows which.
  private var modes: some View {
    Menu {
      Picker(selection: $mode) {
        ForEach(SubtitleMode.allCases, id: \.self) { choice in Text(choice.name).tag(choice) }
      } label: {
        EmptyView()
      }
      .pickerStyle(.inline)
    } label: {
      BarFace(on: mode != .original) { Image(systemName: Symbols.translate) }
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .help(Text(mode.name))
    .accessibilityLabel(Text(.loci("episode.language")))
    .accessibilityValue(Text(mode.name))
  }

  private var face: some View {
    ZStack {
      if let progress = activeProgress {
        Circle().stroke(Palette.line, lineWidth: 2)
        Circle()
          .trim(from: 0, to: max(progress.value, 0.04))
          .stroke(
            isPaused ? Palette.inkMuted : Palette.Active.fill,
            style: StrokeStyle(lineWidth: 2, lineCap: .round)
          )
          .rotationEffect(.degrees(-90))
          .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: progress)
      }
      Image(systemName: symbol)
        .font(.system(size: isPaused ? 11 : 14, weight: .medium))
        .foregroundStyle(isTranslating ? Palette.Active.text : Palette.inkMuted)
        .contentTransition(.symbolEffect(.replace))
    }
    .padding(3)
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
    if failed { return Symbols.attention }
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
