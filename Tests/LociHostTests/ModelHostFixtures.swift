import Foundation
import LociMedia
import LociModel
import LociStore
import Synchronization
import Testing

@testable import LociHost

/// A host whose model services answer from `TranslationModelNetwork`, with keys in memory and no agents; `parallelism`
/// nil leaves the app's own number of requests at once.
func withModelHost(
  keys: MemoryModelKeys = MemoryModelKeys(), parallelism: Int? = 2,
  _ body: (LocalHost, MediaWorld, TranslationModelNetwork, MemoryModelKeys) async throws -> Void
) async throws {
  let world = MediaWorld()
  defer { world.place.remove() }
  try world.install()
  let media = world.environment(transcriber: FakeTranscriber([]), agent: false).media
  let network = TranslationModelNetwork()
  let newID: @Sendable () -> EntityID = { world.world.nextID() }
  let client = ModelClient(network: network)
  let environment =
    if let parallelism {
      HostEnvironment(
        newID: newID, now: { TestWorld.instant }, discard: .permanently, media: media,
        modelKeys: keys, modelClient: client, modelParallelism: parallelism)
    } else {
      HostEnvironment(
        newID: newID, now: { TestWorld.instant }, discard: .permanently, media: media,
        modelKeys: keys, modelClient: client)
    }
  let host = try await LocalHost.start(
    root: world.place.root, database: world.place.database, environment: environment)
  do {
    try await body(host, world, network, keys)
  } catch {
    await host.close()
    throw error
  }
  await host.close()
}

/// OpenAI with `fixture` checked and used for everything, translating into French, its key saved.
func configureModels(_ host: LocalHost, translation: TranslationSettings = TranslationSettings(language: "fr"))
  async throws -> ModelSettings
{
  var provider = ModelProvider(.openAI)
  provider.models = [ProviderModel(id: "fixture", checked: true)]
  let saved = try await host.saveModelSettings(ModelSettings(providers: [provider], translation: translation))
  _ = try await host.setModelKey("test-key", for: provider.id)
  return saved.settings
}

/// Keys kept in memory, counting how often a key itself is read.
final class MemoryModelKeys: ModelKeyStore {
  private let stored: Mutex<[String: String]>
  private let readings = Mutex(0)

  init(_ keys: [String: String] = [:]) {
    stored = Mutex(keys)
  }

  var reads: Int { readings.withLock { $0 } }

  func key(account: String) -> String? {
    readings.withLock { $0 += 1 }
    return stored.withLock { $0[account] }
  }

  func hasKey(account: String) -> Bool { stored.withLock { $0[account] != nil } }
  func setKey(_ key: String?, account: String) { stored.withLock { $0[account] = key } }
}

/// A model service that translates by prefixing, writes one chapter, picks three key points, lists two models,
/// and answers anything else with OK.
actor TranslationModelNetwork: Network {
  let batches = Latch(open: true)
  /// Holds the answer to a look over a whole article.
  let looks = Latch(open: true)
  /// How many of the next translations come back in the language they were in.
  private var echoes = 0
  private var permits: Int?
  private var permitWaiters: [CheckedContinuation<Void, Never>] = []
  private var active = 0
  private(set) var peak = 0
  private(set) var keys: [String] = []
  private(set) var prompts: [String] = []
  private(set) var translationInputs: [[String]] = []

  func echoNext(_ count: Int) { echoes = count }

  func allowNext(_ count: Int) {
    permits = count
    drainPermits()
  }

  func allowAll() {
    permits = nil
    let waiters = permitWaiters
    permitWaiters.removeAll()
    for waiter in waiters { waiter.resume() }
  }

  private func drainPermits() {
    while let remaining = permits, remaining > 0, !permitWaiters.isEmpty {
      permits = remaining - 1
      permitWaiters.removeFirst().resume()
    }
  }

  private func waitForPermit() async {
    await batches.wait()
    guard let remaining = permits else { return }
    if remaining > 0 {
      permits = remaining - 1
      return
    }
    await withCheckedContinuation { permitWaiters.append($0) }
  }

  func data(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse) {
    if request.httpMethod == "GET", let url = request.url,
      let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
    {
      keys.append(request.value(forHTTPHeaderField: "Authorization") ?? "")
      return (Data(#"{"data":[{"id":"fixture"},{"id":"fixture-mini"}]}"#.utf8), response)
    }
    guard let url = request.url,
      let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil),
      let body = request.httpBody,
      let payload = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
      let messages = payload["messages"] as? [[String: String]],
      let userPrompt = messages.last?["content"]
    else { throw FetchError(reason: "invalid request") }
    let systemPrompt = messages.first(where: { $0["role"] == "system" })?["content"] ?? ""
    let prompt = systemPrompt.isEmpty ? userPrompt : systemPrompt + "\n\n" + userPrompt
    keys.append(request.value(forHTTPHeaderField: "Authorization") ?? "")
    prompts.append(prompt)
    let reply: String
    if let start = userPrompt.range(of: "The input:\n", options: .backwards),
      let inputs = try? JSONDecoder().decode([String: [String]].self, from: Data(userPrompt[start.upperBound...].utf8)),
      let lines = inputs["lines"]
    {
      translationInputs.append(lines)
      active += 1
      peak = max(peak, active)
      defer { active -= 1 }
      await batches.wait()
      try? await Task.sleep(for: lines.first?.hasPrefix("#") == true ? .milliseconds(110) : .milliseconds(45))
      let echoed = echoes > 0
      if echoed { echoes -= 1 }
      let json = try? JSONEncoder().encode(["lines": lines.map { echoed ? $0 : "translated " + $0 }])
      reply = String(decoding: json ?? Data(), as: UTF8.self)
    } else if userPrompt.contains("list at most 20 key domain terms") {
      let snippet = userPrompt.split(separator: "\n").last.map(String.init) ?? "domain"
      reply = "- glossary: \(snippet)"
    } else if userPrompt.contains("The blocks:") {
      await looks.wait()
      let leftovers = userPrompt.components(separatedBy: "The blocks:\n").last?.split(separator: "\n").enumerated()
        .filter { $0.element.contains("Continue reading") }.map { "\($0.offset + 1)" }
      let drop = (leftovers ?? []).joined(separator: ",")
      reply = #"{"drop":[\#(drop)],"headings":[],"code":[],"terms":"- glossary: queueing"}"#
    } else if userPrompt.contains(#"{"chapters":"#) {
      reply = #"{"chapters":[{"start":0,"title":"Model chapter"}]}"#
    } else if userPrompt.contains(#"{"keyPoints":"#) {
      active += 1
      peak = max(peak, active)
      defer { active -= 1 }
      await waitForPermit()
      if userPrompt.contains("The candidates:") {
        reply =
          #"{"keyPoints":[{"id":1,"title":"First","reason":"A"},"#
          + #"{"id":2,"title":"Second","reason":"B"},{"id":3,"title":"Third","reason":"C"}]}"#
      } else if userPrompt.contains("The article:") {
        let numbers = userPrompt.matches(of: /\[(\d+)\]/).prefix(3).compactMap { Int($0.output.1) }
        let items = numbers.enumerated().map { idx, num in
          #"{"passage":\#(num),"title":"P\#(idx + 1)","reason":"R\#(idx + 1)"}"#
        }
        reply = #"{"keyPoints":[\#(items.joined(separator: ","))]}"#
      } else {
        reply =
          #"{"keyPoints":[{"start":0,"end":1,"title":"First","reason":"A"},"#
          + #"{"start":2,"end":3,"title":"Second","reason":"B"},{"start":4,"end":5,"title":"Third","reason":"C"}]}"#
      }
    } else {
      reply = "OK"
    }
    do {
      let data = try JSONEncoder().encode(["choices": [["message": ["content": reply]]]])
      return (data, response)
    } catch {
      throw FetchError(reason: "could not encode fake reply")
    }
  }

  func download(_ request: URLRequest, progress: @escaping @Sendable (Fraction?) -> Void) async throws(FetchError)
    -> URL
  {
    throw FetchError(reason: "no downloads")
  }
}
