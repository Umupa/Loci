import Foundation
import SwiftUI

/// What is heard while the person speaks: how loud, and the words so far, those settled and the guess at what
/// is being said now, which the next guess replaces.
enum Heard: Equatable, Sendable {
  case level(Float)
  case words(settled: String, guess: String)
}

/// Turns speech into words on the device as the person speaks.
protocol Dictation: Sendable {
  /// Listens until `stop`; the words still being said are settled before the stream ends. Throws
  /// `DictationRefusal` when the microphone or speech recognition is not allowed.
  func listen(in locale: Locale) -> (heard: AsyncThrowingStream<Heard, any Error>, stop: @Sendable () -> Void)
}

enum DictationRefusal: Error, Equatable {
  /// The person said no to the microphone or to speech recognition; Settings can change that.
  case denied
  /// The device cannot recognize speech in this language.
  case unavailable
}

extension EnvironmentValues {
  /// `nil` where there is no speaking to the composer, as on the Mac.
  @Entry var dictation: (any Dictation)? = Dictations.live
}

/// The composer's words while the person speaks: what was typed before, then what was heard.
struct DictationDraft: Equatable {
  let before: String
  private(set) var settled = ""
  private(set) var guess = ""

  init(before: String) {
    self.before = before
  }

  mutating func hear(settled: String, guess: String) {
    self.settled = settled
    self.guess = guess
  }

  /// What the composer shows while listening.
  var text: String { Self.join(before, settled + guess) }

  /// What stays once listening stops: the guess went with it.
  var kept: String { Self.join(before, settled) }

  private static func join(_ before: String, _ heard: String) -> String {
    let heard = heard.trimmingCharacters(in: .whitespaces)
    guard let last = before.last, let first = heard.first else { return before + heard }
    let spaced = !last.isWhitespace && last.isASCII && first.isASCII && (last.isLetter || last.isPunctuation)
    return before + (spaced ? " " : "") + heard
  }
}
