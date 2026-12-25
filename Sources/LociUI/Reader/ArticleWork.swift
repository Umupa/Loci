import LociModel
import SwiftUI

/// Where translating an article stands, as the reader shows it.
struct ArticleLanguage: Equatable {
  let translation: ArticleTranslation?
  let progress: TranslationProgress?

  var running: Bool { progress?.isRunning == true }
  var paused: Bool { progress?.isPaused == true }
  var active: Bool { running || paused }

  /// The translation to set the text with in `mode`, once any of it has arrived.
  func shown(_ mode: SubtitleMode, order: SubtitleStyle.BilingualOrder) -> ShownTranslation? {
    guard mode != .original else { return nil }
    return translation.map { ShownTranslation(passages: $0.bySource, mode: mode, order: order) }
  }
}

/// Where tidying an article stands, as its reader shows it; text that is not an article has none.
struct ArticleTidiness: Equatable {
  let progress: TidyProgress?

  var running: Bool { progress?.isRunning == true }
  var active: Bool { progress?.isRunning == true || progress?.isPaused == true }
}

/// What a model does to an article, as the one button over it shows: translating, which tidies the article on the
/// way, or tidying alone for an article in the reader's own language.
struct ArticleWork: Equatable {
  /// `nil` for an article in the reader's language.
  let language: ArticleLanguage?
  let tidiness: ArticleTidiness?

  enum Kind: Equatable { case translating, tidying }

  enum Face: Equatable {
    /// Nothing has been done; a click does it.
    case ready(Kind)
    case working(Kind, Fraction, paused: Bool)
    case failed(Kind, reason: String)
    /// Translated: a click chooses which languages show.
    case translated
  }

  var face: Face {
    if let tidying = tidiness?.progress {
      switch tidying {
      case .running(let share, _, _): return .working(.tidying, share, paused: false)
      case .paused(let share, _, _): return .working(.tidying, share, paused: true)
      case .failed(let reason): return .failed(.tidying, reason: reason)
      }
    }
    switch language?.progress {
    case .running(let share, _, _): return .working(.translating, share, paused: false)
    case .paused(let share, _, _): return .working(.translating, share, paused: true)
    case .failed(let reason): return .failed(.translating, reason: reason)
    case nil: break
    }
    guard let language else { return .ready(.tidying) }
    return language.translation == nil ? .ready(.translating) : .translated
  }

  var counts: (done: Int, total: Int)? { tidiness?.progress?.counts ?? language?.progress?.counts }
}
