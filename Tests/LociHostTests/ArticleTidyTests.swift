import Foundation
import LociMedia
import LociModel
import Testing

@testable import LociHost

/// Tidying an article on request (TD-S2 to TD-S6) and `t=0` first-screen translation behavior.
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
      #expect(world.agent.requests.filter { !$0.hasPrefix("keyPoints") } == ["look"])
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
      #expect(world.agent.requests.contains("look"))
      #expect(world.agent.requests.filter { $0.hasPrefix("passages") }.count == 2)
    }
  }

  @Test func highlightsStayOnTheirWords() async throws {
    try await withMediaHost { host, _ in
      let item = try await host.run(AddTextItem(fileName: "notes.md", text: Self.notes))
      let quote = try TextQuote("Paragraph 1 about **queueing**.")
      _ = try await host.run(
        AddNote(locator: .item(item.id, .quote(quote)), excerpt: quote.text, thought: "Keep this"))

      _ = try await host.run(TidyArticle(item: item.id))
      let page = try #require(await Self.tidied(host, item.id))
      let notes = try await host.notes(on: .item(item.id))
      #expect(notes.count == 1)
      guard case .item(_, .quote(let kept)) = notes[0].locator else {
        Issue.record("expected quote locator")
        return
      }
      #expect(kept.range(in: page.text ?? "") != nil)
      #expect(notes[0].thought == "Keep this")
    }
  }

  @Test func aLongArticleIsTidiedWithOneQuestion() async throws {
    let long =
      (1...60).map { index in
        "## Section \(index)\n\n" + String(repeating: "Detailed explanation for section \(index). ", count: 14)
      }.joined(separator: "\n\n") + "\n\nContinue reading: footer\n"
    try await withModelHost(parallelism: 1) { host, _, network, _ in
      _ = try await configureModels(host)
      let item = try await host.run(AddTextItem(fileName: "long.md", text: long))
      _ = try await host.run(TidyArticle(item: item.id))
      #expect(await Self.tidied(host, item.id)?.text?.contains("Section 60") == true)
      #expect(await network.prompts.count == 1)
      #expect(await network.prompts.allSatisfy { $0.count < long.count / 2 })
    }
  }

  @Test func droppingTheArticleItselfIsRefused() async throws {
    try await withMediaHost { host, world in
      let item = try await host.run(AddTextItem(fileName: "notes.md", text: Self.notes))
      world.agent.answerTidying(ArticleEdits(dropped: Set(2...11)))

      _ = try await host.run(TidyArticle(item: item.id))
      #expect(await job(host, item.id) { $0 == nil } != nil)

      #expect(try await host.itemPage(item.id).text?.contains("Paragraph 8 about queueing.") == true)
    }
  }

  /// T-S2, TD-S6: one click on translate also tidies an article saved from a page.
  @Test func translatingASavedPageTidiesItWithoutAnotherRequest() async throws {
    try await withModelHost { host, _, network, _ in
      _ = try await configureModels(host)
      let text = (["# Article"] + (1...30).map { "This is paragraph \($0)." } + ["Continue reading: Another article"])
        .joined(separator: "\n\n")
      let choice = ImportChoice(
        keeping: .online, quality: .audio, siteSubtitles: false, recognition: nil,
        translation: .init(language: "fr", model: nil))
      let item = try await host.run(AddLink(url: Links.url(Links.article), articleHTML: text, choice: choice))
      _ = try #require(await job(host, item.id, where: isDone))

      let page = try await host.itemPage(item.id)
      #expect(page.text?.contains("Continue reading") == false)
      #expect(page.translation?.passages.count == 31)
      #expect(await network.prompts.count { $0.contains("The blocks:") } == 1)
      #expect(await network.translationInputs.flatMap { $0 }.allSatisfy { !$0.contains("Continue reading") })
    }
  }

  @Test func aSlowLookOverTheArticleDoesNotHoldUpItsTranslation() async throws {
    try await withModelHost { host, _, network, _ in
      _ = try await configureModels(host)
      let text = (["# Article"] + (1...30).map { "This is paragraph \($0)." } + ["Continue reading: Another article"])
        .joined(separator: "\n\n")
      let choice = ImportChoice(
        keeping: .online, quality: .audio, siteSubtitles: false, recognition: nil,
        translation: .init(language: "fr", model: nil))
      await network.looks.close()
      let item = try await host.run(AddLink(url: Links.url(Links.article), articleHTML: text, choice: choice))
      let translated = await value(host.subscribe(OneItem(item: item.id))) { $0.translation?.passages.count == 32 }
      #expect(translated?.text?.contains("Continue reading") == true)

      await network.looks.open()
      _ = try #require(await job(host, item.id, where: isDone))
      let page = try await host.itemPage(item.id)
      #expect(page.text?.contains("Continue reading") == false)
      #expect(page.translation?.passages.count == 31)
    }
  }

  @Test func firstScreenMicroBatchDeliversImmediatelyWhileSurveyIsBlocked() async throws {
    try await withModelHost { host, _, network, _ in
      _ = try await configureModels(host)
      let text = (["# Fast Lead"] + (1...24).map { "Visible paragraph \($0)." } + ["Continue reading: Footer"])
        .joined(separator: "\n\n")
      let choice = ImportChoice(
        keeping: .online, quality: .audio, siteSubtitles: false, recognition: nil,
        translation: .init(language: "fr", model: nil))
      await network.looks.close()
      let start = ContinuousClock.now
      let item = try await host.run(AddLink(url: Links.url(Links.article), articleHTML: text, choice: choice))
      let firstPaint = await value(host.subscribe(OneItem(item: item.id))) {
        ($0.translation?.passages.count ?? 0) >= 3
      }
      let firstElapsed = start.duration(to: .now)
      #expect(
        firstPaint?.translation?.passages.prefix(3).map(\.source) == [
          "# Fast Lead", "Visible paragraph 1.", "Visible paragraph 2.",
        ])
      #expect(firstElapsed < .milliseconds(1100))

      await network.looks.open()
      _ = try #require(await job(host, item.id, where: isDone))
      #expect(try await host.itemPage(item.id).text?.contains("Continue reading") == false)
    }
  }

  @Test func nonTranslatableCodeMathAndURLsSkipTheModelLocallyInZeroMs() async throws {
    try await withModelHost { host, _, network, _ in
      _ = try await configureModels(host)
      let markdown = """
        # Benchmarks

        ```swift
        let throughput = 100
        ```

        $$\\int_0^\\infty e^{-x^2} dx = \\frac{\\sqrt{\\pi}}{2}$$

        $x_1 + x_2 = y$

        `swift test --parallel`

        https://example.com/spec

        ---

        42.5%

        Plans cost $10 or $20 depending on seats.
        """
      let item = try await host.run(AddTextItem(fileName: "tech.md", text: markdown))
      _ = try await host.run(TranslateArticle(item: item.id))
      _ = try #require(await job(host, item.id, where: isDone))

      let sent = await network.translationInputs.flatMap { $0 }
      #expect(sent == ["# Benchmarks", "Plans cost $10 or $20 depending on seats."])
      let page = try await host.itemPage(item.id)
      #expect(page.translation?.passages.count == 2)
    }
  }

  @Test func passagesSentBackUntranslatedAreAskedForAgain() async throws {
    try await withModelHost { host, _, network, _ in
      _ = try await configureModels(host)
      let long = (1...12).map { "This is paragraph \($0), long enough to tell which language it is in." }
      let item = try await host.run(
        AddTextItem(fileName: "a.md", text: (["# Article"] + long).joined(separator: "\n\n")))
      await network.echoNext(2)
      _ = try await host.run(TranslateArticle(item: item.id))
      let page = await value(host.subscribe(OneItem(item: item.id))) {
        $0.translating == nil && $0.translation?.passages.count == 13
      }
      #expect(
        page?.translation?.passages.allSatisfy { $0.text.hasPrefix("translated ") || $0.source == "# Article" } == true)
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
      _ = try await host.run(TidyArticle(item: item.id))
      #expect(await Self.tidied(host, item.id) != nil)

      let moved = try #require(try await host.keyPointsPage(item.id).keyPoints)
      #expect(moved.points.count == picked?.keyPoints?.points.count)
      #expect(moved.points.compactMap(\.passage?.text) == picked?.keyPoints?.points.compactMap(\.passage?.text))
    }
  }

  @Test func onlyAnArticleWithTextIsTidied() async throws {
    try await withMediaHost { host, world in
      let item = try await KeyPointScenarioTests.video(host, world)
      await #expect(throws: HostError.self) { try await host.run(TidyArticle(item: item.id)) }
      #expect(!world.agent.requests.contains("look"))
    }
  }

  @Test func nonStreamingEndpointFallbackAndZeroMsTranscriptSkipWorkEndToEnd() async throws {
    let fallbackNet = StreamRejectingNetwork()
    let client = ModelClient(network: fallbackNet, pause: { _ in })
    var provider = ModelProvider(.openAI)
    provider.models = [ProviderModel(id: "m", checked: true)]
    let service = ModelService(on: provider, at: try #require(provider.address), model: "m")
    var deltas = ""
    for try await chunk in client.streamAnswer("Prompt", using: service, key: "k") { deltas += chunk }
    #expect(deltas == "<<<1>>> Bonjour")

    try await withModelHost { host, world, network, _ in
      _ = try await configureModels(host)
      let cues = [
        "00:00:00.000 --> 00:00:01.000\nOpening remark.\n\n",
        "00:00:02.000 --> 00:00:03.000\n$$E = mc^2$$\n\n",
        "00:00:04.000 --> 00:00:05.000\n2026\n\n",
        "00:00:06.000 --> 00:00:07.000\nhttps://example.com/live\n\n",
        "00:00:08.000 --> 00:00:09.000\nClosing remark.\n\n",
      ].joined()
      world.programs.site(Links.youtube, FakeSite(title: "Talk", subtitles: "WEBVTT\n\n" + cues))
      let item = try await host.run(AddLink(url: Links.url(Links.youtube)))
      _ = try #require(await job(host, item.id, where: isDone))
      let media = try await host.run(ReadMediaPage(item: item.id))
      #expect(
        media.translations.first?.lines == [
          "translated Opening remark.", "$$E = mc^2$$", "2026", "https://example.com/live",
          "translated Closing remark.",
        ])
      #expect(await network.translationInputs.flatMap { $0 } == ["Opening remark.", "Closing remark."])
    }
  }

  private static func running(_ page: ItemPage) -> Bool {
    if case .running = page.tidying { true } else { false }
  }
}

private actor StreamRejectingNetwork: Network {
  func data(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse) {
    guard let url = request.url,
      let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
    else { throw FetchError(reason: "missing url") }
    return (Data("{\"choices\":[{\"message\":{\"content\":\"<<<1>>> Bonjour\"}}]}".utf8), response)
  }

  func streamLines(for request: URLRequest) async throws(FetchError)
    -> (AsyncThrowingStream<String, any Error>, HTTPURLResponse)
  {
    guard let url = request.url,
      let response = HTTPURLResponse(url: url, statusCode: 400, httpVersion: nil, headerFields: nil)
    else { throw FetchError(reason: "missing url") }
    let stream = AsyncThrowingStream<String, any Error> { continuation in
      continuation.yield("{\"error\":{\"message\":\"stream is not supported on this endpoint\"}}")
      continuation.finish()
    }
    return (stream, response)
  }

  func download(_ request: URLRequest, progress: @escaping @Sendable (Fraction?) -> Void) async throws(FetchError)
    -> URL
  {
    throw FetchError(reason: "no downloads")
  }
}
