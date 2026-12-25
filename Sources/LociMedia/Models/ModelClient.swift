import Foundation
import LociModel

/// Asks a model service for answers and lists its models, sending the key only to the provider's own address.
public struct ModelClient: Sendable {
  private static var sessionConfiguration: URLSessionConfiguration {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpMaximumConnectionsPerHost = 24
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    configuration.urlCredentialStorage = nil
    configuration.urlCache = nil
    return configuration
  }

  private static let systemNetwork = SystemNetwork(
    session: URLSession(configuration: sessionConfiguration, delegate: ModelRedirects(), delegateQueue: nil))
  /// The moment the default clock counts from.
  public static let origin = ContinuousClock.now

  /// Base exponential waits before each retry when the service is rate-limiting or temporarily busy.
  static let backoff: [Duration] = [.seconds(1), .seconds(2), .seconds(4), .seconds(8)]
  /// The statuses that say to try again a little later.
  static let busy: Set<Int> = [429, 500, 502, 503, 504, 529]

  /// How often a request that got no answer at all, such as over a connection that dropped, is sent again.
  static let dropsAllowed = 2
  private static let nonStreamFallbackLimit = 4 * 1024 * 1024

  let network: any Network
  private let clock: @Sendable () -> Duration
  private let pause: @Sendable (Duration) async -> Void
  private let jitter: @Sendable () -> Double

  public init() {
    self.init(network: Self.systemNetwork)
  }

  /// `clock` tells the time that has passed since any fixed moment; `pause` waits before a new try;
  /// `jitter` scales exponential backoff in `0...1` for full jitter.
  public init(
    network: any Network,
    clock: @escaping @Sendable () -> Duration = { origin.duration(to: .now) },
    pause: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) },
    jitter: @escaping @Sendable () -> Double = { Double.random(in: 0.25...1.0) }
  ) {
    self.network = network
    self.clock = clock
    self.pause = pause
    self.jitter = jitter
  }

  /// Asks for a short answer and says how long it took.
  public func test(_ service: ModelService, key: String) async throws(FetchError) -> Duration {
    let start = clock()
    _ = try await answer("Reply with OK.", using: service, key: key, timeout: 15)
    return clock() - start
  }

  public func answer(
    _ prompt: String, system: String? = nil, using service: ModelService, key: String,
    temperature: Double? = nil, cacheSystem: Bool = true, timeout: TimeInterval = 120,
    onSignal: (@Sendable (Signal) -> Void)? = nil,
    onEvent: (@Sendable (AttemptEvent) -> Void)? = nil
  ) async throws(FetchError) -> String {
    try await answer(
      [ModelTurn(.user, prompt)], system: system, using: service, key: key, temperature: temperature,
      cacheSystem: cacheSystem, timeout: timeout, onSignal: onSignal, onEvent: onEvent)
  }

  private func answer(
    _ turns: [ModelTurn], system: String? = nil, using service: ModelService, key: String,
    temperature: Double? = nil, cacheSystem: Bool = true, timeout: TimeInterval = 120,
    onSignal: (@Sendable (Signal) -> Void)? = nil,
    onEvent: (@Sendable (AttemptEvent) -> Void)? = nil
  ) async throws(FetchError) -> String {
    let request = try Self.completionRequest(
      turns, system: system, using: service, key: key, temperature: temperature,
      cacheSystem: cacheSystem, stream: false, timeout: timeout)
    let data = try await send(request, key: key, onSignal: onSignal, onEvent: onEvent)
    let text: String?
    do {
      text = try Self.replyText(from: data, api: service.api)
    } catch {
      throw FetchError(reason: "The model service returned an unreadable response.")
    }
    guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw FetchError(reason: "The model service returned no text.")
    }
    return text
  }

  /// Streams text deltas as the provider generates them over Server-Sent Events, seamlessly falling back when an
  /// endpoint returns a non-streamed JSON body or rejects `stream: true`.
  public func streamAnswer(
    _ prompt: String, system: String? = nil, using service: ModelService, key: String,
    temperature: Double? = nil, cacheSystem: Bool = true, timeout: TimeInterval = 45,
    onSignal: (@Sendable (Signal) -> Void)? = nil,
    onEvent: (@Sendable (AttemptEvent) -> Void)? = nil
  ) -> AsyncThrowingStream<String, any Error> {
    streamAnswer(
      [ModelTurn(.user, prompt)], system: system, using: service, key: key, temperature: temperature,
      cacheSystem: cacheSystem, timeout: timeout, onSignal: onSignal, onEvent: onEvent)
  }

  /// Streams the next turn of a conversation: `turns` in order, the last one the user's.
  public func streamAnswer(
    _ turns: [ModelTurn], system: String? = nil, using service: ModelService, key: String,
    temperature: Double? = nil, cacheSystem: Bool = true, timeout: TimeInterval = 120,
    onSignal: (@Sendable (Signal) -> Void)? = nil,
    onEvent: (@Sendable (AttemptEvent) -> Void)? = nil
  ) -> AsyncThrowingStream<String, any Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        do {
          let request = try Self.completionRequest(
            turns, system: system, using: service, key: key, temperature: temperature, cacheSystem: cacheSystem,
            stream: true, timeout: timeout)
          let lines: AsyncThrowingStream<String, any Error>
          do throws(FetchError) {
            lines = try await openStream(request, key: key, onSignal: onSignal, onEvent: onEvent)
          } catch {
            if Self.indicatesStreamUnsupported(error) {
              let fallback = try await answer(
                turns, system: system, using: service, key: key, temperature: temperature,
                cacheSystem: cacheSystem, timeout: timeout, onSignal: onSignal, onEvent: onEvent)
              continuation.yield(fallback)
              continuation.finish()
              return
            }
            throw error
          }
          var yielded = false
          var sawSSEEvent = false
          var rawLines: [String] = []
          var rawBytes = 0
          for try await line in lines {
            try Task.checkCancellation()
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("data:") || trimmed.hasPrefix("event:") {
              sawSSEEvent = true
            }
            if let delta = Self.sseDelta(from: line, api: service.api) {
              yielded = true
              rawLines.removeAll(keepingCapacity: false)
              continuation.yield(delta)
            } else if !yielded && !sawSSEEvent && rawBytes < Self.nonStreamFallbackLimit {
              rawLines.append(line)
              rawBytes += line.utf8.count + 1
            }
          }
          if !yielded && !rawLines.isEmpty {
            let body = Data(rawLines.joined(separator: "\n").utf8)
            if let fallback = (try? Self.replyText(from: body, api: service.api))?.trimmingCharacters(
              in: .whitespacesAndNewlines),
              !fallback.isEmpty
            {
              yielded = true
              continuation.yield(fallback)
            }
          }
          if !yielded {
            throw FetchError(reason: "The model service returned no text.")
          }
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  static func completionRequest(
    _ turns: [ModelTurn], system: String?, using service: ModelService, key: String,
    temperature: Double?, cacheSystem: Bool, stream: Bool, timeout: TimeInterval
  ) throws(FetchError) -> URLRequest {
    var request = Self.request(service.endpoint, api: service.api, key: key, timeout: timeout)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if stream { request.setValue("text/event-stream", forHTTPHeaderField: "Accept") }
    let trimmedSystem = system?.trimmingCharacters(in: .whitespacesAndNewlines)
    let hasSystem = trimmedSystem.map { !$0.isEmpty } ?? false
    do {
      if service.api == .anthropic {
        let blocks =
          hasSystem
          ? [
            SystemBlock(
              type: "text", text: trimmedSystem ?? "",
              cacheControl: cacheSystem ? CacheControl(type: "ephemeral") : nil)
          ]
          : nil
        request.httpBody = try JSONEncoder().encode(
          AnthropicRequest(
            model: service.model, system: blocks, messages: turns.map(\.message),
            maxTokens: 8192, temperature: temperature, stream: stream ? true : nil))
      } else {
        var messages: [Message] = []
        if hasSystem, let trimmedSystem { messages.append(Message(role: "system", content: trimmedSystem)) }
        messages += turns.map(\.message)
        request.httpBody = try JSONEncoder().encode(
          OpenAIRequest(
            model: service.model, messages: messages, temperature: temperature, stream: stream ? true : nil))
      }
    } catch {
      throw FetchError(reason: "The model request could not be encoded.")
    }
    return request
  }

  static func request(_ url: URL, api: ModelAPI, key: String, timeout: TimeInterval) -> URLRequest {
    var request = URLRequest(url: url, timeoutInterval: timeout)
    if api == .anthropic {
      request.setValue(key, forHTTPHeaderField: "x-api-key")
      request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
    } else {
      request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    }
    return request
  }

  /// The body of a successful response, asking again after a pause while the service says it is limiting requests
  /// or busy; a failure says the status and the provider's own message, if any, with the key taken out.
  func send(
    _ request: URLRequest, key: String, onSignal: (@Sendable (Signal) -> Void)? = nil,
    onEvent: (@Sendable (AttemptEvent) -> Void)? = nil
  ) async throws(FetchError) -> Data {
    var waits = Self.backoff[...]
    var drops = 0
    while true {
      let (data, response): (Data, HTTPURLResponse)
      do throws(FetchError) {
        (data, response) = try await network.rawData(for: request)
      } catch {
        guard error.cause == .network, drops < Self.dropsAllowed, !Task.isCancelled else { throw error }
        await pause(Self.backoff[drops])
        drops += 1
        continue
      }
      if (200..<300).contains(response.statusCode) {
        onSignal?(.succeeded)
        onEvent?(.succeeded)
        return data
      }
      let hinted = Self.retryDelay(from: response)
      if response.statusCode == 429 || response.statusCode == 529 {
        onSignal?(.rateLimited)
        onEvent?(.rateLimited(hinted))
      }
      if Self.busy.contains(response.statusCode), !Task.isCancelled, let base = waits.popFirst() {
        await pause(waitDuration(hinted: hinted, base: base))
        continue
      }
      throw Self.failure(statusCode: response.statusCode, data: data, key: key)
    }
  }

  private func openStream(
    _ request: URLRequest, key: String, onSignal: (@Sendable (Signal) -> Void)?,
    onEvent: (@Sendable (AttemptEvent) -> Void)?
  ) async throws(FetchError) -> AsyncThrowingStream<String, any Error> {
    var waits = Self.backoff[...]
    var drops = 0
    while true {
      let (lines, response): (AsyncThrowingStream<String, any Error>, HTTPURLResponse)
      do throws(FetchError) {
        (lines, response) = try await network.streamLines(for: request)
      } catch {
        guard error.cause == .network, drops < Self.dropsAllowed, !Task.isCancelled else { throw error }
        await pause(Self.backoff[drops])
        drops += 1
        continue
      }
      if (200..<300).contains(response.statusCode) {
        onSignal?(.succeeded)
        onEvent?(.succeeded)
        return lines
      }
      let hinted = Self.retryDelay(from: response)
      if response.statusCode == 429 || response.statusCode == 529 {
        onSignal?(.rateLimited)
        onEvent?(.rateLimited(hinted))
      }
      if Self.busy.contains(response.statusCode), !Task.isCancelled, let base = waits.popFirst() {
        await pause(waitDuration(hinted: hinted, base: base))
        continue
      }
      var collected: [String] = []
      do {
        for try await line in lines { collected.append(line) }
      } catch {}
      throw Self.failure(statusCode: response.statusCode, data: Data(collected.joined(separator: "\n").utf8), key: key)
    }
  }

  private func waitDuration(hinted: Duration?, base: Duration) -> Duration {
    if let hinted { return hinted }
    let factor = min(max(jitter(), 0.05), 1.0)
    let components = base.components
    let seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
    return .milliseconds(max(50, Int64((seconds * factor * 1000).rounded())))
  }
}

/// One message of a conversation sent to a model service.
public struct ModelTurn: Hashable, Sendable {
  public enum Role: String, Hashable, Sendable {
    case user, assistant
  }

  public let role: Role
  public let text: String

  public init(_ role: Role, _ text: String) {
    self.role = role
    self.text = text
  }

  var message: ModelClient.Message { ModelClient.Message(role: role.rawValue, content: text) }
}

private final class ModelRedirects: NSObject, URLSessionTaskDelegate, Sendable {
  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest
  ) async -> URLRequest? {
    nil
  }
}
