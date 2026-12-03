import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociReaderKit

/// IP-S50: a chunk read through the relay that fails on the way is read again before the episode gives up.
@MainActor
struct MediaChunksTests {
  /// Reads that fail with the scripted errors first, then answer; the waits between tries are recorded, not slept.
  final class Flaky: Sendable {
    let failures: Mutex<[HostError]>
    let tries = Mutex(0)
    let waited = Mutex<[Duration]>([])

    init(_ failures: [HostError]) {
      self.failures = Mutex(failures)
    }

    @MainActor func chunks() -> MediaChunks {
      let wait: @Sendable (Duration) async -> Void = { [self] duration in waited.withLock { $0.append(duration) } }
      return MediaChunks(size: 4, byteCount: 8, wait: wait) { [self] _, length throws(HostError) in
        tries.withLock { $0 += 1 }
        if let failure = failures.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) { throw failure }
        return Data(repeating: 7, count: length)
      }
    }
  }

  @Test func aChunkThatFailsOnceIsReadAgain() async throws {
    let flaky = Flaky([.offline])

    let chunk = try await flaky.chunks().chunk(0, readingAheadTo: 0)

    #expect(chunk == Data(repeating: 7, count: 4))
    #expect(flaky.tries.withLock { $0 } == 2)
  }

  @Test func aChunkGivesUpAfterThreeMoreTries() async {
    let flaky = Flaky(Array(repeating: .offline, count: 5))

    await #expect(throws: HostError.offline) { try await flaky.chunks().chunk(0, readingAheadTo: 0) }
    #expect(flaky.tries.withLock { $0 } == 4)
  }

  @Test func eachTryWaitsLongerThanTheOneBefore() async {
    let flaky = Flaky(Array(repeating: .storage("timed out"), count: 5))

    _ = try? await flaky.chunks().chunk(0, readingAheadTo: 0)

    #expect(flaky.waited.withLock { $0 } == MediaChunks.waits)
    #expect(MediaChunks.waits == MediaChunks.waits.sorted())
  }

  @Test func aFileTheMacDoesNotHaveIsNotReadAgain() async {
    let flaky = Flaky([.notFound("media")])

    await #expect(throws: HostError.notFound("media")) { try await flaky.chunks().chunk(0, readingAheadTo: 0) }
    #expect(flaky.tries.withLock { $0 } == 1)
    #expect(flaky.waited.withLock { $0 }.isEmpty)
  }
}
