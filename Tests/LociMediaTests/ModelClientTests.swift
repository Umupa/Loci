import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociMedia

struct ModelClientTests {
  @Test(arguments: ModelAPI.allCases)
  func aProbeUsesTheProvidersEndpointAndProtocol(api: ModelAPI) async throws {
    let network = ModelNetwork()
    let client = ModelClient(network: network)
    _ = try await client.answer("Reply with OK.", using: try service(api), key: "test-key")
    let request = try #require(await network.requests.first)
    #expect(request.url?.host() == "models.example.test")
    #expect(request.httpMethod == "POST")
    #expect(request.url?.path() == (api == .anthropic ? "/base/v1/messages" : "/base/chat/completions"))
    #expect(request.value(forHTTPHeaderField: "x-api-key") == (api == .anthropic ? "test-key" : nil))
    #expect(request.value(forHTTPHeaderField: "Authorization") == (api == .anthropic ? nil : "Bearer test-key"))
    #expect(request.value(forHTTPHeaderField: "anthropic-version") == (api == .anthropic ? "2023-06-01" : nil))
    let body = try #require(request.httpBody)
    let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    #expect(json["model"] as? String == "test-model")
    #expect(json["max_tokens"] as? Int == (api == .anthropic ? 8192 : nil))
  }

  @Test(arguments: ModelAPI.allCases)
  func aConversationGoesAsItsTurnsInOrderAfterTheSystemPrompt(api: ModelAPI) throws {
    let turns = [ModelTurn(.user, "What is it?"), ModelTurn(.assistant, "A zoo."), ModelTurn(.user, "Which one?")]
    let request = try ModelClient.completionRequest(
      turns, system: "About a video.", using: try service(api), key: "k", temperature: nil, cacheSystem: true,
      stream: true, timeout: 30)
    let body = try #require(request.httpBody)
    let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    let messages = try #require(json["messages"] as? [[String: String]])
    let said = messages.map { [$0["role"] ?? "", $0["content"] ?? ""] }
    let expected = [["user", "What is it?"], ["assistant", "A zoo."], ["user", "Which one?"]]
    #expect(said == (api == .anthropic ? expected : [["system", "About a video."]] + expected))
  }

  @Test func aTestSaysHowLongTheAnswerTook() async throws {
    let clock = ModelTestClock()
    let network = ModelNetwork(answering: { clock.advance(by: .milliseconds(312)) })
    let client = ModelClient(network: network, clock: { clock.now })
    #expect(try await client.test(try service(.openAI), key: "test-key") == .milliseconds(312))
  }

  @Test func aFailedRequestSaysTheStatusAndTheServicesMessageWithoutTheKey() async throws {
    let network = ModelNetwork(
      status: 400, body: #"{"error":{"message":"Model deepseek-x does not exist for key test-key"}}"#)
    let client = ModelClient(network: network)
    await #expect(throws: FetchError(reason: "HTTP 400: Model deepseek-x does not exist for key …")) {
      try await client.test(try service(.openAI), key: "test-key")
    }
    let refused = ModelClient(network: ModelNetwork(status: 401, body: "<html>no</html>"))
    await #expect(throws: FetchError(reason: "HTTP 401", needsLogin: true)) {
      try await refused.test(try service(.openAI), key: "test-key")
    }
  }

  @Test func aServiceLimitingRequestsIsAskedAgainAfterAPause() async throws {
    let network = ModelNetwork(refusals: [429, 503])
    let waits = Waits()
    let client = ModelClient(network: network, pause: { await waits.record($0) }, jitter: { 1.0 })
    #expect(try await client.answer("Translate.", using: try service(.openAI), key: "k") == "OK")
    #expect(await network.requests.count == 3)
    #expect(await waits.seen == [.seconds(1), .seconds(2)])
  }

  @Test func aServiceStillBusyAfterFourMoreTriesFails() async throws {
    let network = ModelNetwork(status: 429)
    let client = ModelClient(network: network, pause: { _ in }, jitter: { 1.0 })
    await #expect(throws: FetchError(reason: "HTTP 429")) {
      try await client.answer("Translate.", using: try service(.openAI), key: "k")
    }
    #expect(await network.requests.count == 5)
  }

  @Test func realHTTPServerRetries429And503AndPreserves400ErrorBody() async throws {
    let retryHost = ScriptedServer.host(answering: [
      .init(status: 429, headers: ["Retry-After": "1"], chunks: [Data(#"{"error":{"message":"slow down"}}"#.utf8)]),
      .init(status: 503, chunks: [Data("busy".utf8)]),
      .init(status: 200, chunks: [Data(#"{"choices":[{"message":{"content":"Recovered"}}]}"#.utf8)]),
    ])
    let waits = Waits()
    let network = SystemNetwork(session: ScriptedServer.session())
    let client = ModelClient(network: network, pause: { await waits.record($0) }, jitter: { 1.0 })
    var provider = ModelProvider(custom: EntityID(), api: .openAI)
    provider.address = ModelAddress("https://\(retryHost.host()!)/v1")
    let svc = ModelService(on: provider, at: try #require(provider.address), model: "test-model")
    #expect(try await client.answer("Hi", using: svc, key: "secret-key") == "Recovered")
    #expect(ScriptedServer.requests(to: retryHost).count == 3)
    #expect(await waits.seen.first == .seconds(1))

    let badHost = ScriptedServer.host(answering: [
      .init(
        status: 400,
        chunks: [Data(#"{"error":{"message":"Invalid key secret-key for model"}}"#.utf8)])
    ])
    provider.address = ModelAddress("https://\(badHost.host()!)/v1")
    let badSvc = ModelService(on: provider, at: try #require(provider.address), model: "test-model")
    await #expect(throws: FetchError(reason: "HTTP 400: Invalid key … for model")) {
      try await client.answer("Hi", using: badSvc, key: "secret-key")
    }
    #expect(ScriptedServer.requests(to: badHost).count == 1)
  }

  @Test func streamingParsesOpenAIAndAnthropicSSEAndSystemMessages() async throws {
    let openAIHost = ScriptedServer.host(answering: [
      .init(
        status: 200,
        headers: ["Content-Type": "text/event-stream"],
        chunks: [
          Data("data: {\"choices\":[{\"delta\":{\"content\":\"Hel\"}}]}\n\n".utf8),
          Data("data: {\"choices\":[{\"delta\":{\"content\":\"lo\"}}]}\n\ndata: [DONE]\n\n".utf8),
        ])
    ])
    let client = ModelClient(network: SystemNetwork(session: ScriptedServer.session()), pause: { _ in })
    var provider = ModelProvider(custom: EntityID(), api: .openAI)
    provider.address = ModelAddress("https://\(openAIHost.host()!)/v1")
    let openAISvc = ModelService(on: provider, at: try #require(provider.address), model: "m")
    var collected = ""
    for try await chunk in client.streamAnswer(
      "Hi", system: "Be brief.", using: openAISvc, key: "k", temperature: 0.15)
    {
      collected += chunk
    }
    #expect(collected == "Hello")

    let anthropicHost = ScriptedServer.host(answering: [
      .init(
        status: 200,
        headers: ["Content-Type": "text/event-stream"],
        chunks: [
          Data(
            "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"Bon\"}}\n\n"
              .utf8),
          Data(
            "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"jour\"}}\n\n"
              .utf8),
        ])
    ])
    var aProvider = ModelProvider(custom: EntityID(), api: .anthropic)
    aProvider.address = ModelAddress("https://\(anthropicHost.host()!)/v1")
    let aSvc = ModelService(on: aProvider, at: try #require(aProvider.address), model: "claude")
    var aCollected = ""
    for try await chunk in client.streamAnswer("Hi", system: "System.", using: aSvc, key: "k", temperature: 0.15) {
      aCollected += chunk
    }
    #expect(aCollected == "Bonjour")
  }

  @Test func aRefusedRequestIsNotAskedAgain() async throws {
    let network = ModelNetwork(status: 400, body: #"{"error":{"message":"bad model"}}"#)
    let client = ModelClient(network: network, pause: { _ in })
    await #expect(throws: FetchError.self) {
      try await client.answer("Translate.", using: try service(.openAI), key: "k")
    }
    #expect(await network.requests.count == 1)
  }

  @Test func listingModelsOnAnOpenAICompatibleServiceReadsTheirIds() async throws {
    let network = ModelNetwork(body: #"{"object":"list","data":[{"id":"deepseek-chat"},{"id":"deepseek-reasoner"}]}"#)
    let client = ModelClient(network: network)
    let address = try #require(ModelAddress("https://api.deepseek.com"))
    #expect(try await client.models(api: .openAI, at: address, key: "k") == ["deepseek-chat", "deepseek-reasoner"])
    let request = try #require(await network.requests.first)
    #expect(request.httpMethod == "GET")
    #expect(request.url?.absoluteString == "https://api.deepseek.com/models")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer k")
  }

  @Test func listingAnthropicModelsSendsTheKeyAndVersionAndFollowsPages() async throws {
    let network = ModelNetwork(pages: [
      #"{"data":[{"id":"claude-a","display_name":"A"}],"has_more":true,"last_id":"claude-a"}"#,
      #"{"data":[{"id":"claude-b","display_name":"B"}],"has_more":false,"last_id":"claude-b"}"#,
    ])
    let client = ModelClient(network: network)
    let address = try #require(ModelAddress("https://api.anthropic.com"))
    #expect(try await client.models(api: .anthropic, at: address, key: "k") == ["claude-a", "claude-b"])
    let requests = await network.requests
    #expect(
      requests.map { $0.url?.absoluteString } == [
        "https://api.anthropic.com/v1/models?limit=1000",
        "https://api.anthropic.com/v1/models?limit=1000&after_id=claude-a",
      ])
    #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "x-api-key") == "k" })
    #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01" })
  }

  private func service(_ api: ModelAPI) throws -> ModelService {
    var provider = ModelProvider(custom: EntityID(), api: api)
    provider.address = ModelAddress("https://models.example.test/base")
    return ModelService(on: provider, at: try #require(provider.address), model: "test-model")
  }
}

private actor ModelNetwork: Network {
  let status: Int
  var refusals: [Int]
  var pages: [String]
  let answering: @Sendable () -> Void
  var requests: [URLRequest] = []

  /// Answers `status` with `body`, after answering the first requests with `refusals`.
  init(
    status: Int = 200, refusals: [Int] = [], body: String? = nil, pages: [String] = [],
    answering: @escaping @Sendable () -> Void = {}
  ) {
    self.status = status
    self.refusals = refusals
    self.pages = body.map { [$0] } ?? pages
    self.answering = answering
  }

  func data(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse) {
    requests.append(request)
    answering()
    let status = refusals.isEmpty ? status : refusals.removeFirst()
    guard let url = request.url,
      let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
    else { throw FetchError(reason: "missing URL") }
    if !pages.isEmpty { return (Data(pages.removeFirst().utf8), response) }
    let body =
      request.value(forHTTPHeaderField: "x-api-key") == nil
      ? #"{"choices":[{"message":{"content":"OK"}}]}"#
      : #"{"content":[{"type":"thinking"},{"type":"text","text":"OK"}]}"#
    return (Data(body.utf8), response)
  }

  func download(_ request: URLRequest, progress: @escaping @Sendable (Fraction?) -> Void) async throws(FetchError)
    -> URL
  {
    throw FetchError(reason: "no downloads")
  }
}

private final class ModelTestClock: Sendable {
  private let elapsed = Mutex(Duration.zero)

  var now: Duration { elapsed.withLock { $0 } }

  func advance(by duration: Duration) {
    elapsed.withLock { $0 += duration }
  }
}

private actor Waits {
  var seen: [Duration] = []

  func record(_ wait: Duration) {
    seen.append(wait)
  }
}
