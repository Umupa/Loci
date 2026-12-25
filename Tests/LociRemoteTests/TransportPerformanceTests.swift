import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociRemote

/// Self-hosted relay invite encoding, lane priority headers, and multi-megabyte pipelined Noise channel streaming.
@Suite(.timeLimit(.minutes(1)))
struct TransportPerformanceTests {
  @Test func inviteWithoutCustomRelayStaysVersionOneAndDecodesCleanly() throws {
    let key = try DeviceKey()
    let id = EntityID()
    let secret = Data((0..<32).map(UInt8.init))
    let expires = Timestamp(millisecondsSince1970: 1_800_000_000_000)
    let invite = try #require(
      Invite(
        id: id, name: "Mac Studio", model: .studio, address: key.address, secret: secret, expires: expires))

    #expect(invite.relayURL == nil)
    let decoded = try #require(Invite(pasted: "  \(invite.link)\n"))
    #expect(decoded == invite)
    #expect(decoded.relayURL == nil)
    let rawBytes = try #require(Base64URL.decode(String(invite.link.dropFirst("loci://pair/".count))))
    #expect(rawBytes.first == 1)
  }

  @Test func inviteWithCustomSelfHostedRelayRoundTripsNormalizedRelayURL() throws {
    let key = try DeviceKey()
    let id = EntityID()
    let secret = Data(repeating: 9, count: 32)
    let expires = Timestamp(millisecondsSince1970: 1_800_000_000_000)
    let rawRelay = try #require(URL(string: "https://relay.selfhosted.example:8443/"))
    let invite = try #require(
      Invite(
        id: id, name: "家庭 Mac mini", model: .mini, address: key.address, secret: secret, expires: expires,
        relayURL: rawRelay))

    #expect(invite.relayURL?.absoluteString == "wss://relay.selfhosted.example:8443")
    let decoded = try #require(Invite(pasted: invite.link))
    #expect(decoded == invite)
    #expect(decoded.from.name == "家庭 Mac mini")
    #expect(decoded.from.model == .mini)
    #expect(decoded.relayURL?.absoluteString == "wss://relay.selfhosted.example:8443")
  }

  @Test func relaySettingsNormalizesWebSocketAndHTTPSchemesAndRejectsInvalidOnes() throws {
    #expect(try RelaySettings.parseURL(nil) == nil)
    #expect(try RelaySettings.parseURL("   ") == nil)
    #expect(try RelaySettings.parseURL("https://relay.kumi.im/")?.absoluteString == "wss://relay.kumi.im")
    #expect(try RelaySettings.parseURL("http://10.0.0.8:9090/")?.absoluteString == "ws://10.0.0.8:9090")
    #expect(try RelaySettings.parseURL("wss://relay.kumi.im/loci/")?.absoluteString == "wss://relay.kumi.im/loci")
    #expect(throws: HostError.self) { _ = try RelaySettings.parseURL("ftp://relay.kumi.im") }
    #expect(throws: HostError.self) { _ = try RelaySettings.parseURL("wss://") }
  }

  @Test func relayClientSendsLanePriorityHeaderToDialer() async throws {
    let base = LoopbackRelay()
    let recorder = HeaderRecordingDialer(base: base)
    let macKey = try DeviceKey()
    let agent = RelayAgent(relay: base.relay, token: macKey.routeToken, dialer: recorder)
    let events = agent.run()
    let hold = Task {
      for await _ in events {}
    }
    defer { hold.cancel() }
    await base.registration(of: macKey.routeToken)

    let controlSocket = try await RelayClient.open(
      base.relay, token: macKey.routeToken, lane: .control, dialer: recorder)
    let dataSocket = try await RelayClient.open(
      base.relay, token: macKey.routeToken, lane: .data, dialer: recorder)
    await controlSocket.close(code: 1000)
    await dataSocket.close(code: 1000)

    let seen = recorder.headers.withLock { $0 }
    #expect(seen.contains { $0["X-Loci-Lane"] == "control" })
    #expect(seen.contains { $0["X-Loci-Lane"] == "data" })
  }

  @Test func pipelinedSecureChannelStreamsMultiMegabyteChunksWithByteIntegrity() async throws {
    let relay = LoopbackRelay(proto: 3, window: 16 << 20)
    let hostKey = try DeviceKey()
    let phoneKey = try DeviceKey()
    let machine = Machine(id: hostKey.machineID, name: "Mac Studio", model: .studio)
    let phone = Phone(id: PhoneID(publicKey: phoneKey.publicKey), name: "iPhone")

    let chunkBytes = 1024 * 1024
    let chunkCount = 8
    var sampleBuffer = Data(count: chunkBytes)
    sampleBuffer.withUnsafeMutableBytes { buffer in
      guard let ptr = buffer.bindMemory(to: UInt8.self).baseAddress else { return }
      for i in 0..<chunkBytes {
        ptr[i] = UInt8(truncatingIfNeeded: i &* 31 &+ 7)
      }
    }
    let sample = sampleBuffer

    let agent = RelayAgent(relay: relay.relay, token: hostKey.routeToken, dialer: relay)
    let serverTask = Task {
      for await event in agent.run() {
        guard case .connection(let socket) = event else { continue }
        if let answered = try? await Greeting.answer(
          socket, as: hostKey, decide: { _ in .welcome(machine, preSharedKey: nil) })
        {
          for _ in 0..<chunkCount {
            _ = try? await answered.channel.receive()
            try? await answered.channel.send(sample)
          }
          await answered.channel.close()
          return
        }
      }
    }
    defer { serverTask.cancel() }
    await relay.registration(of: hostKey.routeToken)

    let clientSocket = try await RelayClient.open(
      relay.relay, token: hostKey.routeToken, lane: .data, dialer: relay)
    let greeted = try await Greeting.dial(
      clientSocket, as: phoneKey, phone: phone, to: hostKey.address, purpose: .open(.data))

    let clock = ContinuousClock()
    let started = clock.now
    var totalReceived = 0
    for index in 0..<chunkCount {
      try await greeted.channel.send(Data([UInt8(index)]))
      let received = try await greeted.channel.receive()
      #expect(received.count == chunkBytes)
      #expect(received == sample)
      totalReceived += received.count
    }
    let elapsed = started.duration(to: clock.now)
    await greeted.channel.close()

    #expect(totalReceived == chunkBytes * chunkCount)
    #expect(elapsed < .seconds(5))
  }
}

private final class HeaderRecordingDialer: SocketDialer {
  let base: LoopbackRelay
  let headers = Mutex<[[String: String]]>([])

  init(base: LoopbackRelay) {
    self.base = base
  }

  func dial(_ url: URL) async throws(SocketError) -> any WebSocket {
    headers.withLock { $0.append([:]) }
    return try await base.dial(url)
  }

  func dial(_ url: URL, headers: [String: String]) async throws(SocketError) -> any WebSocket {
    self.headers.withLock { $0.append(headers) }
    return try await base.dial(url)
  }
}
