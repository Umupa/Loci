import Foundation
import LociModel

/// The bytes of media on another Mac in whole chunks, cached in a bounded in-memory LRU and prefetched in a
/// parallel sliding window ahead of playback. For MP4/M4A/MOV containers, both opening chunks and tail `moov`
/// atom chunks are prefetched concurrently so `AVPlayer` can parse container tables and start playback in a
/// single round-trip instead of serial probes.
actor MediaChunks {
  /// Base number of chunks read in parallel from the current playback point.
  static let ahead = 3
  /// Maximum adaptive parallel read-ahead window during sustained sequential playback.
  static let maxAhead = 6
  /// Minimum chunk count kept in memory even for very large video chunks.
  static let kept = 8
  /// Default in-memory LRU cache budget per open media asset (32 MiB).
  static let defaultCacheBytes = 32 * 1024 * 1024
  /// Retry backoff delays for transient transport errors (`IP-S50`).
  static let waits: [Duration] = [.milliseconds(500), .seconds(1), .seconds(2)]

  private static let isoContainerExtensions: Set<String> = [
    "mp4", "m4a", "m4b", "m4v", "mov", "3gp", "qt",
  ]

  private let size: Int
  private let byteCount: Int64
  private let totalChunks: Int
  private let maxChunks: Int
  private let prefetchesTail: Bool
  private let wait: @Sendable (Duration) async -> Void
  private let read: @Sendable (Int64, Int) async throws(HostError) -> Data

  private var cached: [Int: Data] = [:]
  private var inFlight: [Int: Task<Result<Data, HostError>, Never>] = [:]
  private var activeDemand: [Int: Int] = [:]
  private var lruOrder: [Int] = []
  private var pinned: Set<Int> = []
  private var lastStreamedIndex: Int?
  private var sequentialStreak = 0
  private var inspectedHeadContainer = false

  init(
    size: Int, byteCount: Int64, fileExtension: String = "", maxChunks: Int? = nil,
    wait: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) },
    read: @escaping @Sendable (Int64, Int) async throws(HostError) -> Data
  ) {
    let chunkSize = max(1, size)
    self.size = chunkSize
    self.byteCount = max(0, byteCount)
    self.totalChunks = byteCount > 0 ? Int((byteCount + Int64(chunkSize) - 1) / Int64(chunkSize)) : 0
    if let maxChunks {
      self.maxChunks = max(1, maxChunks)
    } else {
      self.maxChunks = max(Self.kept, Self.defaultCacheBytes / chunkSize)
    }
    self.prefetchesTail = Self.isoContainerExtensions.contains(fileExtension.lowercased())
    self.wait = wait
    self.read = read
  }

  /// Whether a read that failed this way may succeed if retried.
  static func passes(_ error: HostError) -> Bool {
    switch error {
    case .offline, .storage: true
    case .notFound, .alreadyExists, .invalidFile, .invalidRequest, .olderMac, .unsupportedBook: false
    }
  }

  /// The chunks a range of bytes falls in; `nil` for an empty range.
  static func covering(from start: Int64, to end: Int64, size: Int) -> ClosedRange<Int>? {
    guard end > start, size > 0 else { return nil }
    return Int(start / Int64(size))...Int((end - 1) / Int64(size))
  }

  /// Starts reading opening chunks—and for MP4/M4A/MOV containers, the tail chunk(s) holding trailing `moov`
  /// sample tables—in parallel before the player issues its first resource request.
  func prefetchInitial() {
    guard totalChunks > 0 else { return }
    pinned.insert(0)
    let headUpper = min(totalChunks, Self.ahead)
    for index in 0..<headUpper {
      start(index)
    }
    guard prefetchesTail, totalChunks > headUpper else { return }
    let lastIndex = totalChunks - 1
    pinned.insert(lastIndex)
    start(lastIndex)
    let tailBytes = byteCount - Int64(lastIndex) * Int64(size)
    let tailThreshold = Int64(min(size / 4, 128 * 1024))
    if tailBytes < tailThreshold, lastIndex - 1 >= headUpper {
      pinned.insert(lastIndex - 1)
      start(lastIndex - 1)
    }
  }

  /// Returns `index` from the LRU cache in 0ms when present, or awaits its read while prefetching up to `last`.
  func chunk(_ index: Int, readingAheadTo last: Int) async throws(HostError) -> Data {
    guard index >= 0, index < totalChunks else { throw .notFound("chunk \(index)") }
    let upper = min(totalChunks - 1, max(index, min(last, index + Self.maxAhead - 1)))
    for ahead in index...upper {
      start(ahead)
    }
    return try await resolve(index)
  }

  /// Streaming entrypoint used by `RangedMedia`: adapts the parallel sliding read-ahead window to sequential
  /// playback velocity and cancels stale speculative prefetches immediately when the user scrubs elsewhere.
  func streamChunk(_ index: Int, requestedEnd last: Int, isProbe: Bool) async throws(HostError) -> Data {
    guard index >= 0, index < totalChunks else { throw .notFound("chunk \(index)") }
    if isProbe || (pinned.contains(index) && index > 0) {
      start(index)
      return try await resolve(index)
    }
    let window: Int
    if let previous = lastStreamedIndex {
      if index < previous - 1 || index > previous + Self.maxAhead {
        sequentialStreak = 1
        let keepLower = max(0, index - 1)
        let keepUpper = min(totalChunks - 1, index + Self.maxAhead)
        cancelSpeculativeOutside(keepLower...keepUpper)
      } else if index > previous {
        sequentialStreak = min(12, sequentialStreak + 1)
      }
    } else {
      sequentialStreak = 1
    }
    lastStreamedIndex = index
    window = min(Self.maxAhead, Self.ahead + sequentialStreak / 2)
    let aheadEnd = min(totalChunks - 1, max(last, index + window - 1))
    for ahead in index...aheadEnd {
      start(ahead)
    }
    return try await resolve(index)
  }

  /// Whether `index` is already resident in the in-memory LRU cache.
  func isCached(_ index: Int) -> Bool {
    cached[index] != nil
  }

  /// Number of chunks currently resident in the in-memory LRU cache.
  var cachedCount: Int {
    cached.count
  }

  /// Starts reading `index` unless it is already cached or in flight.
  func start(_ index: Int) {
    let offset = Int64(index) * Int64(size)
    guard index >= 0, offset < byteCount, cached[index] == nil, inFlight[index] == nil else { return }
    let length = Int(min(Int64(size), byteCount - offset))
    let read = read
    let wait = wait
    inFlight[index] = Task { () -> Result<Data, HostError> in
      var waits = Self.waits[...]
      while true {
        do throws(HostError) {
          return .success(try await read(offset, length))
        } catch {
          guard Self.passes(error), !Task.isCancelled, let next = waits.popFirst() else {
            return .failure(error)
          }
          await wait(next)
        }
      }
    }
  }

  /// Drops a failed or invalidated chunk so the next request fetches it fresh.
  func forget(_ index: Int) {
    inFlight.removeValue(forKey: index)?.cancel()
    cached.removeValue(forKey: index)
    lruOrder.removeAll { $0 == index }
  }

  private func resolve(_ index: Int) async throws(HostError) -> Data {
    if let hit = cached[index] {
      touchLRU(index)
      return hit
    }
    guard let task = inFlight[index] else {
      start(index)
      guard let started = inFlight[index] else { throw .notFound("chunk \(index)") }
      return try await awaitInFlight(started, at: index)
    }
    return try await awaitInFlight(task, at: index)
  }

  private func awaitInFlight(_ task: Task<Result<Data, HostError>, Never>, at index: Int) async throws(HostError)
    -> Data
  {
    activeDemand[index, default: 0] += 1
    defer {
      let remaining = (activeDemand[index] ?? 1) - 1
      if remaining <= 0 {
        activeDemand.removeValue(forKey: index)
      } else {
        activeDemand[index] = remaining
      }
    }
    let result = await task.value
    switch result {
    case .success(let bytes):
      if inFlight[index] == task {
        inFlight.removeValue(forKey: index)
      }
      storeInCache(bytes, at: index)
      if index == 0, prefetchesTail, !inspectedHeadContainer {
        inspectedHeadContainer = true
        prefetchTrailingMoovIfDetected(in: bytes)
      }
      return bytes
    case .failure(let error):
      if inFlight[index] == task {
        inFlight.removeValue(forKey: index)
      }
      throw error
    }
  }

  private func storeInCache(_ bytes: Data, at index: Int) {
    cached[index] = bytes
    touchLRU(index)
    evictIfNeeded()
  }

  private func touchLRU(_ index: Int) {
    if let existing = lruOrder.firstIndex(of: index) {
      lruOrder.remove(at: existing)
    }
    lruOrder.append(index)
  }

  private func evictIfNeeded() {
    while cached.count > maxChunks {
      if let victimPos = lruOrder.firstIndex(where: { !pinned.contains($0) }) {
        let victim = lruOrder.remove(at: victimPos)
        cached.removeValue(forKey: victim)
      } else if !lruOrder.isEmpty {
        let victim = lruOrder.removeFirst()
        cached.removeValue(forKey: victim)
      } else {
        break
      }
    }
  }

  private func cancelSpeculativeOutside(_ keep: ClosedRange<Int>) {
    let candidates = Array(inFlight.keys)
    for index in candidates where !keep.contains(index) && !pinned.contains(index) && (activeDemand[index] ?? 0) == 0 {
      inFlight.removeValue(forKey: index)?.cancel()
    }
  }

  /// Scans top-level ISO-BMFF boxes in chunk 0 (`ftyp`, `mdat`, `moov`). When `mdat` precedes `moov` and ends near
  /// the tail of the file, prefetches and pins the exact tail chunks where `moov` begins.
  private func prefetchTrailingMoovIfDetected(in head: Data) {
    var cursor: Int64 = 0
    let headCount = Int64(head.count)
    let base = head.startIndex
    var sawFtyp = false
    for _ in 0..<8 {
      guard cursor + 8 <= headCount else { return }
      let pos = base + Int(cursor)
      let size32 =
        UInt64(head[pos]) << 24
        | UInt64(head[pos + 1]) << 16
        | UInt64(head[pos + 2]) << 8
        | UInt64(head[pos + 3])
      let fourCC = String(decoding: head[(pos + 4)..<(pos + 8)], as: UTF8.self)
      let boxSize: Int64
      if size32 == 1 {
        guard cursor + 16 <= headCount else { return }
        let hi =
          UInt64(head[pos + 8]) << 56
          | UInt64(head[pos + 9]) << 48
          | UInt64(head[pos + 10]) << 40
          | UInt64(head[pos + 11]) << 32
        let lo =
          UInt64(head[pos + 12]) << 24
          | UInt64(head[pos + 13]) << 16
          | UInt64(head[pos + 14]) << 8
          | UInt64(head[pos + 15])
        let combined = hi | lo
        guard combined >= 16, combined <= UInt64(Int64.max) else { return }
        boxSize = Int64(combined)
      } else if size32 == 0 {
        return
      } else {
        guard size32 >= 8 else { return }
        boxSize = Int64(size32)
      }

      if fourCC == "ftyp" {
        sawFtyp = true
      } else if fourCC == "moov" {
        let moovEnd = min(byteCount, cursor + boxSize)
        if let moovRange = Self.covering(from: cursor, to: moovEnd, size: size), moovRange.count <= 8 {
          for chunkIndex in moovRange {
            pinned.insert(chunkIndex)
            start(chunkIndex)
          }
        }
        return
      } else if sawFtyp, fourCC == "mdat" {
        let afterMdat = cursor + boxSize
        if afterMdat > headCount, afterMdat < byteCount {
          let startChunk = Int(afterMdat / Int64(size))
          if totalChunks - startChunk <= 8 {
            for chunkIndex in startChunk..<totalChunks {
              pinned.insert(chunkIndex)
              start(chunkIndex)
            }
          }
        }
        return
      }
      cursor += boxSize
    }
  }
}
