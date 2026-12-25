import Foundation
import LociMedia
import LociModel
import LociStore
import Synchronization
import Testing

@testable import LociHost

/// M-S4, M-S12: translation, chapters and key points go only to the model services.
struct ModelTranslationTests {
  @Test func anArticleFinishesItsTranslationStageWithConcurrentBatchesInOriginalOrder() async throws {
    try await withModelHost { host, world, network, _ in
      _ = try await configureModels(host)
      let paragraphs = (1...81).map { "This is distinct paragraph \($0)." }
      let text = (["# Article"] + paragraphs).joined(separator: "\n\n")
      let choice = ImportChoice(
        keeping: .online, quality: .audio, siteSubtitles: false, recognition: nil,
        translation: .init(language: "fr", model: nil))

      await network.batches.close()
      let item = try await host.run(AddLink(url: Links.url(Links.article), articleHTML: text, choice: choice))
      let translating = await job(host, item.id, where: isRunning(.translate))
      await network.batches.open()
      #expect(translating??.stages == [.fetchPage, .extract, .findCover, .translate])
      _ = try #require(await job(host, item.id, where: isDone))
      let translation = try #require(try await host.itemPage(item.id).translation)
      #expect(translation.passages.map(\.source) == ["# Article"] + paragraphs)
      #expect(translation.passages.map(\.text) == translation.passages.map { "translated " + $0.source })
      #expect(await network.peak == 2)
      #expect(await network.translationInputs.map(\.count).sorted() == [3, 19, 20, 20, 20])
    }
  }

  @Test func aLongArticleSendsTenTranslationRequestsAtOnce() async throws {
    try await withModelHost(parallelism: nil) { host, _, network, _ in
      _ = try await configureModels(host)
      let paragraphs = (1...300).map { "This is distinct paragraph \($0)." }
      let text = (["# Article"] + paragraphs).joined(separator: "\n\n")
      let choice = ImportChoice(
        keeping: .online, quality: .audio, siteSubtitles: false, recognition: nil,
        translation: .init(language: "fr", model: nil))

      let item = try await host.run(AddLink(url: Links.url(Links.article), articleHTML: text, choice: choice))
      _ = try #require(await job(host, item.id, where: isDone))
      #expect(await network.peak == 10)
    }
  }

  @Test func withoutAConfiguredModelTranslationWaitsAndGoesOnOnceOneIsConfigured() async throws {
    try await withModelHost { host, world, _, _ in
      var settings = try await configureModels(host)
      settings.providers[0].enabled = false
      _ = try await host.saveModelSettings(settings)
      let item = try await host.run(AddTextItem(fileName: "article.md", text: "# Article\n\nOnly a model translates."))
      _ = try await host.run(TranslateArticle(item: item.id))
      _ = try #require(await job(host, item.id, where: state(.waiting(.modelService))))
      let page = try await host.itemPage(item.id)
      #expect(page.translating == .failed("No model service is configured to translate."))

      settings.providers[0].enabled = true
      _ = try await host.saveModelSettings(settings)
      _ = try #require(await job(host, item.id, where: isDone))
      #expect(try await host.itemPage(item.id).translation?.passages.count == 2)
      #expect(world.agent.requests.isEmpty)
    }
  }

  @Test func overlappingArticlesShareTranslationsAndCacheSizeAndClearAreVisible() async throws {
    try await withModelHost { host, _, network, _ in
      _ = try await configureModels(host)
      let common = "This is in both articles."
      async let one = article(host, title: "One", paragraphs: [common, "First only."])
      async let two = article(host, title: "Two", paragraphs: [common, "Second only."])
      let (first, second) = try await (one, two)
      #expect(first.bySource[common] == second.bySource[common])
      #expect(await network.translationInputs.flatMap { $0 }.count { $0 == common } == 1)
      #expect(try await host.readModelSettings().cacheBytes > 0)

      try await host.clearTranslationCache()
      #expect(try await host.readModelSettings().cacheBytes == 0)
      let saved = try await host.itemPage(first.item).translation
      #expect(saved?.bySource[common] == first.bySource[common])
      _ = try await article(host, title: "Three", paragraphs: [common])
      #expect(await network.translationInputs.flatMap { $0 }.count { $0 == common } == 2)
    }
  }

  @Test func languageModelPromptAndFullContextAllAffectReuse() async throws {
    try await withModelHost { host, _, network, _ in
      let paragraph = "The meaning depends on the source."
      var settings = try await configureModels(host)
      _ = try await article(host, paragraphs: [paragraph])

      settings.translation.language = "ja"
      _ = try await host.saveModelSettings(settings)
      #expect(try await article(host, paragraphs: [paragraph]).language == "ja")

      settings.providers[0].models.append(ProviderModel(id: "different-model", checked: true))
      settings.translation.model = ModelChoice(provider: settings.providers[0].id, model: "different-model")
      _ = try await host.saveModelSettings(settings)
      _ = try await article(host, paragraphs: [paragraph])

      settings.translation.articlePrompt = "Write naturally in {{language}}."
      _ = try await host.saveModelSettings(settings)
      _ = try await article(host, paragraphs: [paragraph])

      settings.translation.smart = true
      _ = try await host.saveModelSettings(settings)
      let manyOne = (1...6).map { "First article paragraph \($0) about queueing." }
      let manyTwo = (1...6).map { "Second article paragraph \($0) about databases." }
      _ = try await article(host, title: "Meaning one", paragraphs: [paragraph] + manyOne)
      _ = try await article(host, title: "Meaning two", paragraphs: [paragraph] + manyTwo)
      let prompts = await network.prompts
      #expect(prompts.contains { $0.contains("Terminology and style guide") })
      #expect(prompts.contains { $0.contains("Preceding context (read-only") })
    }
  }

  @Test func aTranscriptGetsConcurrentTranslationsChaptersAndKeyPointsWithoutAnAgent() async throws {
    try await withModelHost { host, world, network, _ in
      _ = try await configureModels(
        host,
        translation: TranslationSettings(
          language: "fr", smart: true, transcriptPrompt: "Translate speech into {{language}}.",
          articlePrompt: "Only for articles."))
      let lines = (0..<122).map { "Sentence \($0)." }
      let cues = lines.enumerated().map { index, line in
        "\(Self.vtt(index * 2)) --> \(Self.vtt(index * 2 + 1))\n\(line)\n\n"
      }.joined()
      world.programs.site(Links.youtube, FakeSite(title: "A video", subtitles: "WEBVTT\n\n" + cues))
      let item = try await host.run(
        AddLink(url: Links.url(Links.youtube), why: "To see how the first upload was framed."))
      _ = try #require(await job(host, item.id, where: isDone))
      let media = try await host.run(ReadMediaPage(item: item.id))
      #expect(media.translations.first?.lines == lines.map { "translated " + $0 })
      #expect(media.outline?.chapters.map(\.title) == ["Model chapter"])
      #expect(await network.peak == 2)

      _ = try await host.run(PickKeyPoints(item: item.id, choice: KeyPointChoice(count: .few)))
      let points = await KeyPointScenarioTests.picked(host, item.id)
      #expect(points?.keyPoints?.points.map(\.title) == ["First", "Second", "Third"])
      #expect(world.agent.requests.isEmpty)
      let prompts = await network.prompts
      let translatePrompts = prompts.filter { $0.contains("Translate speech into fr.") }
      #expect(translatePrompts.count == 3)
      #expect(translatePrompts.allSatisfy { $0.count < 4000 })
      #expect(prompts.allSatisfy { !$0.contains("Only for articles.") })
      let picking = try #require(prompts.last)
      #expect(picking.contains("To see how the first upload was framed."))
    }
  }

  @Test func streamingSSEEmitsIncrementalPassagesBeforeTheBatchCompletes() async throws {
    let world = MediaWorld()
    defer { world.place.remove() }
    try world.install()
    let media = world.environment(transcriber: FakeTranscriber([]), agent: false).media
    let sseNetwork = StreamingSSENetwork()
    await sseNetwork.holdTail.close()
    let keys = MemoryModelKeys()
    let environment = HostEnvironment(
      newID: { world.world.nextID() }, now: { TestWorld.instant }, discard: .permanently, media: media,
      modelKeys: keys, modelClient: ModelClient(network: sseNetwork), modelParallelism: 4)
    let host = try await LocalHost.start(
      root: world.place.root, database: world.place.database, environment: environment)
    defer { Task { await host.close() } }

    _ = try await configureModels(host)
    let markdown = "# Live Title\n\nFirst paragraph with `code`.\n\nSecond paragraph with $$x + y$$."
    let item = try await host.run(AddTextItem(fileName: "live.md", text: markdown))
    _ = try await host.run(TranslateArticle(item: item.id))

    let partial = await value(host.subscribe(OneItem(item: item.id))) {
      ($0.translation?.passages.count ?? 0) >= 2 && $0.translating != nil
    }
    #expect(
      partial?.translation?.passages.map(\.text) == ["# stream:# Live Title", "stream:First paragraph with `code`."])

    await sseNetwork.holdTail.open()
    let finished = await value(host.subscribe(OneItem(item: item.id))) {
      $0.translating == nil && $0.translation?.passages.count == 3
    }
    #expect(finished?.translation?.passages.last?.text == "stream:Second paragraph with $$x + y$$.")
    await host.close()
  }

  @Test func bulkSQLiteCacheHitResolvesTwoHundredPassagesInMillisecondsWithZeroLLMCalls() async throws {
    try await withModelHost { host, world, network, _ in
      _ = try await configureModels(host)
      let paragraphs = (1...180).map { "Cached distinct technical paragraph number \($0) on throughput." }
      _ = try await article(host, title: "Warm", paragraphs: paragraphs)
      let warmCount = await network.translationInputs.count
      #expect(warmCount > 1)

      let cache = TranslationCache(store: world.place.store)
      let lookupStart = ContinuousClock.now
      let directHits = await cache.cached(
        paragraphs,
        keyedBy: [
          "model", "openAI", "https://api.openai.com/v1/chat/completions", "fixture",
          "3", "article", "fr",
          TranslationSettings.defaultArticlePrompt.replacing("{{language}}", with: "fr"), "",
        ])
      let lookupElapsed = lookupStart.duration(to: .now)
      #expect(directHits.count == 180)
      #expect(lookupElapsed < .milliseconds(50))

      let start = ContinuousClock.now
      let hit = try await article(host, title: "Warm", paragraphs: paragraphs)
      let elapsed = start.duration(to: .now)

      #expect(hit.passages.count == 181)
      #expect(await network.translationInputs.count == warmCount)
      #expect(elapsed < .seconds(2))
    }
  }

  @Test func midStreamDropPreservesStreamedItemsAndSplitsOnlyMissingTailInParallel() async throws {
    let place = Place()
    defer { place.remove() }
    let cache = TranslationCache(store: place.store)
    let splitCalls = Mutex<[[String]]>([])
    let peak = Mutex(0)
    let active = Mutex(0)

    let writing = TranscriptWriting(
      parallelism: 4, author: "model",
      askCall: { call in
        guard let range = call.prompt.range(of: "The input:\n", options: .backwards),
          let decoded = try? JSONDecoder().decode(
            [String: [String]].self, from: Data(call.prompt[range.upperBound...].utf8)),
          let lines = decoded["lines"]
        else { return "" }
        splitCalls.withLock { $0.append(lines) }
        return lines.enumerated().map { "<<<\($0.offset + 1)>>> fixed:\($0.element)" }.joined(separator: "\n")
      },
      streamCall: { call in
        AsyncThrowingStream { continuation in
          Task {
            guard let range = call.prompt.range(of: "The input:\n", options: .backwards),
              let decoded = try? JSONDecoder().decode(
                [String: [String]].self, from: Data(call.prompt[range.upperBound...].utf8)),
              let lines = decoded["lines"]
            else {
              continuation.finish()
              return
            }
            let nowActive = active.withLock { value -> Int in
              value += 1
              return value
            }
            peak.withLock { $0 = max($0, nowActive) }
            if lines.count == 6 {
              continuation.yield("<<<1>>> ok:\(lines[0])\n<<<2>>> ok:\(lines[1])\n<<<3>>> ")
              active.withLock { $0 -= 1 }
              continuation.finish(throwing: FetchError(reason: "HTTP 502: stream interrupted"))
              return
            }
            splitCalls.withLock { $0.append(lines) }
            try? await Task.sleep(for: .milliseconds(30))
            let body = lines.enumerated().map { "<<<\($0.offset + 1)>>> split:\($0.element)" }.joined(separator: "\n")
            continuation.yield(body)
            active.withLock { $0 -= 1 }
            continuation.finish()
          }
        }
      })

    let work = TranscriptWork(
      agent: writing, parallelism: 4, identity: ["model", "openAI", "m"],
      settings: TranslationSettings(language: "fr"), cache: cache)
    let inputs = (1...6).map { "Item \($0) to translate." }
    let streamedLive = Mutex<[Int: String]>([:])
    let prompt = work.prompt(.transcript, language: "fr")
    let answer = await work.translateInParts(inputs, using: prompt, foreground: true) { idx, text in
      streamedLive.withLock { $0[idx] = text }
    }

    #expect(answer.reason == nil)
    #expect(answer.lines.count == 6)
    #expect(answer.lines[0] == "ok:Item 1 to translate.")
    #expect(answer.lines[1] == "ok:Item 2 to translate.")
    #expect(streamedLive.withLock { $0.count } == 6)
    let retriedInputs = splitCalls.withLock { $0.flatMap { $0 } }
    #expect(!retriedInputs.contains("Item 1 to translate."))
    #expect(!retriedInputs.contains("Item 2 to translate."))
  }

  @Test func adaptiveWindowScalesUpToTwentyFourAndBacksOffOnRateLimitWithoutFailing() async throws {
    let window = AdaptiveWindow(initial: 6, ceiling: 24)
    for _ in 0..<80 {
      await window.recordSuccess()
    }
    #expect(await window.limit == 24)

    await window.recordRateLimit(retryAfter: .milliseconds(40))
    #expect(await window.limit == 12)

    let completed = Mutex(0)
    await Batches.runAdaptive(Array(0..<16), window: window) { _, value in
      try? await Task.sleep(for: .milliseconds(5))
      await window.recordSuccess()
      return value * 2
    } keep: { _, _ in
      completed.withLock { $0 += 1 }
    }
    #expect(completed.withLock { $0 } == 16)
    #expect(await window.limit > 12)
  }

  private func article(_ host: LocalHost, title: String = "Article", paragraphs: [String]) async throws
    -> (item: EntityID, language: String, passages: [ArticleTranslation.Passage], bySource: [String: String])
  {
    let text = (["# " + title] + paragraphs).joined(separator: "\n\n")
    let item = try await host.run(AddTextItem(fileName: "article.md", text: text))
    _ = try await host.run(TranslateArticle(item: item.id))
    let page = await value(host.subscribe(OneItem(item: item.id))) {
      $0.translating == nil && $0.translation?.passages.count == paragraphs.count + 1
    }
    let translation = try #require(page?.translation)
    return (item.id, translation.language, translation.passages, translation.bySource)
  }

  private static func vtt(_ seconds: Int) -> String {
    String(format: "00:%02d:%02d.000", seconds / 60, seconds % 60)
  }
}

private actor StreamingSSENetwork: Network {
  let holdTail = Latch(open: true)

  func data(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse) {
    guard let url = request.url,
      let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
    else { throw FetchError(reason: "missing url") }
    return (Data("{\"choices\":[{\"message\":{\"content\":\"OK\"}}]}".utf8), response)
  }

  func streamLines(for request: URLRequest) async throws(FetchError)
    -> (AsyncThrowingStream<String, any Error>, HTTPURLResponse)
  {
    guard let url = request.url,
      let response = HTTPURLResponse(
        url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "text/event-stream"]),
      let body = request.httpBody,
      let payload = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
      let messages = payload["messages"] as? [[String: String]],
      let userPrompt = messages.last?["content"],
      let start = userPrompt.range(of: "The input:\n", options: .backwards),
      let inputs = try? JSONDecoder().decode([String: [String]].self, from: Data(userPrompt[start.upperBound...].utf8)),
      let lines = inputs["lines"]
    else { throw FetchError(reason: "invalid stream request") }

    let latch = holdTail
    let stream = AsyncThrowingStream<String, any Error> { continuation in
      Task {
        for (offset, line) in lines.enumerated() {
          let marker = "<<<\(offset + 1)>>> "
          let markerChunk = try? JSONEncoder().encode(["choices": [["delta": ["content": marker]]]])
          continuation.yield("data: \(String(decoding: markerChunk ?? Data(), as: UTF8.self))")
          if offset == lines.count - 1 && lines.count >= 3 {
            await latch.wait()
          }
          let translated = (line.hasPrefix("# ") ? "# stream:\(line)" : "stream:\(line)") + "\n"
          let chunk = try? JSONEncoder().encode(["choices": [["delta": ["content": translated]]]])
          continuation.yield("data: \(String(decoding: chunk ?? Data(), as: UTF8.self))")
        }
        continuation.yield("data: [DONE]")
        continuation.finish()
      }
    }
    return (stream, response)
  }

  func download(_ request: URLRequest, progress: @escaping @Sendable (Fraction?) -> Void) async throws(FetchError)
    -> URL
  {
    throw FetchError(reason: "no downloads")
  }
}
