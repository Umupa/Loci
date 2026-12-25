import Foundation
import LociModel
import Synchronization

/// How one request for a part of a file ended.
enum PartOutcome: Sendable {
  case finished(URLResponse)
  /// The server answered a range request with a different range.
  case wrongRange
  case failed(any Error)
}

/// One byte interval `[start, end)` within a parallel part download, and how many bytes of it are on disk.
struct PartSegment: Codable, Sendable, Equatable {
  let start: Int64
  let end: Int64
  var written: Int64

  var length: Int64 { end - start }
  var remaining: Int64 { max(0, length - written) }
  var nextOffset: Int64 { start + written }
  var isComplete: Bool { written >= length }
}

/// Resume manifest stored in `<part>.meta` while a multi-segment range download is in flight.
struct PartRanges: Codable, Sendable, Equatable {
  let total: Int64
  var validator: String?
  var segments: [PartSegment]

  var completedBytes: Int64 {
    segments.reduce(0) { $0 + min(max(0, $1.written), $1.length) }
  }

  var isComplete: Bool {
    !segments.isEmpty && segments.allSatisfy(\.isComplete)
  }
}

enum PartFile {
  static func size(of file: URL) -> Int64 {
    guard let handle = try? FileHandle(forReadingFrom: file) else { return 0 }
    defer { try? handle.close() }
    return (try? handle.seekToEnd()).map(Int64.init) ?? 0
  }

  static func metaURL(for part: URL) -> URL {
    part.appendingPathExtension("meta")
  }

  /// Active parallel segment manifest when `part` matches the pre-allocated total size.
  static func ranges(for part: URL) -> PartRanges? {
    guard let data = try? Data(contentsOf: metaURL(for: part)),
      data.first == UInt8(ascii: "{"),
      let decoded = try? JSONDecoder().decode(PartRanges.self, from: data),
      decoded.total > 0, !decoded.segments.isEmpty,
      size(of: part) == decoded.total
    else { return nil }
    return decoded
  }

  static func saveRanges(_ ranges: PartRanges?, for part: URL) {
    guard let ranges, let data = try? JSONEncoder().encode(ranges) else {
      try? Data().write(to: metaURL(for: part))
      return
    }
    try? data.write(to: metaURL(for: part))
  }

  /// The ETag or Last-Modified saved when `part` started, for `If-Range` validation on resume.
  static func validator(for part: URL) -> String? {
    if let active = ranges(for: part) { return active.validator }
    guard size(of: part) > 0, let data = try? Data(contentsOf: metaURL(for: part)),
      data.first != UInt8(ascii: "{")
    else { return nil }
    let value = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    return value.isEmpty ? nil : value
  }

  static func saveValidator(_ validator: String?, for part: URL) {
    let text = validator?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    try? Data(text.utf8).write(to: metaURL(for: part))
  }

  static func extractValidator(from response: HTTPURLResponse) -> String? {
    if let etag = response.value(forHTTPHeaderField: "ETag"), !etag.isEmpty, !etag.hasPrefix("W/") {
      return etag
    }
    if let modified = response.value(forHTTPHeaderField: "Last-Modified"), !modified.isEmpty {
      return modified
    }
    return nil
  }

  /// Parses `Content-Range: bytes start-end/total` (or `/*`).
  static func contentRange(of response: HTTPURLResponse) -> (start: Int64, end: Int64, total: Int64?)? {
    guard let header = response.value(forHTTPHeaderField: "Content-Range"),
      let match = header.firstMatch(of: /bytes\s+(\d+)-(\d+)\/(\d+|\*)/),
      let start = Int64(match.1), let end = Int64(match.2), end >= start
    else { return nil }
    let total = match.3 == "*" ? nil : Int64(match.3)
    return (start, end, total)
  }
}

/// Coalesces high-frequency byte progress callbacks across one or many concurrent streams so UI subscribers
/// receive monotonic updates at most every 150ms or 1% step.
struct ProgressCoalescer: Sendable {
  static let minimumInterval: Duration = .milliseconds(150)
  static let minimumStep: Double = 0.01

  var bestShare: Double = 0
  var lastReportedShare: Double?
  var lastReportedAt: ContinuousClock.Instant?

  mutating func nextReport(written: Int64, total: Int64?, now: ContinuousClock.Instant) -> Fraction?? {
    let current = total.flatMap { $0 > 0 ? min(max(Double(written) / Double($0), 0), 1) : nil }
    if let current {
      guard current >= bestShare else { return .none }
      bestShare = current
    }
    let shouldReport: Bool
    if lastReportedAt == nil {
      shouldReport = true
    } else if let current, current >= 1.0, (lastReportedShare ?? 0) < 1.0 {
      shouldReport = true
    } else if let current, let last = lastReportedShare, current - last >= Self.minimumStep {
      shouldReport = true
    } else if let lastAt = lastReportedAt, now - lastAt >= Self.minimumInterval {
      shouldReport = true
    } else {
      shouldReport = false
    }
    guard shouldReport else { return .none }
    lastReportedAt = now
    lastReportedShare = current
    return .some(current.map(Fraction.init))
  }

  mutating func finalReport(written: Int64, total: Int64?) -> Fraction? {
    guard let total, total > 0, (lastReportedShare ?? 0) < 1.0 else { return nil }
    let share = min(max(Double(written) / Double(total), 0), 1)
    lastReportedShare = share
    return Fraction(share)
  }
}

/// Writes one response's body into the part file through a 512 KB memory buffer and throttles progress updates.
final class PartWriter: NSObject, URLSessionDataDelegate, Sendable {
  static let bufferCapacity = 512 * 1024

  private struct Progress {
    var file: FileHandle?
    var buffer = Data()
    var written: Int64
    var total: Int64?
    var coalescer = ProgressCoalescer()
    var outcome: PartOutcome?
    var finished: CheckedContinuation<PartOutcome, Never>?
  }

  private let part: URL
  private let had: Int64
  private let progress: @Sendable (Fraction?) -> Void
  private let state: Mutex<Progress>

  init(part: URL, had: Int64, progress: @escaping @Sendable (Fraction?) -> Void) {
    self.part = part
    self.had = had
    self.progress = progress
    var initial = Progress(written: had)
    initial.buffer.reserveCapacity(Self.bufferCapacity)
    state = Mutex(initial)
  }

  func run(_ request: URLRequest, on session: URLSession) async -> PartOutcome {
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
    guard let http = response as? HTTPURLResponse else { return .allow }
    guard (200..<300).contains(http.statusCode) || http.statusCode == 416 else { return .allow }
    let continues = http.statusCode == 206
    if had > 0, http.statusCode == 416 || continues && PartFile.contentRange(of: http)?.start != had {
      state.withLock { $0.outcome = .wrongRange }
      return .cancel
    }
    let from = continues ? had : 0
    let length = response.expectedContentLength
    let validator = PartFile.extractValidator(from: http)
    do {
      let file = try open(keeping: from)
      if !continues || validator != nil {
        PartFile.saveValidator(validator, for: part)
      }
      state.withLock {
        $0.file = file
        $0.buffer.removeAll(keepingCapacity: true)
        $0.written = from
        $0.total = length > 0 ? from + length : nil
        $0.coalescer = ProgressCoalescer()
      }
    } catch {
      state.withLock { $0.outcome = .failed(error) }
      return .cancel
    }
    return .allow
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    let now = ContinuousClock.now
    let share: Fraction?? = state.withLock { progress in
      guard let file = progress.file else { return .none }
      progress.buffer.append(data)
      if progress.buffer.count >= Self.bufferCapacity {
        do {
          try file.write(contentsOf: progress.buffer)
          progress.buffer.removeAll(keepingCapacity: true)
        } catch {
          progress.outcome = .failed(error)
          dataTask.cancel()
          return .none
        }
      }
      progress.written += Int64(data.count)
      return progress.coalescer.nextReport(written: progress.written, total: progress.total, now: now)
    }
    if let share { self.progress(share) }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
    let (continuation, outcome, finalShare) = state.withLock { progress in
      var flushError: (any Error)?
      if let file = progress.file, !progress.buffer.isEmpty {
        do {
          try file.write(contentsOf: progress.buffer)
          progress.buffer.removeAll(keepingCapacity: false)
        } catch {
          flushError = error
        }
      }
      try? progress.file?.close()
      progress.file = nil
      let outcome: PartOutcome =
        progress.outcome ?? flushError.map(PartOutcome.failed) ?? error.map(PartOutcome.failed)
        ?? task.response.map(PartOutcome.finished) ?? .failed(URLError(.badServerResponse))
      let finalShare: Fraction? =
        if case .finished = outcome {
          progress.coalescer.finalReport(written: progress.written, total: progress.total)
        } else {
          nil
        }
      let continuation = progress.finished
      progress.finished = nil
      return (continuation, outcome, finalShare)
    }
    if let finalShare { self.progress(finalShare) }
    continuation?.resume(returning: outcome)
  }

  private func open(keeping offset: Int64) throws -> FileHandle {
    if offset == 0 { try Data().write(to: part) }
    let file = try FileHandle(forWritingTo: part)
    try file.truncate(atOffset: UInt64(offset))
    try file.seekToEnd()
    return file
  }
}

extension Duration {
  var timeInterval: TimeInterval {
    Double(components.seconds) + Double(components.attoseconds) / 1e18
  }
}
