import Foundation
import LociMedia
import LociModel
import Testing

@testable import LociHost

/// A host whose model service answers chats from `network`, with keys in memory.
func withChatHost(
  _ network: ChatModelNetwork = ChatModelNetwork(), _ body: (LocalHost, ChatModelNetwork) async throws -> Void
) async throws {
  let world = MediaWorld()
  defer { world.place.remove() }
  try world.install()
  let media = world.environment(transcriber: FakeTranscriber([]), agent: false).media
  let environment = HostEnvironment(
    newID: { world.world.nextID() }, now: { TestWorld.instant }, discard: .permanently, media: media,
    modelKeys: MemoryModelKeys(), modelClient: ModelClient(network: network, pause: { _ in }), modelParallelism: 2)
  let host = try await LocalHost.start(root: world.place.root, database: world.place.database, environment: environment)
  do {
    try await body(host, network)
  } catch {
    await host.close()
    throw error
  }
  await host.close()
}

/// A model service that streams each answer in the pieces it is given, holding after the first piece while `held`
/// is closed, or refuses with a message.
actor ChatModelNetwork: Network {
  let held = Latch(open: true)
  private var pieces = ["The elephants ", "have **long** trunks."]
  private var refusal: String?
  private(set) var bodies: [[String: Any]] = []

  func answer(_ pieces: [String]) { self.pieces = pieces }
  func refuse(_ message: String?) { refusal = message }

  /// The messages of each request, as role and content.
  var conversations: [[[String]]] {
    bodies.map { body in
      (body["messages"] as? [[String: String]] ?? []).map { [$0["role"] ?? "", $0["content"] ?? ""] }
    }
  }

  func data(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse) {
    throw FetchError(reason: "only streams")
  }

  func streamLines(for request: URLRequest) async throws(FetchError)
    -> (AsyncThrowingStream<String, any Error>, HTTPURLResponse)
  {
    guard let url = request.url, let body = request.httpBody,
      let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
    else { throw FetchError(reason: "invalid request") }
    bodies.append(json)
    if let refusal {
      let response = HTTPURLResponse(url: url, statusCode: 400, httpVersion: nil, headerFields: nil)
      let error = #"{"error":{"message":"\#(refusal)"}}"#
      return (
        AsyncThrowingStream {
          $0.yield(error)
          $0.finish()
        }, response ?? HTTPURLResponse()
      )
    }
    let lines = pieces.map { piece in
      let delta = (try? JSONEncoder().encode(["choices": [["delta": ["content": piece]]]])) ?? Data()
      return "data: " + String(decoding: delta, as: UTF8.self)
    }
    let held = held
    let stream = AsyncThrowingStream<String, any Error> { continuation in
      let task = Task {
        for (index, line) in lines.enumerated() {
          if index == 1 { await held.wait() }
          continuation.yield(line)
        }
        continuation.yield("data: [DONE]")
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
    let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
    return (stream, response ?? HTTPURLResponse())
  }

  func download(_ request: URLRequest, progress: @escaping @Sendable (Fraction?) -> Void) async throws(FetchError)
    -> URL
  {
    throw FetchError(reason: "no downloads")
  }
}
