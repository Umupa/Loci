import Foundation
import LociModel
import LociStore
import Synchronization
import Testing

@testable import LociHost

struct TranslationCacheTests {
  @Test func endpointTrailingSlashesAndCasingShareTheSameCacheEntry() async throws {
    let place = Place()
    defer { place.remove() }
    let cache = TranslationCache(store: place.store)
    let calls = Mutex(0)

    let first = try await cache.translate(
      ["Hello", "World"],
      keyedBy: ["model", "openAI", "https://API.Example.com/v1///", "gpt-5", "zh-Hans"]
    ) { inputs in
      calls.withLock { $0 += 1 }
      return inputs.map { "译:" + $0 }
    }
    let second = try await cache.translate(
      ["Hello", "World"],
      keyedBy: ["model", "openAI", "https://api.example.com/v1", "gpt-5", "zh-Hans"]
    ) { inputs in
      calls.withLock { $0 += 1 }
      return inputs.map { "other:" + $0 }
    }

    #expect(first == ["译:Hello", "译:World"])
    #expect(second == first)
    #expect(calls.withLock { $0 } == 1)
    #expect(await cache.bytes() > 0)
  }

  @Test func concurrentRequestsForOverlappingSentencesShareOneInFlightCall() async throws {
    let place = Place()
    defer { place.remove() }
    let cache = TranslationCache(store: place.store)
    let calls = Mutex(0)
    let gate = AsyncStream.makeStream(of: Void.self)
    let started = AsyncStream.makeStream(of: Void.self)

    let identity = ["model", "openAI", "https://api.example.com/v1", "gpt-5", "zh-Hans"]
    async let first = cache.translate(["shared", "only-one"], keyedBy: identity) { inputs in
      let count = calls.withLock { value in
        value += 1
        return value
      }
      if count == 1 {
        started.continuation.yield()
        for await _ in gate.stream { break }
      }
      return inputs.map { "zh:" + $0 }
    }
    for await _ in started.stream { break }
    async let second = cache.translate(["shared", "only-two"], keyedBy: identity) { inputs in
      calls.withLock { $0 += 1 }
      return inputs.map { "zh:" + $0 }
    }
    try await Task.sleep(for: .milliseconds(20))
    gate.continuation.yield()

    let (one, two) = try await (first, second)
    #expect(one == ["zh:shared", "zh:only-one"])
    #expect(two == ["zh:shared", "zh:only-two"])
    #expect(calls.withLock { $0 } == 2)
  }

  @Test func clearDropsCachedBytesAndForcesRecomputation() async throws {
    let place = Place()
    defer { place.remove() }
    let cache = TranslationCache(store: place.store)
    let calls = Mutex(0)
    let identity = ["model", "openAI", "https://api.example.com/v1", "gpt-5", "zh-Hans"]

    _ = try await cache.translate(["alpha"], keyedBy: identity) { inputs in
      calls.withLock { $0 += 1 }
      return inputs.map { "1:" + $0 }
    }
    #expect(await cache.bytes() > 0)

    try await cache.clear()
    #expect(await cache.bytes() == 0)

    let again = try await cache.translate(["alpha"], keyedBy: identity) { inputs in
      calls.withLock { $0 += 1 }
      return inputs.map { "2:" + $0 }
    }
    #expect(again == ["2:alpha"])
    #expect(calls.withLock { $0 } == 2)
  }
}
