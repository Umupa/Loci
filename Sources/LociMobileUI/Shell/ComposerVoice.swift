import LociGlance
import SwiftUI

#if canImport(UIKit)
  import UIKit
#endif

/// Speaking to the composer: while listening, how loud the last moments were and the words so far; once stopped,
/// the words heard stay for the person to change and send.
@MainActor @Observable
final class ComposerVoice {
  static let bars = 30

  private(set) var listening = false
  private(set) var levels = [Float](repeating: 0, count: bars)
  /// The composer's words as they should read now; `nil` until something was heard.
  private(set) var text: String?
  /// The person said no to the microphone or to speech recognition.
  private(set) var refused = false
  private var draft: DictationDraft?
  private var stopping: (@Sendable () -> Void)?

  func start(_ dictation: any Dictation, after typed: String, in locale: Locale) {
    guard !listening else { return }
    let (heard, stop) = dictation.listen(in: locale)
    draft = DictationDraft(before: typed)
    stopping = stop
    listening = true
    Task {
      do {
        for try await moment in heard { hear(moment) }
        refused = false
      } catch {
        refused = (error as? DictationRefusal) == .denied
      }
      finish()
    }
  }

  /// Stops listening; the words being said are settled first.
  func stop() {
    stopping?()
  }

  private func hear(_ moment: Heard) {
    switch moment {
    case .level(let level):
      levels.removeFirst()
      levels.append(level)
    case .words(let settled, let guess):
      draft?.hear(settled: settled, guess: guess)
      text = draft?.text
    }
  }

  private func finish() {
    if let draft, draft.kept != draft.before { text = draft.kept }
    draft = nil
    stopping = nil
    listening = false
    levels = [Float](repeating: 0, count: Self.bars)
  }
}

/// The microphone at the end of the empty composer; after a refusal, it opens Settings instead.
struct VoiceButton: View {
  @Environment(\.openURL) private var openURL
  let voice: ComposerVoice
  let start: () -> Void

  var body: some View {
    Button {
      if voice.refused, let settings = Self.settings {
        openURL(settings)
      } else {
        start()
      }
    } label: {
      ComposerIcon(symbol: voice.refused ? "mic.slash" : "mic")
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(voice.refused ? .mobile("composer.voiceRefused") : .mobile("composer.speak")))
  }

  private static var settings: URL? {
    #if canImport(UIKit)
      URL(string: UIApplication.openSettingsURLString)
    #else
      nil
    #endif
  }
}

/// How loud the last moments were, newest on the right, in amber bars that rise from the middle.
struct Waveform: View {
  let levels: [Float]

  var body: some View {
    HStack(spacing: 3) {
      ForEach(levels.indices, id: \.self) { index in
        Capsule()
          .fill(Ink.accent)
          .frame(width: 3, height: 4 + 22 * CGFloat(levels[index]))
          .opacity(0.45 + 0.55 * Double(levels[index]))
      }
    }
    .frame(maxWidth: .infinity, alignment: .trailing)
    .animation(.linear(duration: 0.08), value: levels)
    .accessibilityHidden(true)
  }
}

/// One of the quiet icons at the end of the composer.
struct ComposerIcon: View {
  let symbol: String

  var body: some View {
    Image(systemName: symbol)
      .font(.system(size: 19, weight: .regular))
      .foregroundStyle(Ink.inkMuted)
      .frame(width: 38, height: 38)
      .contentShape(.circle)
  }
}
