import Foundation
import LociModel

extension ModelClient {
  /// Signals emitted by a request attempt so callers can adapt concurrency.
  public enum Signal: Sendable {
    case rateLimited
    case succeeded
  }

  /// Detailed outcome of a provider attempt, carrying any server-suggested cooldown for AIMD pacing.
  public enum AttemptEvent: Sendable, Equatable {
    case succeeded
    case rateLimited(Duration?)
  }

  /// Parses `Retry-After` or `x-ratelimit-reset-requests` headers into a bounded wait duration.
  public static func retryDelay(from response: HTTPURLResponse, now: Date = Date()) -> Duration? {
    if let raw = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespacesAndNewlines),
      !raw.isEmpty
    {
      if let seconds = Double(raw), seconds.isFinite {
        return .milliseconds(Int64(min(max(seconds, 0.05), 60) * 1000))
      }
      if let date = parseHTTPDate(raw) {
        let delta = date.timeIntervalSince(now)
        if delta > 0 {
          return .milliseconds(Int64(min(max(delta, 0.05), 60) * 1000))
        }
      }
    }
    if let reset = response.value(forHTTPHeaderField: "x-ratelimit-reset-requests")?
      .trimmingCharacters(in: .whitespacesAndNewlines),
      let seconds = parseDurationSeconds(reset)
    {
      return .milliseconds(Int64(min(max(seconds, 0.05), 60) * 1000))
    }
    return nil
  }

  private static func parseHTTPDate(_ value: String) -> Date? {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
    return formatter.date(from: value)
  }

  private static func parseDurationSeconds(_ value: String) -> Double? {
    guard !value.isEmpty else { return nil }
    var total = 0.0
    var matched = false
    var index = value.startIndex
    while index < value.endIndex {
      let numStart = index
      while index < value.endIndex, value[index].isNumber || value[index] == "." {
        index = value.index(after: index)
      }
      guard numStart < index, let number = Double(value[numStart..<index]), number.isFinite else { return nil }
      let unitStart = index
      while index < value.endIndex, value[index].isLetter {
        index = value.index(after: index)
      }
      let unit = value[unitStart..<index].lowercased()
      switch unit {
      case "ms": total += number / 1000
      case "s", "": total += number
      case "m": total += number * 60
      case "h": total += number * 3600
      default: return nil
      }
      matched = true
    }
    return matched ? total : nil
  }

  static func failure(statusCode: Int, data: Data, key: String) -> FetchError {
    var reason = "HTTP \(statusCode)"
    if let message = (try? JSONDecoder().decode(Refusal.self, from: data))?.error.message {
      let shown = key.isEmpty ? message : message.replacingOccurrences(of: key, with: "…")
      let trimmed = shown.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmed.isEmpty { reason += ": " + trimmed.prefix(200) }
    }
    return FetchError(reason: reason, needsLogin: [401, 403].contains(statusCode))
  }

  static func replyText(from data: Data, api: ModelAPI) throws -> String? {
    if api == .anthropic {
      return try JSONDecoder().decode(MessagesReply.self, from: data).content
        .filter { $0.type == "text" }.compactMap(\.text).joined()
    }
    return try JSONDecoder().decode(ChatReply.self, from: data).choices.first?.message.content
  }

  static func indicatesStreamUnsupported(_ error: FetchError) -> Bool {
    guard !error.needsLogin, error.cause == nil else { return false }
    let lower = error.reason.lowercased()
    let rejectedStatus = ["http 400", "http 404", "http 405", "http 415", "http 422", "http 501"]
      .contains { lower.hasPrefix($0) }
    guard rejectedStatus else { return false }
    return lower.contains("stream") || lower.contains("sse") || lower.contains("event-stream")
      || lower.hasPrefix("http 501") || lower.hasPrefix("http 415")
  }

  static func sseDelta(from line: String, api: ModelAPI) -> String? {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasPrefix("data:") else { return nil }
    let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
    guard !payload.isEmpty, payload != "[DONE]" else { return nil }
    let data = Data(payload.utf8)
    if api == .anthropic {
      guard let event = try? JSONDecoder().decode(AnthropicStreamEvent.self, from: data),
        event.type == "content_block_delta", event.delta?.type == "text_delta",
        let text = event.delta?.text, !text.isEmpty
      else { return nil }
      return text
    }
    guard let chunk = try? JSONDecoder().decode(OpenAIStreamChunk.self, from: data),
      let text = chunk.choices.first?.delta.content, !text.isEmpty
    else { return nil }
    return text
  }

  struct Refusal: Decodable {
    struct Detail: Decodable { let message: String }
    let error: Detail
  }

  struct Message: Encodable {
    let role: String
    let content: String
  }

  struct CacheControl: Encodable {
    let type: String
  }

  struct SystemBlock: Encodable {
    let type: String
    let text: String
    let cacheControl: CacheControl?

    private enum CodingKeys: String, CodingKey {
      case type, text
      case cacheControl = "cache_control"
    }
  }

  struct OpenAIRequest: Encodable {
    let model: String
    let messages: [Message]
    let temperature: Double?
    let stream: Bool?
  }

  struct AnthropicRequest: Encodable {
    let model: String
    let system: [SystemBlock]?
    let messages: [Message]
    let maxTokens: Int
    let temperature: Double?
    let stream: Bool?

    private enum CodingKeys: String, CodingKey {
      case model, system, messages, temperature, stream
      case maxTokens = "max_tokens"
    }
  }

  struct ChatReply: Decodable {
    struct Choice: Decodable {
      struct Message: Decodable { let content: String? }
      let message: Message
    }

    let choices: [Choice]
  }

  struct MessagesReply: Decodable {
    struct Block: Decodable {
      let type: String
      let text: String?
    }

    let content: [Block]
  }

  struct OpenAIStreamChunk: Decodable {
    struct Choice: Decodable {
      struct Delta: Decodable { let content: String? }
      let delta: Delta
    }

    let choices: [Choice]
  }

  struct AnthropicStreamEvent: Decodable {
    struct Delta: Decodable {
      let type: String?
      let text: String?
    }

    let type: String
    let delta: Delta?
  }
}
