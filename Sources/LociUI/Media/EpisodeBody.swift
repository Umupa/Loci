import LociModel
import SwiftUI

/// The rule under an episode's head. While speech is recognized it is the measure of how far: amber runs
/// from the left and the stage label with share and an optional pause button stand at its right end.
struct RecognitionRule: View {
  let progress: Fraction?
  var pause: (() -> Void)? = nil
  @Environment(\.reducesMotion) private var reduceMotion

  var body: some View {
    Rectangle()
      .fill(Palette.line)
      .frame(height: Size.hairline)
      .overlay(alignment: .leading) {
        if let progress {
          GeometryReader { frame in
            Capsule()
              .fill(Palette.Active.fill)
              .frame(width: frame.size.width * progress.value, height: 1.5)
              .shadow(color: Palette.Active.fill.opacity(0.6), radius: 3)
              .animation(reduceMotion ? nil : .easeOut(duration: 0.6), value: progress)
          }
          .frame(height: 1.5)
        }
      }
      .overlay(alignment: .bottomTrailing) {
        if let progress {
          HStack(spacing: 6) {
            Text(
              joining: Text(.loci("job.recognizing")),
              Text(verbatim: " · \(Int((progress.value * 100).rounded()))%")
            )
            .font(.system(size: 11.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(Palette.Active.text)
            .contentTransition(.numericText())
            if let pause {
              Button(action: pause) {
                Image(systemName: Symbols.pause)
                  .font(.system(size: 9, weight: .semibold))
                  .foregroundStyle(Palette.inkMuted)
                  .frame(width: 18, height: 18)
                  .background(Circle().fill(Palette.fillStrong))
                  .contentShape(Circle())
              }
              .buttonStyle(PressStyle())
              .changesData()
              .help(Text(.loci("job.pause")))
              .accessibilityLabel(Text(.loci("job.pause")))
            }
          }
          .padding(.bottom, 5)
          .transition(.opacity)
        }
      }
  }
}

/// Where the transcript of an episode with none goes: a few faint paragraphs, and floating over them the
/// button that recognizes its speech, with the language it is told is spoken.
struct RecognitionOffer: View {
  let recognize: (String?) -> Void
  /// `nil` lets recognition tell.
  @State private var language: String?
  @Environment(\.reducesMotion) private var reduceMotion
  @State private var shown = false

  /// Told the language of an item that says it is spoken in one recognition knows.
  init(spokenIn spoken: String?, recognize: @escaping (String?) -> Void) {
    self.recognize = recognize
    let primary = spoken.map { String($0.prefix { $0 != "-" }) }
    _language = State(initialValue: primary.flatMap { Languages.spoken.contains($0) ? $0 : nil })
  }

  var body: some View {
    ghost
      .overlay(alignment: .top) {
        capsule
          .padding(.top, 92)
          .opacity(shown ? 1 : 0)
          .offset(y: shown ? 0 : 6)
          .scaleEffect(shown ? 1 : 0.96)
      }
      .onAppear {
        withAnimation(reduceMotion ? nil : Motion.rise.delay(0.1)) { shown = true }
      }
  }

  private var ghost: some View {
    VStack(alignment: .leading, spacing: 26) {
      ForEach([3, 2, 3, 2], id: \.self) { lines in
        VStack(alignment: .leading, spacing: 10) {
          Capsule().fill(Palette.fillStrong).frame(width: 90, height: 10).padding(.bottom, 4)
          ForEach(0..<lines, id: \.self) { line in
            Capsule().fill(Palette.fill).frame(height: 11)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.trailing, line == lines - 1 ? 220 - CGFloat(lines) * 30 : 0)
          }
        }
      }
    }
    .frame(height: 300, alignment: .top)
    .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
    .accessibilityHidden(true)
  }

  private var capsule: some View {
    HStack(spacing: 0) {
      Button(action: { recognize(language) }) {
        HStack(spacing: 8) {
          Image(systemName: Symbols.recognizing).font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Palette.ink)
          Text(.loci("episode.recognize")).font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(Palette.ink)
        }
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .frame(height: 40)
        .contentShape(Rectangle())
      }
      .buttonStyle(PressStyle())
      .changesData()
      Rectangle().fill(Palette.lineStrong).frame(width: Size.hairline, height: 18)
      Menu {
        Picker(selection: $language) {
          Text(.loci("import.detectLanguage")).tag(String?.none)
          ForEach(Languages.spoken, id: \.self) { tag in
            Text(verbatim: Languages.name(of: tag)).tag(String?.some(tag))
          }
        } label: {
          EmptyView()
        }
        .pickerStyle(.inline)
      } label: {
        HStack(spacing: 5) {
          Text(language.map { Languages.name(of: $0) } ?? String(localized: .loci("import.detectLanguage")))
          Image(systemName: Symbols.unfold).font(.system(size: 8, weight: .bold))
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Palette.inkMuted)
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .frame(height: 40)
        .contentShape(Rectangle())
      }
      .menuStyle(.button)
      .buttonStyle(.plain)
      .menuIndicator(.hidden)
      .fixedSize()
    }
    .background(
      Capsule(style: .circular).fill(Palette.floating)
        .shadow(color: Palette.warmShadow.opacity(0.16), radius: 15, y: 10)
    )
    .overlay(Capsule(style: .circular).strokeBorder(Palette.lineStrong, lineWidth: Size.hairline))
  }
}

/// Where the transcript goes, when the work on it stopped: what happened in a few words and the button that
/// sets it going again.
struct EpisodeTrouble: View {
  let fix: JobLine.Fix
  let problem: JobLine.Problem?
  let act: (JobLine.Fix) -> Void

  var body: some View {
    HStack(spacing: Spacing.s) {
      Image(systemName: "exclamationmark.circle")
        .font(.system(size: 16, weight: .medium))
        .foregroundStyle(Palette.failure)
      words
        .font(Typography.body)
        .foregroundStyle(Palette.ink)
        .lineLimit(2)
        .help(problem.map { Text(verbatim: $0.reason) } ?? Text(verbatim: ""))
      Spacer(minLength: Spacing.s)
      if case .downloadModel(let model) = fix {
        Text(verbatim: model.sizeText).font(Typography.figures).foregroundStyle(Palette.inkMuted)
      }
      Button(action: { act(fix) }) { button }
        .buttonStyle(AmberButtonStyle())
        .changesData(fix.changesData)
        .fixedSize()
    }
    .padding(.vertical, 12)
    .padding(.leading, 16)
    .padding(.trailing, 12)
    .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.fill))
    .overlay(
      RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        .strokeBorder(Palette.line, lineWidth: Size.hairline))
  }

  @ViewBuilder private var button: some View {
    if case .downloadModel = fix { Text(.loci("job.downloadModel")) } else { fix.label }
  }

  private var words: Text {
    if let why = fix.why(problem) { return why }
    switch fix {
    case .downloadModel: return Text(.loci("episode.needsSpeechModel"))
    case .downloadComponent(let component): return Text(.loci("episode.needsComponent \(component.name)"))
    case .configureModels: return Text(.loci("episode.needsModelService"))
    case .resume: return Text(.loci("job.paused"))
    case .signIn, .update, .chooseBrowserLogin, .openSource, .retry: return Text(.loci("job.failedRecognize"))
    }
  }
}

/// Faint bars after the last paragraph while more is being recognized, a sheen passing over them.
struct GrowingLines: View {
  @Environment(\.reducesMotion) private var reduceMotion

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      Capsule().fill(Palette.fillStrong).frame(height: 10).frame(maxWidth: .infinity).padding(.trailing, 40)
      Capsule().fill(Palette.fill).frame(width: 220, height: 10)
    }
    .phaseAnimator(reduceMotion ? [1.0] : [1.0, 0.45]) { lines, opacity in
      lines.opacity(opacity)
    } animation: { _ in
      .easeInOut(duration: 0.9)
    }
  }
}
