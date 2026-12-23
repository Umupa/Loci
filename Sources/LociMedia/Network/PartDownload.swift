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

enum PartFile {
  static func size(of file: URL) -> Int64 {
    guard let handle = try? FileHandle(forReadingFrom: file) else { return 0 }
    defer { try? handle.close() }
    return (try? handle.seekToEnd()).map(Int64.init) ?? 0
  }

  static func metaURL(for part: URL) -> URL {
    part.appendingPathExtension("meta")
  }

  /// The ETag or Last-Modified saved when `part` started, for `If-Range` validation on resume.
  static func validator(for part: URL) -> String? {
    guard size(of: part) > 0, let data = try? Data(contentsOf: metaURL(for: part)) else { return nil }
    let value = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    return value.isEmpty ? nil : value
  }

  static func saveValidator(_ validator: String?, for part: URL) {
    let text = validator?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    try? Data(text.utf8).write(to: metaURL(for: part))
  }
}

/// Writes one response's body into the part file through a 512 KB memory buffer and throttles progress updates.
final class PartWriter: NSObject, URLSessionDataDelegate, Sendable {
  static let bufferCapacity = 512 * 1024
  private static let minimumProgressInterval: Duration = .milliseconds(150)
  private static let minimumProgressStep: Double = 0.01

  private struct Progress {
    var file: FileHandle?
    var buffer = Data()
    var written: Int64
    var total: Int64?
    var lastReportedShare: Double?
    var lastReportedAt: ContinuousClock.Instant?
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
    if had > 0, http.statusCode == 416 || continues && Self.start(of: http) != had {
      state.withLock { $0.outcome = .wrongRange }
      return .cancel
    }
    let from = continues ? had : 0
    let length = response.expectedContentLength
    let validator = Self.validator(from: http)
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
        $0.lastReportedShare = nil
        $0.lastReportedAt = nil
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
      let current = progress.total.map { Double(progress.written) / Double($0) }
      let shouldReport: Bool
      if progress.lastReportedAt == nil {
        shouldReport = true
      } else if let current, current >= 1.0, (progress.lastReportedShare ?? 0) < 1.0 {
        shouldReport = true
      } else if let current, let last = progress.lastReportedShare, current - last >= Self.minimumProgressStep {
        shouldReport = true
      } else if let lastAt = progress.lastReportedAt, now - lastAt >= Self.minimumProgressInterval {
        shouldReport = true
      } else {
        shouldReport = false
      }
      guard shouldReport else { return .none }
      progress.lastReportedAt = now
      progress.lastReportedShare = current
      return .some(current.map(Fraction.init))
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
        if case .finished = outcome, let total = progress.total, total > 0, (progress.lastReportedShare ?? 0) < 1.0 {
          Fraction(Double(progress.written) / Double(total))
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

  /// The file open for writing at `offset`, with everything after it cut off.
  private func open(keeping offset: Int64) throws -> FileHandle {
    if offset == 0 { try Data().write(to: part) }
    let file = try FileHandle(forWritingTo: part)
    try file.truncate(atOffset: UInt64(offset))
    try file.seekToEnd()
    return file
  }

  /// The first byte of a `Content-Range: bytes 100-199/200` header.
  private static func start(of response: HTTPURLResponse) -> Int64? {
    guard let range = response.value(forHTTPHeaderField: "Content-Range"),
      let match = range.firstMatch(of: /bytes\s+(\d+)-\d+\/(?:\d+|\*)/)
    else { return nil }
    return Int64(match.1)
  }

  private static func validator(from response: HTTPURLResponse) -> String? {
    if let etag = response.value(forHTTPHeaderField: "ETag"), !etag.isEmpty, !etag.hasPrefix("W/") {
      return etag
    }
    if let modified = response.value(forHTTPHeaderField: "Last-Modified"), !modified.isEmpty {
      return modified
    }
    return nil
  }
}

extension Duration {
  var timeInterval: TimeInterval {
    Double(components.seconds) + Double(components.attoseconds) / 1e18
  }
}
