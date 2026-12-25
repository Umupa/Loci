import Foundation
import LociModel

/// The internet through `URLSession`, which follows the system's proxy settings.
public struct SystemNetwork: Network {
  private let session: URLSession
  /// How long a download may go without a byte before it counts as broken.
  private let stall: Duration
  private let maxRetries: Int
  private let sleep: @Sendable (Duration) async throws -> Void

  public init(
    session: URLSession = .shared, stall: Duration = .seconds(30), maxRetries: Int = 3,
    sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
  ) {
    self.session = session
    self.stall = stall
    self.maxRetries = max(0, maxRetries)
    self.sleep = sleep
  }

  public static func anonymous() -> Self {
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    config.httpShouldSetCookies = false
    config.urlCredentialStorage = nil
    return Self(session: URLSession(configuration: config))
  }

  public func data(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse) {
    let canRetry = Self.isIdempotent(request)
    let limit = canRetry ? maxRetries : 0
    for attempt in 0...limit {
      let (data, response): (Data, URLResponse)
      do {
        (data, response) = try await session.data(for: request)
      } catch {
        if attempt < limit, Self.isTransientError(error) {
          do { try await sleep(Self.backoffDelay(attempt: attempt, retryAfter: nil)) } catch {
            throw Self.failure(error)
          }
          continue
        }
        throw Self.failure(error)
      }
      guard let http = response as? HTTPURLResponse else {
        throw FetchError(reason: "not an HTTP response")
      }
      if attempt < limit, Self.isRetryableStatus(http.statusCode) {
        let delay = Self.backoffDelay(attempt: attempt, retryAfter: Self.retryAfter(from: http))
        do { try await sleep(delay) } catch { throw Self.failure(error) }
        continue
      }
      return (data, try Self.checked(http))
    }
    throw FetchError(reason: "request retries exhausted")
  }

  public func rawData(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse) {
    let (data, response): (Data, URLResponse)
    do {
      (data, response) = try await session.data(for: request)
    } catch {
      throw Self.failure(error)
    }
    guard let http = response as? HTTPURLResponse else {
      throw FetchError(reason: "not an HTTP response")
    }
    return (data, http)
  }

  public func streamLines(for request: URLRequest) async throws(FetchError)
    -> (AsyncThrowingStream<String, any Error>, HTTPURLResponse)
  {
    let (bytes, response): (URLSession.AsyncBytes, URLResponse)
    do {
      (bytes, response) = try await session.bytes(for: request)
    } catch {
      throw Self.failure(error)
    }
    guard let http = response as? HTTPURLResponse else {
      throw FetchError(reason: "not an HTTP response")
    }
    let stream = AsyncThrowingStream<String, any Error> { continuation in
      let reader = Task {
        do {
          var lineBytes: [UInt8] = []
          lineBytes.reserveCapacity(256)
          for try await byte in bytes {
            if byte == 0x0A {
              if lineBytes.last == 0x0D { lineBytes.removeLast() }
              continuation.yield(String(decoding: lineBytes, as: UTF8.self))
              lineBytes.removeAll(keepingCapacity: true)
            } else {
              lineBytes.append(byte)
            }
          }
          if !lineBytes.isEmpty {
            if lineBytes.last == 0x0D { lineBytes.removeLast() }
            continuation.yield(String(decoding: lineBytes, as: UTF8.self))
          }
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in reader.cancel() }
    }
    return (stream, http)
  }

  public func download(_ request: URLRequest, progress: @escaping @Sendable (Fraction?) -> Void)
    async throws(FetchError) -> URL
  {
    let part = URL.temporaryDirectory.appending(path: "loci-download-\(UUID().uuidString)")
    return try await download(request, keepingPartAt: part, progress: progress)
  }

  /// Asks for the bytes after those already in `part` and appends them when the server sends that range; a
  /// server that sends the whole file or the wrong range has it written from the start. Transient HTTP and
  /// network failures are retried with exponential backoff, resuming from whatever already reached `part`.
  public func download(
    _ request: URLRequest, keepingPartAt part: URL, progress: @escaping @Sendable (Fraction?) -> Void
  ) async throws(FetchError) -> URL {
    var forceFresh = false
    for attempt in 0...maxRetries {
      let had = forceFresh ? 0 : PartFile.size(of: part)
      let outcome = await receive(request, into: part, after: had, progress: progress)
      switch outcome {
      case .finished(let response):
        guard let http = response as? HTTPURLResponse else {
          throw FetchError(reason: "not an HTTP response")
        }
        if attempt < maxRetries, Self.isRetryableStatus(http.statusCode) {
          let delay = Self.backoffDelay(attempt: attempt, retryAfter: Self.retryAfter(from: http))
          do { try await sleep(delay) } catch { throw Self.failure(error) }
          continue
        }
        _ = try Self.checked(http)
        return part
      case .wrongRange:
        if had > 0 {
          forceFresh = true
          let fresh = await receive(request, into: part, after: 0, progress: progress)
          switch fresh {
          case .finished(let response):
            guard let http = response as? HTTPURLResponse else {
              throw FetchError(reason: "not an HTTP response")
            }
            if attempt < maxRetries, Self.isRetryableStatus(http.statusCode) {
              let delay = Self.backoffDelay(attempt: attempt, retryAfter: Self.retryAfter(from: http))
              do { try await sleep(delay) } catch { throw Self.failure(error) }
              continue
            }
            _ = try Self.checked(http)
            return part
          case .wrongRange:
            throw FetchError(reason: "the server did not send the file from its start")
          case .failed(let error):
            if attempt < maxRetries, Self.isTransientError(error) {
              do { try await sleep(Self.backoffDelay(attempt: attempt, retryAfter: nil)) } catch {
                throw Self.failure(error)
              }
              continue
            }
            throw Self.failure(error)
          }
        }
        throw FetchError(reason: "the server did not send the file from its start")
      case .failed(let error):
        if attempt < maxRetries, Self.isTransientError(error) {
          forceFresh = false
          do { try await sleep(Self.backoffDelay(attempt: attempt, retryAfter: nil)) } catch {
            throw Self.failure(error)
          }
          continue
        }
        throw Self.failure(error)
      }
    }
    throw FetchError(reason: "download retries exhausted")
  }

  private func receive(
    _ request: URLRequest, into part: URL, after had: Int64, progress: @escaping @Sendable (Fraction?) -> Void
  ) async -> PartOutcome {
    var asked = request
    asked.timeoutInterval = stall.timeInterval
    if had > 0 {
      asked.setValue("bytes=\(had)-", forHTTPHeaderField: "Range")
      if let validator = PartFile.validator(for: part) {
        asked.setValue(validator, forHTTPHeaderField: "If-Range")
      }
    }
    let writer = PartWriter(part: part, had: had, progress: progress)
    return await writer.run(asked, on: session)
  }

  static func checked(_ response: URLResponse) throws(FetchError) -> HTTPURLResponse {
    guard let response = response as? HTTPURLResponse else { throw FetchError(reason: "not an HTTP response") }
    switch response.statusCode {
    case 200..<300: return response
    case 401, 403:
      throw FetchError(reason: "HTTP \(response.statusCode)", needsLogin: true)
    default:
      throw FetchError(reason: "HTTP \(response.statusCode)")
    }
  }

  static func isRetryableStatus(_ statusCode: Int) -> Bool {
    statusCode == 429 || statusCode == 502 || statusCode == 503 || statusCode == 504
  }

  static func isTransientError(_ error: any Error) -> Bool {
    guard let urlError = error as? URLError else { return false }
    switch urlError.code {
    case .timedOut, .networkConnectionLost, .cannotConnectToHost, .notConnectedToInternet,
      .dnsLookupFailed, .cannotFindHost, .resourceUnavailable:
      return true
    default:
      return false
    }
  }

  static func retryAfter(from response: HTTPURLResponse) -> Duration? {
    guard let raw = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces),
      !raw.isEmpty
    else { return nil }
    if let seconds = Double(raw), seconds >= 0 {
      return .milliseconds(Int((min(seconds, 30) * 1000).rounded()))
    }
    return nil
  }

  static func backoffDelay(attempt: Int, retryAfter: Duration?) -> Duration {
    if let retryAfter { return retryAfter }
    let baseMilliseconds = 250 * (1 << min(attempt, 4))
    return .milliseconds(min(baseMilliseconds, 8000))
  }

  private static func isIdempotent(_ request: URLRequest) -> Bool {
    guard let method = request.httpMethod?.uppercased() else { return true }
    return method == "GET" || method == "HEAD"
  }

  private static func failure(_ error: any Error) -> FetchError {
    let url = error as? URLError
    let cause: Job.Cause? = url.flatMap { $0.code == .cancelled ? nil : .network }
    return FetchError(reason: url?.localizedDescription ?? error.localizedDescription, cause: cause)
  }
}
