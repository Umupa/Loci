import Foundation
import LociModel
import Synchronization

/// Multi-connection HTTP byte-range downloader that probes range capability on the initial `GET` stream
/// without an extra `HEAD` round-trip, splits large files into disjoint segments written directly to their
/// disk offsets, persists per-segment resume offsets, and falls back cleanly when ranges are not honored.
enum ParallelPartDownloader {
  static func startFresh(
    _ request: URLRequest, part: URL, stall: Duration, config: SystemNetwork.ParallelConfiguration,
    session: URLSession, progress: @escaping @Sendable (Fraction?) -> Void
  ) async -> PartOutcome {
    var asked = request
    asked.timeoutInterval = stall.timeInterval
    let initial = InitialStreamWriter(part: part, config: config, progress: progress)
    let outcome = await withTaskCancellationHandler {
      let decision = await initial.start(asked, on: session)
      switch decision {
      case .singleStream:
        return await initial.waitForCompletion()
      case .split(let response, let targetURL, let pool):
        let workerURL = resolvedWorkerURL(original: request, resolved: targetURL)
        async let firstOutcome = initial.waitForCompletion()
        async let workersOutcome = pool.runWorkers(
          baseRequest: request, targetURL: workerURL, skipFirstSegment: true,
          maxConnections: max(1, config.maxConnections - 1), stall: stall, session: session,
          onAbortInitial: { initial.cancel() })
        let (first, rest) = await (firstOutcome, workersOutcome)
        return pool.combine(initial: first, workers: rest, response: response)
      }
    } onCancel: {
      initial.cancel()
    }
    if case .wrongRange = outcome, !Task.isCancelled {
      PartFile.saveRanges(nil, for: part)
      return await PartWriter(part: part, had: 0, progress: progress).run(asked, on: session)
    }
    return outcome
  }

  static func resume(
    _ request: URLRequest, part: URL, ranges: PartRanges, stall: Duration,
    config: SystemNetwork.ParallelConfiguration, session: URLSession,
    progress: @escaping @Sendable (Fraction?) -> Void
  ) async -> PartOutcome {
    if ranges.isComplete {
      PartFile.saveValidator(ranges.validator, for: part)
      progress(Fraction(1.0))
      if let url = request.url,
        let ok = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)
      {
        return .finished(ok)
      }
      return .failed(URLError(.badServerResponse))
    }
    let pool = RangePool(part: part, ranges: ranges, progress: progress)
    let workers = await pool.runWorkers(
      baseRequest: request, targetURL: request.url, skipFirstSegment: false,
      maxConnections: config.maxConnections, stall: stall, session: session, onAbortInitial: {})
    switch workers {
    case .completed(let response):
      guard pool.isComplete else {
        pool.persistRanges()
        return .failed(URLError(.networkConnectionLost))
      }
      PartFile.saveValidator(ranges.validator, for: part)
      pool.emitFinalProgress()
      return .finished(response)
    case .rangeRejected:
      return .wrongRange
    case .httpStatus(let response):
      pool.persistRanges()
      return .finished(response)
    case .failed(let error):
      pool.persistRanges()
      return .failed(error)
    }
  }

  static func makeSegments(total: Int64, config: SystemNetwork.ParallelConfiguration) -> [PartSegment] {
    guard total >= config.minimumParallelBytes, config.maxConnections > 1 else { return [] }
    let ideal = (total + Int64(config.maxConnections) - 1) / Int64(config.maxConnections)
    let span = min(config.maximumSegmentBytes, max(config.minimumSegmentBytes, ideal))
    guard span > 0, total > span else { return [] }
    var segments: [PartSegment] = []
    var cursor: Int64 = 0
    while cursor < total {
      let end = min(cursor + span, total)
      segments.append(PartSegment(start: cursor, end: end, written: 0))
      cursor = end
    }
    return segments
  }

  static func acceptsByteRanges(_ response: HTTPURLResponse) -> Bool {
    guard let value = response.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased() else { return false }
    return value.contains("bytes")
  }

  static func totalLength(of response: HTTPURLResponse) -> Int64? {
    let expected = response.expectedContentLength
    if expected > 0 { return expected }
    guard let raw = response.value(forHTTPHeaderField: "Content-Length")?.trimmingCharacters(in: .whitespaces),
      let parsed = Int64(raw), parsed > 0
    else { return nil }
    return parsed
  }

  private static func resolvedWorkerURL(original: URLRequest, resolved: URL?) -> URL? {
    guard let resolved else { return original.url }
    if original.value(forHTTPHeaderField: "Authorization") != nil,
      resolved.host()?.lowercased() != original.url?.host()?.lowercased()
    {
      return original.url
    }
    return resolved
  }
}

/// Coordinates disk-flushed segment offsets, buffered live progress, and `.meta` persistence across workers.
final class RangePool: Sendable {
  enum WorkersOutcome: Sendable {
    case completed(HTTPURLResponse)
    case rangeRejected
    case httpStatus(HTTPURLResponse)
    case failed(any Error)
  }

  private struct State {
    var ranges: PartRanges
    var buffered: [Int64]
    var coalescer = ProgressCoalescer()
  }

  let part: URL
  private let progress: @Sendable (Fraction?) -> Void
  private let state: Mutex<State>

  init(part: URL, ranges: PartRanges, progress: @escaping @Sendable (Fraction?) -> Void) {
    self.part = part
    self.progress = progress
    state = Mutex(State(ranges: ranges, buffered: Array(repeating: 0, count: ranges.segments.count)))
  }

  var isComplete: Bool {
    state.withLock { $0.ranges.isComplete }
  }

  func segment(at index: Int) -> PartSegment {
    state.withLock { $0.ranges.segments[index] }
  }

  func pendingIndices(skipFirst: Bool) -> [Int] {
    state.withLock { current in
      current.ranges.segments.indices.filter { index in
        (!skipFirst || index > 0) && !current.ranges.segments[index].isComplete
      }
    }
  }

  func recordBuffered(at index: Int, added: Int64) {
    guard added > 0 else { return }
    let now = ContinuousClock.now
    let share: Fraction?? = state.withLock { current in
      current.buffered[index] += added
      let live = min(current.ranges.total, current.ranges.completedBytes + current.buffered.reduce(0, +))
      return current.coalescer.nextReport(written: live, total: current.ranges.total, now: now)
    }
    if let share { progress(share) }
  }

  func recordFlushed(at index: Int, flushed: Int64) {
    guard flushed > 0 else { return }
    let now = ContinuousClock.now
    let share: Fraction?? = state.withLock { current in
      let length = current.ranges.segments[index].length
      current.ranges.segments[index].written = min(length, current.ranges.segments[index].written + flushed)
      current.buffered[index] = max(0, current.buffered[index] - flushed)
      let live = min(current.ranges.total, current.ranges.completedBytes + current.buffered.reduce(0, +))
      return current.coalescer.nextReport(written: live, total: current.ranges.total, now: now)
    }
    if let share { progress(share) }
  }

  func discardBuffered(at index: Int) {
    state.withLock { $0.buffered[index] = 0 }
  }

  func persistRanges() {
    let snapshot = state.withLock { $0.ranges }
    PartFile.saveRanges(snapshot, for: part)
  }

  func emitFinalProgress() {
    let final = state.withLock { current in
      current.coalescer.finalReport(written: current.ranges.completedBytes, total: current.ranges.total)
    }
    if let final { progress(final) }
  }

  func combine(initial: PartOutcome, workers: WorkersOutcome, response: HTTPURLResponse) -> PartOutcome {
    if case .rangeRejected = workers { return .wrongRange }
    if case .httpStatus(let statusResponse) = workers {
      persistRanges()
      return .finished(statusResponse)
    }
    if case .failed(let workerError) = workers {
      persistRanges()
      return .failed(workerError)
    }
    switch initial {
    case .finished:
      guard isComplete else {
        persistRanges()
        return .failed(URLError(.networkConnectionLost))
      }
      let validator = state.withLock { $0.ranges.validator }
      PartFile.saveValidator(validator, for: part)
      emitFinalProgress()
      return .finished(response)
    case .wrongRange:
      return .wrongRange
    case .failed(let error):
      persistRanges()
      return .failed(error)
    }
  }

  func runWorkers(
    baseRequest: URLRequest, targetURL: URL?, skipFirstSegment: Bool, maxConnections: Int, stall: Duration,
    session: URLSession, onAbortInitial: @Sendable () -> Void
  ) async -> WorkersOutcome {
    let indices = pendingIndices(skipFirst: skipFirstSegment)
    guard !indices.isEmpty else {
      if let url = targetURL ?? baseRequest.url,
        let ok = HTTPURLResponse(url: url, statusCode: 206, httpVersion: "HTTP/1.1", headerFields: nil)
      {
        return .completed(ok)
      }
      return .failed(URLError(.badServerResponse))
    }
    let validator = state.withLock { $0.ranges.validator }
    let total = state.withLock { $0.ranges.total }
    return await withTaskGroup(of: WorkersOutcome.self) { group in
      var iterator = indices.makeIterator()
      let width = min(max(1, maxConnections), indices.count)
      for _ in 0..<width {
        if let index = iterator.next() {
          addWorker(
            index: index, into: &group, baseRequest: baseRequest, targetURL: targetURL,
            validator: validator, total: total, stall: stall, session: session)
        }
      }
      var lastResponse: HTTPURLResponse?
      while let result = await group.next() {
        switch result {
        case .completed(let http):
          lastResponse = http
          if let nextIndex = iterator.next() {
            addWorker(
              index: nextIndex, into: &group, baseRequest: baseRequest, targetURL: targetURL,
              validator: validator, total: total, stall: stall, session: session)
          }
        case .rangeRejected, .httpStatus, .failed:
          onAbortInitial()
          group.cancelAll()
          return result
        }
      }
      if let lastResponse { return .completed(lastResponse) }
      return .failed(URLError(.badServerResponse))
    }
  }

  private func addWorker(
    index: Int, into group: inout TaskGroup<WorkersOutcome>, baseRequest: URLRequest, targetURL: URL?,
    validator: String?, total: Int64, stall: Duration, session: URLSession
  ) {
    let current = segment(at: index)
    var asked = baseRequest
    if let targetURL { asked.url = targetURL }
    asked.timeoutInterval = stall.timeInterval
    asked.setValue("bytes=\(current.nextOffset)-\(current.end - 1)", forHTTPHeaderField: "Range")
    if let validator { asked.setValue(validator, forHTTPHeaderField: "If-Range") }
    let part = part
    group.addTask {
      let writer = RangeSegmentWriter(
        part: part, index: index, startOffset: current.nextOffset, endOffset: current.end, total: total, pool: self)
      return await writer.run(asked, on: session)
    }
  }
}
