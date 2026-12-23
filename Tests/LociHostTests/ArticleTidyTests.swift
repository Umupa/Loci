import Foundation
import LociModel
import Testing

@testable import LociHost

/// Tidying an article on request (TD-S2 to TD-S5).
struct ArticleTidyTests {
  static let notes =
    (["# Notes on tail latency", "Paragraph 1 about **queueing**."] + (2...8).map { "Paragraph \($0) about queueing." }
    + ["![A chart](https://example.com/chart.png)", "Continue reading: Another article"])
    .joined(separator: "\n\n") + "\n"

  static func tidied(_ host: LocalHost, _ item: EntityID) async -> ItemPage? {
    await value(host.subscribe(OneItem(item: item))) {
      $0.tidying == nil && $0.translating == nil && $0.text?.contains("Continue reading") == false
    }
  }

  @Test func tidyingReplacesTheTextInPlace() async throws {
    try await withMediaHost { host, world in
      let item = try await host.run(AddTextItem(fileName: "notes.md", text: Self.notes))

      _ = try await host.run(TidyArticle(item: item.id))
      let page = await Self.tidied(host, item.id)

      let text = try #require(page?.text)
      #expect(text.contains("Paragraph 8 about queueing."))
      #expect(text.contains("![A chart](https://example.com/chart.png)"))
      #expect(world.agent.requests == ["tidy"])
    }
  }

  @Test func aTranslatedArticleIsTranslatedAgainFromTheTidiedText() async throws {
    try await withMediaHost { host, world in
      let item = try await host.run(AddTextItem(fileName: "notes.md", text: Self.notes))
      _ = try await host.run(TranslateArticle(item: item.id))
      #expect(
        await value(host.subscribe(OneItem(item: item.id))) {
          $0.translating == nil && $0.translation?.passages.count == 10
        } != nil)

      _ = try await host.run(TidyArticle(item: item.id))
      #expect(await job(host, item.id) { $0 == nil } != nil)
      let page = try await host.itemPage(item.id)

      #expect(page.text?.contains("Continue reading") == false)
      #expect(page.translation?.passages.map(\.source).last == "Paragraph 8 about queueing.")
      #expect(page.translation?.passages.count == 9)
      #expect(world.agent.requests.contains("tidy"))
      #expect(world.agent.requests.filter { $0.hasPrefix("passages") }.count == 2)
    }
  }

  @Test func tidyingMigratesUserHighlightsWithoutOrphaningThem() async throws {
    try await withMediaHost { host, world in
      let item = try await host.run(AddTextItem(fileName: "notes.md", text: Self.notes))
      let quote = try TextQuote("Paragraph 1 about **queueing**.")
      _ = try await host.run(
        AddNote(locator: .item(item.id, .quote(quote)), excerpt: quote.text, thought: "Keep this"))
      world.agent.answerTidying { piece in
        piece.replacing("**queueing**", with: "queueing").replacing("Continue reading: Another article", with: "")
      }

      _ = try await host.run(TidyArticle(item: item.id))
      let page = try #require(await Self.tidied(host, item.id))
      let notes = try await host.notes(on: .item(item.id))
      #expect(notes.count == 1)
      guard case .item(_, .quote(let relocated)) = notes[0].locator else {
        Issue.record("expected quote locator")
        return
      }
      #expect(relocated.range(in: page.text ?? "") != nil)
      #expect(notes[0].thought == "Keep this")
    }
  }

  @Test func pausingAndResumingTidyReusesCompletedChunkCheckpoints() async throws {
    let longArticle =
      (1...20).map { index in
        "## Section \(index)\n\n" + String(repeating: "Detailed explanation for section \(index). ", count: 14)
      }.joined(separator: "\n\n") + "\n\nContinue reading: footer\n"
    try await withModelHost(parallelism: 1) { host, _, network, _ in
      _ = try await configureModels(host)
      let item = try await host.run(AddTextItem(fileName: "long.md", text: longArticle))
      await network.allowNext(0)
      _ = try await host.run(TidyArticle(item: item.id))
      let started = await value(host.subscribe(OneItem(item: item.id))) { $0.tidying?.isRunning == true }
      #expect(started != nil)
      await network.allowNext(1)
      let progressed = await value(host.subscribe(OneItem(item: item.id))) {
        ($0.tidying?.counts?.done ?? 0) >= 1
      }
      let totalPieces = progressed?.tidying?.counts?.total ?? 0
      #expect(totalPieces > 1)
      _ = try await host.run(PauseJob(item: item.id))
      let paused = await value(host.subscribe(OneItem(item: item.id))) {
        $0.tidying?.isPaused == true
      }
      #expect(paused != nil)
      await network.allowAll()
      _ = try await host.run(RetryJob(item: item.id))
      let finished = await Self.tidied(host, item.id)
      #expect(finished != nil)
      let tidyCalls = await network.prompts.count { $0.contains("Wrap the tidied Markdown inside `<tidied>`") }
      #expect(tidyCalls <= totalPieces + 1)
    }
  }

  @Test func aTidyingThatLosesSomeOfTheArticleLeavesItAsItWas() async throws {
    try await withMediaHost { host, world in
      let item = try await host.run(AddTextItem(fileName: "notes.md", text: Self.notes))
      world.agent.answerTidying { _ in "# Notes on tail latency\n\nJust a summary." }

      _ = try await host.run(TidyArticle(item: item.id))
      let failed = await value(host.subscribe(OneItem(item: item.id))) {
        if case .failed = $0.tidying { true } else { false }
      }

      #expect(failed?.text == Self.notes)
      #expect(world.agent.requests == ["tidy", "tidy"])
    }
  }

  @Test func aModelThatFailsLeavesTheArticleAndCanBeAskedAgain() async throws {
    try await withMediaHost { host, world in
      let item = try await host.run(AddTextItem(fileName: "notes.md", text: Self.notes))
      world.agent.fail("the model ran out of time")

      _ = try await host.run(TidyArticle(item: item.id))
      let failed = await value(host.subscribe(OneItem(item: item.id))) { $0.tidying != nil && !Self.running($0) }
      #expect(failed?.tidying == .failed("the model ran out of time"))
      #expect(failed?.text == Self.notes)

      world.agent.fail(nil)
      _ = try await host.run(TidyArticle(item: item.id))
      #expect(await Self.tidied(host, item.id) != nil)
    }
  }

  @Test func keyPointsMoveToTheirTidiedPassages() async throws {
    try await withMediaHost { host, world in
      let item = try await host.run(AddTextItem(fileName: "notes.md", text: Self.notes))
      _ = try await host.run(PickKeyPoints(item: item.id, choice: .standard))
      let picked = await value(host.subscribe(ItemKeyPoints(item: item.id))) {
        $0.keyPoints != nil && $0.picking == nil
      }
      #expect(picked?.keyPoints?.points.compactMap(\.passage?.text).contains("Paragraph 1 about **queueing**.") == true)
      world.agent.answerTidying { piece in
        piece.replacing("**queueing**", with: "queueing").replacing("Continue reading: Another article", with: "")
      }

      _ = try await host.run(TidyArticle(item: item.id))
      #expect(await Self.tidied(host, item.id) != nil)

      let moved = try #require(try await host.keyPointsPage(item.id).keyPoints)
      #expect(moved.points.count == picked?.keyPoints?.points.count)
      #expect(moved.points.compactMap(\.passage?.text).contains("Paragraph 1 about queueing."))
      #expect(!moved.points.compactMap(\.passage?.text).contains("Paragraph 1 about **queueing**."))
    }
  }

  @Test func onlyAnArticleWithTextIsTidied() async throws {
    try await withMediaHost { host, world in
      let item = try await KeyPointScenarioTests.video(host, world)
      await #expect(throws: HostError.self) { try await host.run(TidyArticle(item: item.id)) }
      #expect(!world.agent.requests.contains("tidy"))
    }
  }

  private static func running(_ page: ItemPage) -> Bool {
    if case .running = page.tidying { true } else { false }
  }
}
