import Foundation
import LociMedia
import LociModel
import LociStore

/// Every kind of one-shot model call Loci makes, and which configured model use handles it.
enum ModelWork {
  enum Request: Sendable {
    case translation, chapters, keyPoints, tidying, speakerNames

    var model: ModelUse {
      switch self {
      case .translation: .translation
      case .chapters, .keyPoints, .tidying, .speakerNames: .tool
      }
    }

    var priority: Gate.Priority {
      switch self {
      case .keyPoints: .foreground
      case .translation, .chapters, .tidying, .speakerNames: .background
      }
    }
  }
}

/// Dynamic per-provider AIMD concurrency gate that halves concurrency on 429/529 signals and recovers
/// additively after consecutive successes.
actor ProviderLimiter {
  private struct Waiter {
    let id: UUID
    let priority: Gate.Priority
    let continuation: CheckedContinuation<Void, any Error>
  }

  private let maxLimit: Int
  private var currentLimit: Int
  private var inside = 0
  private var successStreak = 0
  private var waiting: [Waiter] = []

  init(limit: Int) {
    let clamped = max(1, limit)
    self.maxLimit = clamped
    self.currentLimit = clamped
  }

  var limit: Int { currentLimit }

  func enter(priority: Gate.Priority) async throws {
    try Task.checkCancellation()
    if inside < currentLimit {
      inside += 1
      return
    }
    let id = UUID()
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
        if Task.isCancelled {
          continuation.resume(throwing: CancellationError())
          return
        }
        if inside < currentLimit {
          inside += 1
          continuation.resume()
          return
        }
        let waiter = Waiter(id: id, priority: priority, continuation: continuation)
        if let index = waiting.firstIndex(where: { $0.priority < priority }) {
          waiting.insert(waiter, at: index)
        } else {
          waiting.append(waiter)
        }
      }
    } onCancel: {
      Task { await self.cancelWaiter(id) }
    }
  }

  private func cancelWaiter(_ id: UUID) {
    guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
    let waiter = waiting.remove(at: index)
    waiter.continuation.resume(throwing: CancellationError())
  }

  func leave() {
    inside = max(0, inside - 1)
    drain()
  }

  func record(_ signal: ModelClient.Signal) {
    switch signal {
    case .rateLimited:
      currentLimit = max(1, currentLimit / 2)
      successStreak = 0
    case .succeeded:
      successStreak += 1
      if currentLimit < maxLimit, successStreak >= max(4, currentLimit) {
        currentLimit += 1
        successStreak = 0
        drain()
      }
    }
  }

  private func drain() {
    while inside < currentLimit, !waiting.isEmpty {
      inside += 1
      waiting.removeFirst().continuation.resume()
    }
  }

  nonisolated func through<Value: Sendable>(
    priority: Gate.Priority, _ body: () async throws -> Value
  ) async throws -> Value {
    try await enter(priority: priority)
    do {
      let value = try await body()
      await leave()
      return value
    } catch {
      await leave()
      throw error
    }
  }
}

/// The model services on this Mac: the settings, the providers' keys, and asking the models. Whether a key is
/// saved is told without reading it; a key is read only for a request, once, and kept for the rest of the run.
actor ModelServices {
  let gate: Gate
  let parallelism: Int
  let cache: TranslationCache
  private let store: Store
  private let keys: (any ModelKeyStore)?
  private let client: ModelClient
  private let writer: (@Sendable (ModelService) -> any TranscriptAgent)?
  private var known: [String: String] = [:]
  private var limiters: [ModelProviderID: ProviderLimiter] = [:]

  init(store: Store, environment: HostEnvironment) {
    self.store = store
    keys = environment.modelKeys
    client = environment.modelClient
    writer = environment.modelWriter
    parallelism = environment.modelParallelism
    gate = Gate(limit: parallelism)
    cache = TranslationCache(store: store)
  }

  func limiter(for provider: ModelProviderID) -> ProviderLimiter {
    if let existing = limiters[provider] { return existing }
    let created = ProviderLimiter(limit: parallelism)
    limiters[provider] = created
    return created
  }

  func configuration() throws(HostError) -> ModelSettings {
    try attempt {
      let stored = try store.modelSettings()
      var settings = stored
      settings.fillToolModel()
      if settings != stored { try store.saveModelSettings(settings) }
      return settings
    }
  }

  func read() async throws(HostError) -> ModelSettingsState {
    state(try configuration(), bytes: await cache.bytes())
  }

  func save(_ settings: ModelSettings) async throws(HostError) -> ModelSettingsState {
    var settings = settings
    settings.fillToolModel()
    try attempt { try store.saveModelSettings(settings) }
    return state(settings, bytes: await cache.bytes())
  }

  func setKey(_ key: String?, for id: ModelProviderID) async throws(HostError) -> ModelSettingsState {
    let settings = try configuration()
    let provider = try Self.provider(id, in: settings)
    guard let keys else { throw .invalidRequest("Keys cannot be saved on this Mac.") }
    let value = Self.cleaned(key)
    do {
      try keys.setKey(value, account: provider.keyAccount)
    } catch {
      throw .storage("Loci could not keep the key: \(error.reason)")
    }
    known[provider.keyAccount] = value
    return state(settings, bytes: await cache.bytes())
  }

  func key(for id: ModelProviderID) throws(HostError) -> String? {
    try storedKey(account: try Self.provider(id, in: try configuration()).keyAccount)
  }

  func fetchModels(for id: ModelProviderID) async throws(HostError) -> ModelSettingsState {
    let provider = try Self.provider(id, in: try configuration())
    let (address, key) = try request(on: provider)
    let client = client
    let found: [String]
    do {
      found = try await gate.through(priority: .interactive) {
        try await client.models(api: provider.api, at: address, key: key)
      }
    } catch let error as FetchError {
      throw .invalidRequest(error.reason)
    } catch is CancellationError {
      throw .invalidRequest("The request was cancelled.")
    } catch {
      throw HostError(error)
    }
    var settings = try configuration()
    guard let index = settings.providers.firstIndex(where: { $0.id == id }) else { throw .notFound(id.rawValue) }
    settings.providers[index].offer(found)
    return try await save(settings)
  }

  func test(_ model: String?, on id: ModelProviderID) async throws(HostError) -> Duration {
    let provider = try Self.provider(id, in: try configuration())
    let (address, key) = try request(on: provider)
    guard let model = model ?? provider.checkedModels.first ?? provider.models.first?.id else {
      throw .invalidRequest("Add a model first.")
    }
    let service = ModelService(on: provider, at: address, model: model)
    let client = client
    do {
      return try await gate.through(priority: .interactive) {
        try await client.test(service, key: key)
      }
    } catch let error as FetchError {
      throw .invalidRequest(error.reason)
    } catch is CancellationError {
      throw .invalidRequest("The request was cancelled.")
    } catch {
      throw HostError(error)
    }
  }

  /// The models the menus offer: checked ones on providers that are on and have a key.
  func options() throws(HostError) -> ModelOptions {
    options(for: try configuration())
  }

  /// What `use` is done with, preferring `choice`; `nil` when the model services are not configured for it.
  func work(preferring choice: ModelChoice?, for use: ModelUse, priority: Gate.Priority = .background)
    throws(HostError) -> (settings: TranslationSettings, service: ModelService, agent: any TranscriptAgent)?
  {
    let settings = try configuration()
    guard let chosen = options(for: settings).model(preferring: choice, for: use),
      let service = settings.service(for: chosen), let key = try storedKey(account: service.keyAccount)
    else { return nil }
    let providerLimiter = limiter(for: chosen.provider)
    let agent =
      writer?(service)
      ?? ModelTranscriptAgent(
        service: service, key: key, client: client, gate: gate, limiter: providerLimiter,
        parallelism: parallelism, defaultPriority: priority)
    return (settings.translation, service, agent)
  }

  /// Streams the tool model's next turn in a conversation; `nil` when the model services are not configured for it.
  func converse(_ turns: [ModelTurn], system: String) throws(HostError) -> AsyncThrowingStream<String, any Error>? {
    let settings = try configuration()
    guard let chosen = options(for: settings).model(preferring: nil, for: .tool),
      let service = settings.service(for: chosen), let key = try storedKey(account: service.keyAccount)
    else { return nil }
    let client = client
    let gate = gate
    let limiter = limiter(for: chosen.provider)
    return AsyncThrowingStream { continuation in
      let task = Task {
        do {
          try await gate.through(priority: .interactive) {
            try await limiter.through(priority: .interactive) {
              let deltas = client.streamAnswer(
                turns, system: system, using: service, key: key,
                onSignal: { signal in Task { await limiter.record(signal) } })
              for try await delta in deltas { continuation.yield(delta) }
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

  private func options(for settings: ModelSettings) -> ModelOptions {
    let saved = state(settings, bytes: 0).keys
    return ModelOptions(
      groups: settings.groups.filter { saved.contains($0.provider) }, toolModel: settings.toolModel,
      translationModel: settings.model(for: .translation))
  }

  private func state(_ settings: ModelSettings, bytes: Int64) -> ModelSettingsState {
    let saved = settings.providers.filter { provider in
      if known[provider.keyAccount] != nil { return true }
      return (try? keys?.hasKey(account: provider.keyAccount)) ?? false
    }
    return ModelSettingsState(settings: settings, keys: Set(saved.map(\.id)), cacheBytes: bytes)
  }

  private func request(on provider: ModelProvider) throws(HostError) -> (ModelAddress, String) {
    guard let address = provider.address else { throw .invalidRequest("Enter the provider's address.") }
    guard let key = try storedKey(account: provider.keyAccount) else { throw .invalidRequest("Enter an API key.") }
    return (address, key)
  }

  private func storedKey(account: String) throws(HostError) -> String? {
    if let key = known[account] { return key }
    let key: String?
    do {
      key = Self.cleaned(try keys?.key(account: account))
    } catch {
      throw .storage("Loci could not read the key: \(error.reason)")
    }
    known[account] = key
    return key
  }

  private static func provider(_ id: ModelProviderID, in settings: ModelSettings) throws(HostError) -> ModelProvider {
    guard let provider = settings.providers.first(where: { $0.id == id }) else { throw .notFound(id.rawValue) }
    return provider
  }

  private static func cleaned(_ key: String?) -> String? {
    guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return nil }
    return key
  }
}
