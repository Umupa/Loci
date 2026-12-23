import LociMedia
import LociModel

struct ModelTranscriptAgent: TranscriptAgent {
  let service: ModelService
  private let writing: TranscriptWriting

  init(
    service: ModelService, key: String, client: ModelClient, gate: Gate,
    limiter: ProviderLimiter? = nil, parallelism: Int, defaultPriority: Gate.Priority = .background
  ) {
    self.service = service
    let onSignal: (@Sendable (ModelClient.Signal) -> Void)?
    if let limiter {
      onSignal = { signal in Task { await limiter.record(signal) } }
    } else {
      onSignal = nil
    }
    let ask: @Sendable (TranscriptWriting.Call) async throws(HostError) -> String = { call in
      try await Self.perform(
        call, service: service, key: key, client: client, gate: gate, limiter: limiter,
        defaultPriority: defaultPriority, onSignal: onSignal)
    }
    let streamAsk: @Sendable (TranscriptWriting.Call) -> AsyncThrowingStream<String, any Error> = { call in
      Self.stream(
        call, service: service, key: key, client: client, gate: gate, limiter: limiter,
        defaultPriority: defaultPriority, onSignal: onSignal)
    }
    writing = TranscriptWriting(parallelism: parallelism, author: "model", askCall: ask, streamCall: streamAsk)
  }

  private static func perform(
    _ call: TranscriptWriting.Call, service: ModelService, key: String, client: ModelClient, gate: Gate,
    limiter: ProviderLimiter?, defaultPriority: Gate.Priority,
    onSignal: (@Sendable (ModelClient.Signal) -> Void)?
  ) async throws(HostError) -> String {
    let priority = call.priority ?? defaultPriority
    do {
      return try await gate.through(priority: priority) {
        let run: @Sendable () async throws -> String = {
          try Task.checkCancellation()
          return try await client.answer(
            call.prompt, system: call.system, using: service, key: key,
            temperature: call.temperature, onSignal: onSignal)
        }
        if let limiter {
          return try await limiter.through(priority: priority, run)
        }
        return try await run()
      }
    } catch let error as FetchError {
      throw .invalidRequest(error.reason)
    } catch is CancellationError {
      throw .invalidRequest("The request was cancelled.")
    } catch let error as HostError {
      throw error
    } catch {
      throw .invalidRequest(String(describing: error))
    }
  }

  private static func stream(
    _ call: TranscriptWriting.Call, service: ModelService, key: String, client: ModelClient, gate: Gate,
    limiter: ProviderLimiter?, defaultPriority: Gate.Priority,
    onSignal: (@Sendable (ModelClient.Signal) -> Void)?
  ) -> AsyncThrowingStream<String, any Error> {
    let priority = call.priority ?? defaultPriority
    return AsyncThrowingStream { continuation in
      let task = Task {
        do {
          try await gate.through(priority: priority) {
            let run: @Sendable () async throws -> Void = {
              try Task.checkCancellation()
              let deltas = client.streamAnswer(
                call.prompt, system: call.system, using: service, key: key,
                temperature: call.temperature, onSignal: onSignal)
              for try await delta in deltas {
                try Task.checkCancellation()
                continuation.yield(delta)
              }
            }
            if let limiter {
              try await limiter.through(priority: priority, run)
            } else {
              try await run()
            }
          }
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  func translate(lines: [String], into language: String) async throws(HostError) -> [String] {
    try await writing.translate(lines: lines, into: language)
  }

  func translate(passages: [String], into language: String) async throws(HostError) -> [String] {
    try await writing.translate(passages: passages, into: language)
  }

  func translate(_ input: [String], using prompt: TranslationPrompt) async throws(HostError) -> [String] {
    try await writing.translate(input, using: prompt)
  }

  func translate(
    _ input: [String], using prompt: TranslationPrompt, foreground: Bool,
    onItem: (@Sendable (Int, String) async -> Void)?
  ) async throws(HostError) -> [String] {
    try await writing.translate(input, using: prompt, foreground: foreground, onItem: onItem)
  }

  func extractGlossary(from source: [String], kind: TranslationPrompt.Kind, into language: String)
    async throws(HostError) -> String?
  {
    try await writing.extractGlossary(from: source, kind: kind, into: language)
  }

  func tidy(_ piece: String, title: String) async throws(HostError) -> String {
    try await writing.tidy(piece, title: title)
  }

  func tidy(_ piece: String, title: String, feedback: String?) async throws(HostError) -> String {
    try await writing.tidy(piece, title: title, feedback: feedback)
  }

  func outline(_ transcript: Transcript, title: String) async throws(HostError) -> Outline {
    try await writing.outline(transcript, title: title)
  }

  func keyPoints(of source: KeyPointSource, count: KeyPointCount, for reader: KeyPointReader)
    async throws(HostError) -> [KeyPoint]
  {
    try await writing.keyPoints(of: source, count: count, for: reader)
  }

  func keyPoints(
    of source: KeyPointSource, count: KeyPointCount, for reader: KeyPointReader, progress: KeyPointProgress?
  ) async throws(HostError) -> [KeyPoint] {
    try await writing.keyPoints(of: source, count: count, for: reader, progress: progress)
  }

  func nameSpeakers(in transcript: Transcript, description: String?) async throws(HostError) -> [Int: String] {
    try await writing.nameSpeakers(in: transcript, description: description)
  }

  func nameSpeakers(in transcript: Transcript, title: String?, description: String?) async throws(HostError)
    -> [Int: String]
  {
    try await writing.nameSpeakers(in: transcript, title: title, description: description)
  }
}
