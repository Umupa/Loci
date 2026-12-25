import Foundation
import LociModel
import Synchronization

/// Streams segment 0 on the initial `GET` request; splits into parallel range mode when the server advertises
/// `Accept-Ranges: bytes` and a large `Content-Length`, or finishes the single stream without extra round-trips.
final class InitialStreamWriter: NSObject, URLSessionDataDelegate, Sendable {
  enum Decision: Sendable {
    case singleStream
    case split(response: HTTPURLResponse, targetURL: URL?, pool: RangePool)
  }

  private struct State {
    var task: URLSessionDataTask?
    var file: FileHandle?
    var buffer = Data()
    var written: Int64 = 0
    var total: Int64?
    var limit: Int64?
    var pool: RangePool?
    var coalescer = ProgressCoalescer()
    var reachedLimit = false
    var outcome: PartOutcome?
    var decision: CheckedContinuation<Decision, Never>?
    var decided = false
    var finished: CheckedContinuation<PartOutcome, Never>?
    var completedOutcome: PartOutcome?
  }

  private let part: URL
  private let config: SystemNetwork.ParallelConfiguration
  private let progress: @Sendable (Fraction?) -> Void
  private let state: Mutex<State>

  init(part: URL, config: SystemNetwork.ParallelConfiguration, progress: @escaping @Sendable (Fraction?) -> Void) {
    self.part = part
    self.config = config
    self.progress = progress
    var initial = State()
    initial.buffer.reserveCapacity(PartWriter.bufferCapacity)
    state = Mutex(initial)
  }

  func start(_ request: URLRequest, on session: URLSession) async -> Decision {
    let task = session.dataTask(with: request)
    task.delegate = self
    return await withCheckedContinuation { continuation in
      state.withLock {
        $0.task = task
        $0.decision = continuation
      }
      task.resume()
    }
  }

  func waitForCompletion() async -> PartOutcome {
    await withCheckedContinuation { continuation in
      let already: PartOutcome? = state.withLock { current in
        if let done = current.completedOutcome { return done }
        current.finished = continuation
        return nil
      }
      if let already { continuation.resume(returning: already) }
    }
  }

  func cancel() {
    let task = state.withLock { $0.task }
    task?.cancel()
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse
  ) async -> URLSession.ResponseDisposition {
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
      resumeDecision(.singleStream)
      return .allow
    }
    let validator = PartFile.extractValidator(from: http)
    if http.statusCode == 200, ParallelPartDownloader.acceptsByteRanges(http),
      let total = ParallelPartDownloader.totalLength(of: http)
    {
      let segments = ParallelPartDownloader.makeSegments(total: total, config: config)
      if segments.count >= 2 {
        do {
          try Data().write(to: part)
          let file = try FileHandle(forWritingTo: part)
          try file.truncate(atOffset: UInt64(total))
          try file.seek(toOffset: 0)
          let ranges = PartRanges(total: total, validator: validator, segments: segments)
          PartFile.saveRanges(ranges, for: part)
          let pool = RangePool(part: part, ranges: ranges, progress: progress)
          state.withLock {
            $0.file = file
            $0.total = total
            $0.limit = segments[0].end
            $0.pool = pool
          }
          resumeDecision(.split(response: http, targetURL: http.url, pool: pool))
          return .allow
        } catch {
          state.withLock { $0.outcome = .failed(error) }
          resumeDecision(.singleStream)
          return .cancel
        }
      }
    }
    do {
      try Data().write(to: part)
      let file = try FileHandle(forWritingTo: part)
      PartFile.saveValidator(validator, for: part)
      let expected = response.expectedContentLength
      state.withLock {
        $0.file = file
        $0.total = expected > 0 ? expected : nil
      }
      resumeDecision(.singleStream)
      return .allow
    } catch {
      state.withLock { $0.outcome = .failed(error) }
      resumeDecision(.singleStream)
      return .cancel
    }
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    let now = ContinuousClock.now
    let action:
      (buffered: Int64, flushed: Int64, failedWrite: Bool, pool: RangePool?, singleShare: Fraction??, stop: Bool) =
        state.withLock { s in
          guard let file = s.file, !s.reachedLimit else { return (0, 0, false, nil, .none, false) }
          let allowed: Data
          if let limit = s.limit {
            let remaining = max(0, limit - s.written)
            guard remaining > 0 else { return (0, 0, false, nil, .none, true) }
            allowed = Int64(data.count) > remaining ? data.prefix(Int(remaining)) : data
          } else {
            allowed = data
          }
          let added = Int64(allowed.count)
          s.buffer.append(allowed)
          let hitLimit = s.limit.map { s.written + added >= $0 } ?? false
          var flushed: Int64 = 0
          if s.buffer.count >= PartWriter.bufferCapacity || hitLimit {
            do {
              flushed = Int64(s.buffer.count)
              try file.write(contentsOf: s.buffer)
              s.buffer.removeAll(keepingCapacity: !hitLimit)
            } catch {
              s.outcome = .failed(error)
              return (0, 0, true, s.pool, .none, true)
            }
          }
          s.written += added
          if hitLimit, let response = dataTask.response {
            s.reachedLimit = true
            s.outcome = .finished(response)
          }
          if let pool = s.pool {
            return (added, flushed, false, pool, .none, hitLimit)
          }
          let share = s.coalescer.nextReport(written: s.written, total: s.total, now: now)
          return (0, 0, false, nil, share, false)
        }
    if let pool = action.pool {
      if action.failedWrite {
        pool.discardBuffered(at: 0)
      } else {
        if action.buffered > 0 { pool.recordBuffered(at: 0, added: action.buffered) }
        if action.flushed > 0 { pool.recordFlushed(at: 0, flushed: action.flushed) }
      }
    }
    if let share = action.singleShare { progress(share) }
    if action.stop { dataTask.cancel() }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
    resumeDecision(.singleStream)
    let (continuation, outcome, flushedBytes, failedFlush, pool, finalShare) = state.withLock { s in
      var flushError: (any Error)?
      var flushedCount: Int64 = 0
      if let file = s.file, !s.buffer.isEmpty {
        do {
          flushedCount = Int64(s.buffer.count)
          try file.write(contentsOf: s.buffer)
          s.buffer.removeAll(keepingCapacity: false)
        } catch {
          flushError = error
        }
      }
      try? s.file?.close()
      s.file = nil
      var outcome: PartOutcome =
        s.outcome ?? flushError.map(PartOutcome.failed) ?? error.map(PartOutcome.failed)
        ?? task.response.map(PartOutcome.finished) ?? .failed(URLError(.badServerResponse))
      if case .finished = outcome, let limit = s.limit, s.written < limit {
        outcome = .failed(URLError(.networkConnectionLost))
      }
      let finalShare: Fraction? =
        if s.pool == nil, case .finished = outcome {
          s.coalescer.finalReport(written: s.written, total: s.total)
        } else {
          nil
        }
      s.completedOutcome = outcome
      let continuation = s.finished
      s.finished = nil
      return (continuation, outcome, flushedCount, flushError != nil, s.pool, finalShare)
    }
    if let pool {
      if !failedFlush, flushedBytes > 0 { pool.recordFlushed(at: 0, flushed: flushedBytes) }
      pool.discardBuffered(at: 0)
    }
    if let finalShare { progress(finalShare) }
    continuation?.resume(returning: outcome)
  }

  private func resumeDecision(_ value: Decision) {
    let continuation: CheckedContinuation<Decision, Never>? = state.withLock { s in
      guard !s.decided else { return nil }
      s.decided = true
      let pending = s.decision
      s.decision = nil
      return pending
    }
    continuation?.resume(returning: value)
  }
}

/// Downloads a single `[startOffset, endOffset)` range into its exact file offset through a 512 KB buffer.
final class RangeSegmentWriter: NSObject, URLSessionDataDelegate, Sendable {
  private struct State {
    var file: FileHandle?
    var buffer = Data()
    var written: Int64 = 0
    var response: HTTPURLResponse?
    var outcome: RangePool.WorkersOutcome?
    var finished: CheckedContinuation<RangePool.WorkersOutcome, Never>?
  }

  private let part: URL
  private let index: Int
  private let startOffset: Int64
  private let endOffset: Int64
  private let total: Int64
  private let pool: RangePool
  private let state: Mutex<State>

  init(part: URL, index: Int, startOffset: Int64, endOffset: Int64, total: Int64, pool: RangePool) {
    self.part = part
    self.index = index
    self.startOffset = startOffset
    self.endOffset = endOffset
    self.total = total
    self.pool = pool
    var initial = State()
    initial.buffer.reserveCapacity(PartWriter.bufferCapacity)
    state = Mutex(initial)
  }

  func run(_ request: URLRequest, on session: URLSession) async -> RangePool.WorkersOutcome {
    let task = session.dataTask(with: request)
    task.delegate = self
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        state.withLock { $0.finished = continuation }
        task.resume()
      }
    } onCancel: {
      task.cancel()
    }
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse
  ) async -> URLSession.ResponseDisposition {
    guard let http = response as? HTTPURLResponse else {
      state.withLock { $0.outcome = .failed(URLError(.badServerResponse)) }
      return .cancel
    }
    if http.statusCode == 200 || http.statusCode == 416 {
      state.withLock { $0.outcome = .rangeRejected }
      return .cancel
    }
    guard http.statusCode == 206 else {
      state.withLock { $0.outcome = .httpStatus(http) }
      return .cancel
    }
    guard let range = PartFile.contentRange(of: http),
      range.start == startOffset,
      range.total == nil || range.total == total
    else {
      state.withLock { $0.outcome = .rangeRejected }
      return .cancel
    }
    do {
      let file = try FileHandle(forWritingTo: part)
      try file.seek(toOffset: UInt64(startOffset))
      state.withLock {
        $0.file = file
        $0.response = http
      }
      return .allow
    } catch {
      state.withLock { $0.outcome = .failed(error) }
      return .cancel
    }
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    let expectedLength = endOffset - startOffset
    let result: (buffered: Int64, flushed: Int64, failedWrite: Bool, cancel: Bool) = state.withLock { s in
      guard let file = s.file else { return (0, 0, false, false) }
      let remaining = max(0, expectedLength - s.written)
      guard remaining > 0 else { return (0, 0, false, true) }
      let slice = Int64(data.count) > remaining ? data.prefix(Int(remaining)) : data
      let added = Int64(slice.count)
      s.buffer.append(slice)
      var flushed: Int64 = 0
      if s.buffer.count >= PartWriter.bufferCapacity {
        do {
          flushed = Int64(s.buffer.count)
          try file.write(contentsOf: s.buffer)
          s.buffer.removeAll(keepingCapacity: true)
        } catch {
          s.outcome = .failed(error)
          return (0, 0, true, true)
        }
      }
      s.written += added
      return (added, flushed, false, false)
    }
    if result.failedWrite {
      pool.discardBuffered(at: index)
    } else {
      if result.buffered > 0 { pool.recordBuffered(at: index, added: result.buffered) }
      if result.flushed > 0 { pool.recordFlushed(at: index, flushed: result.flushed) }
    }
    if result.cancel { dataTask.cancel() }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
    let expectedLength = endOffset - startOffset
    let (continuation, outcome, flushed, failedFlush) = state.withLock { s in
      var flushError: (any Error)?
      var flushedBytes: Int64 = 0
      if let file = s.file, !s.buffer.isEmpty {
        do {
          flushedBytes = Int64(s.buffer.count)
          try file.write(contentsOf: s.buffer)
          s.buffer.removeAll(keepingCapacity: false)
        } catch {
          flushError = error
        }
      }
      try? s.file?.close()
      s.file = nil
      let outcome: RangePool.WorkersOutcome
      if let preset = s.outcome {
        outcome = preset
      } else if let flushError {
        outcome = .failed(flushError)
      } else if let error {
        outcome = .failed(error)
      } else if s.written < expectedLength {
        outcome = .failed(URLError(.networkConnectionLost))
      } else if let http = s.response {
        outcome = .completed(http)
      } else {
        outcome = .failed(URLError(.badServerResponse))
      }
      let continuation = s.finished
      s.finished = nil
      return (continuation, outcome, flushedBytes, flushError != nil)
    }
    if !failedFlush, flushed > 0 { pool.recordFlushed(at: index, flushed: flushed) }
    pool.discardBuffered(at: index)
    continuation?.resume(returning: outcome)
  }
}
