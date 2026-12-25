import Foundation
import LociHost
import LociModel
import Synchronization
import Testing

/// Translating an article on request (T-S2, T-S5).
struct ArticleTranslationTests {
  static let notes =
    (["# Notes on tail latency"] + (1...25).map { "Paragraph \($0) about queueing." })
    .joined(separator: "\n\n") + "\n\n```\nlet x = 1\n```\n"

  @Test func aForeignArticleIsTranslatedASmallBatchFirstAndSavedAsItGoes() async throws {
    try await withMediaHost { host, world in
      let item = try await host.run(AddTextItem(fileName: "notes.md", text: Self.notes))
      #expect(try await host.itemPage(item.id).translatable)

      _ = try await host.run(TranslateArticle(item: item.id))
      let page = await value(host.subscribe(OneItem(item: item.id))) {
        $0.translating == nil && $0.translation?.passages.count == 26
      }

      let translation = try #require(page?.translation)
      #expect(translation.language == "zh-Hans")
      #expect(translation.bySource["# Notes on tail latency"] == "[zh-Hans] # Notes on tail latency")
      #expect(translation.bySource["Paragraph 25 about queueing."] == "[zh-Hans] Paragraph 25 about queueing.")
      #expect(!translation.passages.contains { $0.source.contains("let x") })
      #expect(
        world.agent.requests.filter { $0.hasPrefix("passages") } == [
          "passages zh-Hans 3", "passages zh-Hans 20", "passages zh-Hans 3",
        ])
    }
  }

  @Test func translatingAnArticleEmitsLightTranslationUpdatesWithoutAllItemsStorm() async throws {
    try await withMediaHost { host, _ in
      let item = try await host.run(AddTextItem(fileName: "notes.md", text: Self.notes))
      let allItems = host.subscribe(AllItems())
      let initial = await value(allItems) { $0.contains { $0.id == item.id } }
      #expect(initial != nil)

      let allItemsUpdates = Mutex(0)
      let counter = Task {
        for await _ in allItems { allItemsUpdates.withLock { $0 += 1 } }
      }
      _ = try await host.run(TranslateArticle(item: item.id))
      #expect(
        await value(host.subscribe(OneItem(item: item.id))) {
          $0.translating == nil && $0.translation?.passages.count == 26
        } != nil)
      try await Task.sleep(for: .milliseconds(50))
      counter.cancel()
      #expect(allItemsUpdates.withLock { $0 } == 0)
    }
  }

  @Test func pausingAndResumingArticleTranslationCarriesOnFromSavedPassages() async throws {
    try await withModelHost(parallelism: 1) { host, _, network, _ in
      _ = try await configureModels(host)
      let item = try await host.run(AddTextItem(fileName: "notes.md", text: Self.notes))
      await network.batches.close()
      _ = try await host.run(TranslateArticle(item: item.id))
      let firstBatchStarted = await value(host.subscribe(OneItem(item: item.id))) {
        $0.translating?.isRunning == true
      }
      #expect(firstBatchStarted != nil)
      await network.batches.open()
      let partial = await value(host.subscribe(OneItem(item: item.id))) {
        ($0.translation?.passages.count ?? 0) >= 3
      }
      #expect(partial != nil)
      _ = try await host.run(PauseJob(item: item.id))
      let savedCount = try await host.itemPage(item.id).translation?.passages.count ?? 0
      #expect(savedCount >= 3)
      if savedCount < 26 {
        let paused = try await host.itemPage(item.id).translating
        #expect(paused?.isPaused == true)
        _ = try await host.run(RetryJob(item: item.id))
      }
      let finished = await value(host.subscribe(OneItem(item: item.id))) {
        $0.translating == nil && $0.translation?.passages.count == 26
      }
      #expect(finished?.translation?.passages.count == 26)
    }
  }

  @Test func askingAgainSendsOnlyWhatIsNotTranslatedYet() async throws {
    try await withMediaHost { host, world in
      let item = try await host.run(AddTextItem(fileName: "notes.md", text: Self.notes))
      world.agent.fail("the agent ran out of time")

      _ = try await host.run(TranslateArticle(item: item.id))
      let failed = await value(host.subscribe(OneItem(item: item.id))) {
        if case .failed = $0.translating { true } else { false }
      }
      #expect(failed?.translation == nil)

      world.agent.fail(nil)
      _ = try await host.run(TranslateArticle(item: item.id))
      #expect(
        await value(host.subscribe(OneItem(item: item.id))) {
          $0.translating == nil && $0.translation?.passages.count == 26
        } != nil)

      _ = try await host.run(TranslateArticle(item: item.id))
      #expect(
        await value(host.subscribe(OneItem(item: item.id))) {
          $0.translating == nil && $0.translation?.passages.count == 26
        } != nil)
      #expect(world.agent.requests.filter { $0.hasPrefix("passages") }.count == 4)
    }
  }

  @Test func anArticleInTheReadersLanguageIsNotTranslated() async throws {
    try await withMediaHost(readerLanguage: "en-US") { host, world in
      let item = try await host.run(AddLink(url: Links.url(Links.article)))
      let page = await value(host.subscribe(OneItem(item: item.id))) { $0.text != nil && $0.item.language != nil }

      #expect(page?.translatable == false)
      await #expect(throws: HostError.self) { try await host.run(TranslateArticle(item: item.id)) }
      #expect(world.agent.requests.isEmpty)
    }
  }

  @Test func aPromptInACodeBlockIsTranslatedWholeWhileCodeStaysAsItIs() async throws {
    let prompt = "```\nYou are a patient tutor. Explain {{topic}} in plain words.\nThen ask one question to check.\n```"
    let text = "# Prompting\n\nStart with a role.\n\n\(prompt)\n\n```python\nclient.create(model=\"m\")\n```\n"
    try await withMediaHost { host, _ in
      let item = try await host.run(AddTextItem(fileName: "prompts.md", text: text))
      _ = try await host.run(TranslateArticle(item: item.id))
      let page = await value(host.subscribe(OneItem(item: item.id))) {
        $0.translating == nil && $0.translation?.passages.count == 3
      }

      let translation = try #require(page?.translation)
      #expect(translation.bySource[prompt] == "[zh-Hans] \(prompt)")
      #expect(!translation.passages.contains { $0.source.contains("client.create") })
    }
  }
}
