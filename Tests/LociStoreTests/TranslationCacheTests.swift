import Foundation
import Testing

@testable import LociStore

struct TranslationCacheTests {
  @Test func batchWriteOfOneThousandEntriesAndByteLookupStayWithinBudget() throws {
    try withStore { store in
      let database = try store.openTranslationCache()
      var entries: [TranslationCacheKey: String] = Dictionary(minimumCapacity: 1000)
      var expectedBytes: Int64 = 0
      for index in 0..<1000 {
        let key = TranslationCacheKey(["model", "openAI", "gpt-5", "zh-Hans", "Sentence \(index)."])
        let value = "这是第 \(index) 句翻译内容，用来验证批量事务写入速度与体积统计。"
        entries[key] = value
        expectedBytes += Int64(value.utf8.count)
      }

      let writeStart = ContinuousClock.now
      try database.write(entries)
      let writeElapsed = writeStart.duration(to: .now)
      #expect(writeElapsed < .milliseconds(50), "1000-row batch write took \(writeElapsed)")

      let bytesStart = ContinuousClock.now
      let reported = database.bytes()
      let bytesElapsed = bytesStart.duration(to: .now)
      #expect(reported == expectedBytes)
      #expect(bytesElapsed < .milliseconds(2), "translationCacheBytes took \(bytesElapsed)")

      let sampleKeys = Array(entries.keys.prefix(60))
      let loaded = database.read(keys: sampleKeys)
      #expect(loaded.count == 60)
      for key in sampleKeys {
        #expect(loaded[key] == entries[key])
      }
    }
  }

  @Test func leastRecentlyUsedEntriesAreEvictedWhenExceedingTheByteBudget() throws {
    try withStore { store in
      let database = try store.openTranslationCache(byteLimit: 300, targetBytes: 200)
      let first = TranslationCacheKey(["first"])
      let second = TranslationCacheKey(["second"])
      let third = TranslationCacheKey(["third"])
      let fourth = TranslationCacheKey(["fourth"])

      try database.write([first: String(repeating: "a", count: 100)])
      try database.write([second: String(repeating: "b", count: 100)])
      try database.write([third: String(repeating: "c", count: 100)])
      #expect(database.bytes() == 300)

      #expect(database.read(keys: [first])[first]?.count == 100)

      try database.write([fourth: String(repeating: "d", count: 100)])

      #expect(database.bytes() <= 200)
      let remaining = database.read(keys: [first, second, third, fourth])
      #expect(remaining[second] == nil)
      #expect(remaining[third] == nil)
      #expect(remaining[first] != nil)
      #expect(remaining[fourth] != nil)
    }
  }

  @Test func clearEmptiesTheDatabaseAndRemovesLegacyTextCacheFolder() throws {
    try withStore { store in
      let legacy = store.root.appending(path: ".translation-cache/old.txt")
      try FileManager.default.createDirectory(
        at: legacy.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data("legacy".utf8).write(to: legacy)

      let key = TranslationCacheKey(["k"])
      try store.cacheTranslations([key: "译文"])
      #expect(store.cachedTranslation(for: key) == "译文")
      #expect(store.translationCacheBytes() == Int64("译文".utf8.count))

      try store.clearTranslationCache()

      #expect(store.translationCacheBytes() == 0)
      #expect(store.cachedTranslation(for: key) == nil)
      #expect(!FileManager.default.fileExists(atPath: store.root.appending(path: ".translation-cache").path))
    }
  }
}
