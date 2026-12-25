import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// TD-S1, TD-S2, TD-S4: the one button for what a model does to an article, ready, working, paused, failed and
/// done, in light and dark; the card that says why it failed; and over the article.
@MainActor
@Suite(.serialized, .onStage)
struct TidySnapshots {
  static func button(_ work: ArticleWork) -> some View {
    ArticleButton(
      work: work, mode: .constant(.both), order: .constant(.translationAbove),
      actions: ArticleActions(translate: {}, tidy: {}))
  }

  static func work(
    translating: TranslationProgress? = nil, translated: Bool = false, tidying: TidyProgress? = nil,
    foreign: Bool = true
  ) throws -> ArticleWork {
    let translation = translated ? try ArticleTranslation(language: "zh-Hans", passages: []) : nil
    return ArticleWork(
      language: foreign ? ArticleLanguage(translation: translation, progress: translating) : nil,
      tidiness: ArticleTidiness(progress: tidying))
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func states(appearance: Snapshot.Appearance) async throws {
    let works = [
      try Self.work(),
      try Self.work(foreign: false),
      try Self.work(translating: .running(Fraction(0.45), done: 3, total: 8)),
      try Self.work(tidying: .running(Fraction(0.45)), foreign: false),
      try Self.work(translating: .paused(Fraction(0.45), done: 3, total: 8)),
      try Self.work(translating: .failed("HTTP 401")),
      try Self.work(translated: true),
    ]
    let view = VStack(spacing: Spacing.m) {
      HStack(spacing: Spacing.m) {
        ForEach(works.indices, id: \.self) { Self.button(works[$0]) }
      }
      ArticleFailureCard(
        kind: .translating, reason: "HTTP 429: Rate limit reached for requests per minute.", retry: {}, settings: {})
    }
    .padding(Spacing.m)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .lociHost(FakeHost(try Sample(problems: false)))
    try await Snapshot.render(
      view, named: "article-button", size: CGSize(width: 380, height: 240), appearance: appearance)
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func overTheArticle(appearance: Snapshot.Appearance) async throws {
    try await ScreenSnapshots.shoot(
      "article-tidy", try TranslationSnapshots.window(nil, translated: false), appearance: appearance,
      size: ScreenSnapshots.wide)
  }

  @Test func theButtonSaysWhereTheWorkStands() throws {
    let half = Fraction(0.5)
    #expect(try Self.work().face == .ready(.translating))
    #expect(try Self.work(foreign: false).face == .ready(.tidying))
    #expect(try Self.work(translating: .running(half)).face == .working(.translating, half, paused: false))
    #expect(try Self.work(tidying: .paused(half)).face == .working(.tidying, half, paused: true))
    #expect(try Self.work(translating: .failed("no")).face == .failed(.translating, reason: "no"))
    #expect(try Self.work(translated: true).face == .translated)
    #expect(try Self.work(translated: true, tidying: .failed("no")).face == .failed(.tidying, reason: "no"))
  }
}
