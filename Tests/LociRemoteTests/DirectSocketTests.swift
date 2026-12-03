import Foundation
import Network
import Synchronization
import Testing

@testable import LociRemote

@Suite(.timeLimit(.minutes(1)))
struct DirectSocketTests {
  @Test func textAndBinaryMessagesArriveOnTheOtherEndInOrder() async throws {
    try await Self.connected { client, server in
      try await client.send(.text("hello"))
      try await client.send(.binary(Data([1, 2, 3])))
      try await server.send(.binary(Data(repeating: 9, count: 200_000)))

      #expect(try await server.receive() == .text("hello"))
      #expect(try await server.receive() == .binary(Data([1, 2, 3])))
      #expect(try await client.receive() == .binary(Data(repeating: 9, count: 200_000)))
    }
  }

  @Test func aPingReturnsOnceTheOtherEndAnswers() async throws {
    try await Self.connected { client, server in
      try await client.ping()
    }
  }

  @Test func closingOneEndEndsTheOtherWithTheSameCode() async throws {
    try await Self.connected { client, server in
      await client.close(code: 4100)

      await #expect(throws: SocketError.closed(code: 4100)) { _ = try await server.receive() }
      await #expect(throws: SocketError.closed(code: 4100)) { try await client.send(.text("late")) }
    }
  }

  /// A listener on this machine's loopback address and a client connected to it.
  static func connected(_ body: (any LociRemote.WebSocket, any MessageSocket) async throws -> Void) async throws {
    let accepted = Mailbox<any MessageSocket>()
    let listener = try NetworkListener(
      using: .parameters { TLV { TCP() } }.localEndpoint(.hostPort(host: "127.0.0.1", port: .any)))
    let serving = Task {
      try? await DirectSocket.serve(listener) { socket in
        await accepted.put(socket)
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
      }
    }
    defer { serving.cancel() }
    var port = listener.port
    for _ in 0..<500 where port == nil || port == .any {
      try await Task.sleep(for: .milliseconds(10))
      port = listener.port
    }
    let bound = try #require(port)
    let client = try await DirectSocket.open(
      NetworkConnection(to: .hostPort(host: "127.0.0.1", port: bound)) { TLV { TCP() } })
    let opened = client
    let server = try #require(await accepted.take())
    try await body(opened, server)
    await opened.close(code: 1000)
  }
}
