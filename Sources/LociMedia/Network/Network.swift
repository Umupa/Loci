import Foundation
import LociModel

/// The way out to the internet, so tests can answer in its place. Proxies follow the system's settings.
public protocol Network: Sendable {
  /// The whole body of a response, for pages, metadata, subtitles and images.
  func data(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse)
  /// The whole body and HTTP response without throwing on non-2xx status codes, so API clients can inspect
  /// rate-limit headers and structured provider errors.
  func rawData(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse)
  /// Streams newline-delimited text lines from an HTTP response without throwing on non-2xx status codes.
  func streamLines(for request: URLRequest) async throws(FetchError)
    -> (AsyncThrowingStream<String, any Error>, HTTPURLResponse)
  /// A large file, saved to a temporary file that the caller moves into place. `progress` hears the share
  /// done so far, or `nil` when the size is unknown.
  func download(_ request: URLRequest, progress: @escaping @Sendable (Fraction?) -> Void) async throws(FetchError)
    -> URL
  /// A large file written to `part`, carrying on after the bytes already there when the server can send the
  /// rest. When it fails, what arrived stays in `part` for the next try. Returns the finished file.
  func download(
    _ request: URLRequest, keepingPartAt part: URL, progress: @escaping @Sendable (Fraction?) -> Void
  ) async throws(FetchError) -> URL
}

extension Network {
  public func rawData(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse) {
    try await data(for: request)
  }

  public func streamLines(for request: URLRequest) async throws(FetchError)
    -> (AsyncThrowingStream<String, any Error>, HTTPURLResponse)
  {
    let (body, response) = try await rawData(for: request)
    let text = String(decoding: body, as: UTF8.self)
    let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
    let stream = AsyncThrowingStream<String, any Error> { continuation in
      for line in lines { continuation.yield(line) }
      continuation.finish()
    }
    return (stream, response)
  }

  /// A network that cannot carry on downloads the whole file each time.
  public func download(
    _ request: URLRequest, keepingPartAt part: URL, progress: @escaping @Sendable (Fraction?) -> Void
  ) async throws(FetchError) -> URL {
    try await download(request, progress: progress)
  }
}
