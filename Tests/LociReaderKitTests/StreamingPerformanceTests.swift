import AVFoundation
import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociReaderKit

/// High-RTT relay streaming performance: parallel sliding-window read-ahead, head+tail MP4/M4A container atom
/// prefetching, 0ms bounded LRU cache hits, zero-stall scrub cancellation, and non-zero `Data` slice safety.
@Suite(.timeLimit(.minutes(1)))
struct StreamingPerformanceTests {
  @Test func adaptiveChunkSizeKeepsAudioAt512KiBAndScalesHighBitrateVideoTo1Or2MiB() {
    let podcast = MediaFileInfo(byteCount: 80 * 1024 * 1024, fileExtension: "m4a")
    let smallVideo = MediaFileInfo(byteCount: 12 * 1024 * 1024, fileExtension: "mp4")
    let mediumVideo = MediaFileInfo(byteCount: 40 * 1024 * 1024, fileExtension: "mp4")
    let largeVideo = MediaFileInfo(byteCount: 180 * 1024 * 1024, fileExtension: "mp4")

    #expect(RangedMedia.chunkSize(for: podcast) == 512 * 1024)
    #expect(RangedMedia.chunkSize(for: smallVideo) == 512 * 1024)
    #expect(RangedMedia.chunkSize(for: mediumVideo) == 1024 * 1024)
    #expect(RangedMedia.chunkSize(for: largeVideo) == 2 * 1024 * 1024)
  }

  @Test func slidingWindowParallelReadAheadEliminatesSerialRelayStallsOn100msRTT() async throws {
    let chunkSize = 64 * 1024
    let chunkCount = 6
    let rtt = Duration.milliseconds(100)
    let reads = Mutex<[Int]>([])

    let chunks = MediaChunks(size: chunkSize, byteCount: Int64(chunkSize * chunkCount), fileExtension: "mp3") {
      offset, length throws(HostError) in
      let index = Int(offset / Int64(chunkSize))
      reads.withLock { $0.append(index) }
      try? await Task.sleep(for: rtt)
      return Data(repeating: UInt8(index), count: length)
    }

    let clock = ContinuousClock()
    let started = clock.now
    await chunks.prefetchInitial()
    for index in 0..<chunkCount {
      let data = try await chunks.streamChunk(index, requestedEnd: index, isProbe: false)
      #expect(data.count == chunkSize)
      #expect(data.first == UInt8(index))
    }
    let elapsed = started.duration(to: clock.now)

    #expect(
      elapsed < .milliseconds(340),
      "6 sequential chunks over 100ms RTT took \(elapsed); serial would take >=600ms")

    let cacheStart = clock.now
    let cachedHit = try await chunks.streamChunk(2, requestedEnd: 2, isProbe: true)
    let cacheElapsed = cacheStart.duration(to: clock.now)
    #expect(cachedHit.first == 2)
    #expect(cacheElapsed < .milliseconds(15))
    #expect(reads.withLock { $0 }.count == chunkCount)
  }

  @Test func mp4WithTrailingMoovPrefetchesHeadAndTailInOneSingleRoundTrip() async throws {
    let chunkSize = 1024
    let totalBytes = chunkSize * 8
    let mdatSize = UInt32(chunkSize * 6 - 24)
    var mp4Buffer = Data(count: totalBytes)
    Self.writeBox(&mp4Buffer, at: 0, size: 24, fourCC: "ftyp")
    Self.writeBox(&mp4Buffer, at: 24, size: mdatSize, fourCC: "mdat")
    Self.writeBox(&mp4Buffer, at: chunkSize * 6, size: UInt32(chunkSize * 2), fourCC: "moov")
    let mp4 = mp4Buffer

    let rtt = Duration.milliseconds(100)
    let fetched = Mutex<Set<Int>>([])
    let chunks = MediaChunks(size: chunkSize, byteCount: Int64(totalBytes), fileExtension: "m4a") {
      offset, length throws(HostError) in
      let index = Int(offset / Int64(chunkSize))
      fetched.withLock { _ = $0.insert(index) }
      try? await Task.sleep(for: rtt)
      let start = Int(offset)
      return mp4.subdata(in: start..<(start + length))
    }

    let clock = ContinuousClock()
    let started = clock.now
    await chunks.prefetchInitial()
    let head = try await chunks.streamChunk(0, requestedEnd: 0, isProbe: true)
    let tailLast = try await chunks.streamChunk(7, requestedEnd: 7, isProbe: true)
    let firstRoundElapsed = started.duration(to: clock.now)

    #expect(head.count == chunkSize)
    #expect(tailLast.count == chunkSize)
    #expect(firstRoundElapsed < .milliseconds(220), "Head + tail took \(firstRoundElapsed) instead of ~1 RTT (100ms)")

    let tailMoovStart = try await chunks.streamChunk(6, requestedEnd: 6, isProbe: true)
    #expect(String(decoding: tailMoovStart.prefix(8).suffix(4), as: UTF8.self) == "moov")
    #expect(fetched.withLock { $0.contains(0) && $0.contains(6) && $0.contains(7) })
  }

  @Test func boundedLRUCacheRetainsPinnedHeadAndTailAndPromotesRecentlyScrubbedChunks() async throws {
    let chunkSize = 256
    let readCounts = Mutex<[Int: Int]>([:])
    let chunks = MediaChunks(size: chunkSize, byteCount: Int64(chunkSize * 10), fileExtension: "mp4", maxChunks: 5) {
      offset, length throws(HostError) in
      let index = Int(offset / Int64(chunkSize))
      readCounts.withLock { $0[index, default: 0] += 1 }
      return Data(repeating: UInt8(index), count: length)
    }

    await chunks.prefetchInitial()
    _ = try await chunks.chunk(0, readingAheadTo: 0)
    _ = try await chunks.chunk(9, readingAheadTo: 9)
    _ = try await chunks.chunk(1, readingAheadTo: 1)
    _ = try await chunks.chunk(2, readingAheadTo: 2)
    _ = try await chunks.chunk(3, readingAheadTo: 3)
    _ = try await chunks.chunk(1, readingAheadTo: 1)
    _ = try await chunks.chunk(4, readingAheadTo: 4)
    _ = try await chunks.chunk(5, readingAheadTo: 5)

    #expect(await chunks.cachedCount <= 5)
    #expect(await chunks.isCached(0))
    #expect(await chunks.isCached(9))
    #expect(await chunks.isCached(1))
    #expect(!(await chunks.isCached(2)))

    _ = try await chunks.chunk(0, readingAheadTo: 0)
    _ = try await chunks.chunk(9, readingAheadTo: 9)
    _ = try await chunks.chunk(1, readingAheadTo: 1)
    let counts = readCounts.withLock { $0 }
    #expect(counts[0] == 1)
    #expect(counts[9] == 1)
    #expect(counts[1] == 1)
  }

  @Test func userScrubCancelsStaleInFlightSpeculativePrefetchesImmediately() async throws {
    let chunkSize = 512
    let cancelled = Mutex<Set<Int>>([])
    let started = Mutex<Set<Int>>([])

    let chunks = MediaChunks(size: chunkSize, byteCount: Int64(chunkSize * 20), fileExtension: "mp3") {
      offset, length throws(HostError) in
      let index = Int(offset / Int64(chunkSize))
      started.withLock { _ = $0.insert(index) }
      if (1...4).contains(index) {
        await withTaskCancellationHandler {
          try? await Task.sleep(for: .seconds(10))
        } onCancel: {
          cancelled.withLock { _ = $0.insert(index) }
        }
        if Task.isCancelled { throw .offline }
      }
      return Data(repeating: UInt8(index), count: length)
    }

    _ = try await chunks.streamChunk(0, requestedEnd: 0, isProbe: false)
    for _ in 0..<40 {
      if started.withLock({ $0.contains(1) && $0.contains(2) }) { break }
      try? await Task.sleep(for: .milliseconds(5))
    }
    #expect(started.withLock { $0.contains(1) && $0.contains(2) })

    let scrubbed = try await chunks.streamChunk(12, requestedEnd: 12, isProbe: false)
    #expect(scrubbed.first == 12)

    for _ in 0..<40 {
      if cancelled.withLock({ $0.contains(1) && $0.contains(2) }) { break }
      try? await Task.sleep(for: .milliseconds(5))
    }
    #expect(cancelled.withLock { $0.contains(1) && $0.contains(2) })
  }

  @Test @MainActor func rangedMediaSafelySlicesWireRepliesWithNonZeroStartIndex() async throws {
    let wav = RangedMediaTests.silence(seconds: 2)
    let host = NonZeroSliceBytesHost(bytes: wav)
    let source = await PlayerSource.of(.downloaded, item: EntityID(), on: host)
    guard case .ranges(let media) = source else {
      Issue.record("expected ranges source")
      return
    }

    let duration = try await media.asset().load(.duration)
    #expect(abs(duration.seconds - 2) < 0.01)
  }

  private static func writeBox(_ data: inout Data, at offset: Int, size: UInt32, fourCC: String) {
    data[offset] = UInt8((size >> 24) & 0xFF)
    data[offset + 1] = UInt8((size >> 16) & 0xFF)
    data[offset + 2] = UInt8((size >> 8) & 0xFF)
    data[offset + 3] = UInt8(size & 0xFF)
    for (i, byte) in fourCC.utf8.prefix(4).enumerated() {
      data[offset + 4 + i] = byte
    }
  }
}

private final class NonZeroSliceBytesHost: LociModel.Host {
  let bytes: Data

  init(bytes: Data) {
    self.bytes = bytes
  }

  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
    let reply: Any
    switch command {
    case is ReadMediaFileInfo:
      reply = MediaFileInfo(byteCount: Int64(bytes.count), fileExtension: "wav")
    case let read as ReadMediaBytes:
      let start = min(Int(read.offset), bytes.count)
      let raw = bytes.subdata(in: start..<min(start + read.length, bytes.count))
      var framed = Data([1, 0, 0, 0, 7])
      framed.append(raw)
      let nonZeroSlice: Data = framed[5...]
      reply = nonZeroSlice
    default:
      throw .offline
    }
    guard let typed = reply as? C.Reply else { throw .offline }
    return typed
  }

  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> {
    AsyncStream { $0.finish() }
  }

  func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .offline }

  func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload { throw .offline }

  func localFile(_ place: LocalPlace) async -> LocalFile? { nil }
}
