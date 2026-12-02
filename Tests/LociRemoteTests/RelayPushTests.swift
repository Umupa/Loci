import Foundation
import LociModel
import LociTestSupport
import Testing

@testable import LociRemote

/// Pushes a Mac hands to alma-relay on its own registration, in the relay's format, and what Apple answered.
@Suite(.timeLimit(.minutes(1)))
struct RelayPushTests {
  static let token = Data(repeating: 0xAB, count: 32)
  static let target = PushTarget(token: token, environment: .sandbox)
  static let alert = PushEnvelope.alert(Data([1, 2]), category: "loci.card", thread: MachineID(publicKey: Data([7])))

  /// Runs `body` with an agent registered on `relay`, its events open throughout.
  static func registered(
    on relay: LoopbackRelay, clock: any Clock<Duration> = ContinuousClock(),
    _ body: (RelayAgent, inout AsyncStream<AgentEvent>.AsyncIterator) async throws -> Void
  ) async throws {
    let agent = RelayAgent(
      relay: relay.relay, token: RelayAgentTests.token, dialer: relay, heartbeat: RelayAgentTests.quick,
      backoff: RelayAgentTests.soon, clock: clock)
    let stream = agent.run()
    var events = stream.makeAsyncIterator()
    guard case .registered = await events.next() else { throw Unexpected() }
    try await body(agent, &events)
    withExtendedLifetime(stream) {}
  }

  @Test func aPushGoesInTheRelaysFormat() throws {
    let envelope = PushEnvelope.background(Data([3]), thread: MachineID(publicKey: Data([7])))
    let frame = AgentFrame.push(id: "p1", [PushNotification(envelope, to: Self.target)]).encoded(proto: 3)

    guard case .text(let text) = frame,
      let json = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
      let notification = (json["notifications"] as? [[String: Any]])?.first
    else { throw Unexpected() }

    #expect(json["t"] as? String == "push")
    #expect(json["id"] as? String == "p1")
    #expect(notification["token"] as? String == String(repeating: "ab", count: 32))
    #expect(notification["environment"] as? String == "development")
    #expect(notification["pushType"] as? String == "background")
    #expect(notification["priority"] as? Int == 5)
    #expect((notification["payload"] as? [String: Any])?["aps"] != nil)
    #expect(notification["collapseId"] == nil)
  }

  @Test func applesAcceptanceIsSent() async throws {
    let relay = LoopbackRelay()
    try await Self.registered(on: relay) { agent, _ in
      #expect(await agent.push(Self.alert, to: Self.target) == .sent)
    }

    #expect(await relay.pushes == [RecordedPush(target: Self.target, envelope: Self.alert)])
  }

  @Test func aTokenAppleNoLongerKnowsIsGone() async throws {
    let relay = LoopbackRelay()
    await relay.forget(token: Self.token)
    try await Self.registered(on: relay) { agent, _ in
      #expect(await agent.push(Self.alert, to: Self.target) == .tokenGone)
    }
  }

  @Test func aTokenThatIsNoTokenIsGone() async throws {
    let relay = LoopbackRelay()
    try await Self.registered(on: relay) { agent, _ in
      let short = PushTarget(token: Data([1, 2, 3]), environment: .sandbox)
      #expect(await agent.push(Self.alert, to: short) == .tokenGone)
    }
    #expect(await relay.pushes.isEmpty)
  }

  @Test func aRelayWithoutAKeyIsNotAskedAgainUntilItIsRegisteredWithAnew() async throws {
    let relay = LoopbackRelay()
    await relay.forwardPushes(.unsupported)
    try await Self.registered(on: relay) { agent, events in
      #expect(await agent.push(Self.alert, to: Self.target) == .unsupported)

      await relay.forwardPushes(.apple)
      #expect(await agent.push(Self.alert, to: Self.target) == .unsupported)
      #expect(await relay.pushes.isEmpty)

      await relay.restart()
      while let event = await events.next() {
        if case .registered = event { break }
      }
      #expect(await agent.push(Self.alert, to: Self.target) == .sent)
    }
  }

  @Test func aRelayThatNeverAnswersFailsThePush() async throws {
    let relay = LoopbackRelay()
    await relay.forwardPushes(.unanswered)
    let clock = ManualClock()
    try await Self.registered(on: relay, clock: clock) { agent, _ in
      async let outcome = agent.push(Self.alert, to: Self.target)
      await clock.sleeperArrives(sleepingAtLeast: RelayAgent.pushPatience)
      clock.advance(by: RelayAgent.pushPatience)

      guard case .failed = await outcome else { throw Unexpected() }
    }
  }

  @Test func aPushWaitingWhenTheRelayIsLostFails() async throws {
    let relay = LoopbackRelay()
    await relay.forwardPushes(.unanswered)
    try await Self.registered(on: relay) { agent, _ in
      async let outcome = agent.push(Self.alert, to: Self.target)
      try await Task.sleep(for: .milliseconds(50))
      await relay.restart()

      guard case .failed = await outcome else { throw Unexpected() }
    }
  }

  @Test func aMacNotOnTheRelayCannotPush() async {
    let relay = LoopbackRelay()
    let agent = RelayAgent(relay: relay.relay, token: RelayAgentTests.token, dialer: relay)

    #expect(await agent.push(Self.alert, to: Self.target) == .failed("not on the relay"))
  }

  @Test func whatAppleAnsweredBecomesTheOutcome() {
    let token = String(repeating: "ab", count: 32)
    #expect(PushResult(token: token, status: 200, reason: nil).outcome == .sent)
    #expect(PushResult(token: token, status: 410, reason: "Unregistered").outcome == .tokenGone)
    #expect(PushResult(token: token, status: 400, reason: "BadDeviceToken").outcome == .tokenGone)
    #expect(PushResult(token: token, status: 0, reason: "ApnsUnsupported").outcome == .unsupported)
    #expect(PushResult(token: token, status: 429, reason: "TooManyRequests").outcome == .failed("429 TooManyRequests"))
    #expect(PushResult(token: token, status: 0, reason: nil).outcome == .failed("0"))
    #expect(PushAnswer.results([]).outcome == .failed("the relay answered nothing"))
  }
}
