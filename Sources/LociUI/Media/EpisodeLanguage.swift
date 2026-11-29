import LociModel
import SwiftUI

/// Beside the play button of an episode in another language. Before there is a translation it is a round
/// translate button that asks for one, or opens the model services when none is configured to translate; a
/// ring fills around it while the translation is made, and it turns to a retry mark when that failed. Once
/// there is one, it widens into the original, both and the translation.
struct EpisodeLanguageControl: View {
  let language: EpisodeState.Language
  @Binding var mode: SubtitleMode
  let translate: () -> Void
  @Environment(\.openPlace) private var openPlace
  @Environment(\.reducesMotion) private var reduceMotion
  @State private var hovering = false
  @State private var options: Feed<ModelOptions>?

  private var translated: Bool { language == .translated }

  var body: some View {
    HStack(spacing: 2) {
      Button(action: ask) { face }
        .buttonStyle(PressStyle())
        .disabled(translated || running)
        .changesData()
        .onHover { hovering = $0 }
        .help(Text(help))
        .accessibilityLabel(Text(help))
      if translated {
        ForEach(SubtitleMode.allCases, id: \.self) { choice in
          ModeSegment(title: choice.name, chosen: mode == choice) { mode = choice }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
      }
    }
    .padding(.trailing, translated ? 3 : 0)
    .frame(height: Size.episodePlay)
    .background(Capsule().fill(Palette.fillStrong))
    .clipShape(Capsule())
    .animation(reduceMotion ? nil : Motion.standard, value: translated)
    .subscribing(AvailableModels(), into: $options)
  }

  private var face: some View {
    ZStack {
      if case .translating(let share) = language {
        Circle().stroke(Palette.line, lineWidth: 2)
        Circle()
          .trim(from: 0, to: max(share?.value ?? 0, 0.04))
          .stroke(Palette.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
          .rotationEffect(.degrees(-90))
          .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: share)
      }
      Image(systemName: failed ? Symbols.retry : Symbols.translate)
        .font(.system(size: 14, weight: .medium))
        .foregroundStyle(running ? Palette.accent : hovering ? Palette.ink : Palette.inkMuted)
        .contentTransition(.symbolEffect(.replace))
    }
    .padding(2)
    .frame(width: Size.episodePlay, height: Size.episodePlay)
    .background(Circle().fill(hovering && !translated && !running ? Palette.fillStrong : .clear))
    .contentShape(Circle())
  }

  private func ask() {
    guard configured else {
      openPlace(.settings(.models))
      return
    }
    mode = .both
    translate()
  }

  private var running: Bool {
    if case .translating = language { true } else { false }
  }

  private var failed: Bool {
    if case .failed = language { true } else { false }
  }

  /// Whether a model is there to translate with; taken as so until the options have come.
  private var configured: Bool {
    guard let options = options?.value else { return true }
    return options.model(preferring: nil, for: .translation) != nil
  }

  private var help: LocalizedStringResource {
    switch language {
    case .translating: .loci("article.translating")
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
