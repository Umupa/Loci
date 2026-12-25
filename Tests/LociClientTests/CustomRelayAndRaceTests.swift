import Foundation
import LociClient
import LociModel
import LociRemote
import Synchronization
import Testing

/// Self-hosted relay discovery via invite QR/link, live client relay switching, Happy-Eyeballs LAN-vs-relay racing,
/// Tailscale/CGNAT tunnel exclusion, and pre-warmed data channels.
@Suite(.timeLimit(.minutes(1)))
struct CustomRelayAndRaceTests {
  @Test func legacyTailscaleAndCGNATAddressesDecodeWithoutBeingProbedOrHijackingRelay() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let lan = LoopbackLAN()
      let studio = try await FakeMac(
        "Mac Studio", on: relay, answer: .welcome,
        nearby: FakeMac.Nearby(lan: lan, direct: true, givesAddresses: false))
      var peer = studio.peer
      peer.addresses = [
        DirectAddress(host: "100.101.102.103", port: 47_613, kind: .tunnel),
        DirectAddress(host: "studio.tail1234.ts.net", port: 47_613, kind: .tunnel),
      ]
      try folder.saveRoster([peer])
      let reloaded = try #require(folder.roster().first)
      #expect(reloaded.addresses.count == 2)

      let member = await lan.device()
      await lan.leave(member)
      let phone = try Client(
        on: relay, folder: folder,
        direct: DirectAccess(
          discovery: member, changes: UnchangingNetwork(), patience: .seconds(5), probe: .milliseconds(300)))
      let started = ContinuousClock.now
      await phone.paired.start()
      defer { Task { await phone.paired.stop() } }

      let link = await firstOf(phone.paired.macs()) { $0.first?.link == .connected(.relay) }?.first?.link
      let elapsed = started.duration(to: ContinuousClock.now)

      #expect(link == .connected(.relay))
      #expect(await lan.directDials(to: studio.machine.id) == 0)
      #expect(elapsed < .seconds(1))
      await phone.paired.stop()
    }
  }

  @Test func happyEyeballsConnectsThroughRelayWithoutWaitingForBlackholedRememberedLANTimeout() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome)
      var peer = studio.peer
      peer.addresses = [DirectAddress(host: "192.168.99.20", port: 47_613, kind: .lan)]
      try folder.saveRoster([peer])

      let blackhole = BlackholeDiscovery()
      let phone = try Client(
        on: relay, folder: folder,
        direct: DirectAccess(
          discovery: blackhole, changes: UnchangingNetwork(), patience: .seconds(3), probe: .milliseconds(300)))
      let started = ContinuousClock.now
      await phone.paired.start()

      let link = await firstOf(phone.paired.macs()) { $0.first?.link == .connected(.relay) }?.first?.link
      let elapsed = started.duration(to: ContinuousClock.now)

      #expect(link == .connected(.relay))
      #expect(blackhole.dials.withLock { $0 } == 1)
      #expect(elapsed < .milliseconds(800), "Happy-Eyeballs took \(elapsed) instead of racing past 3s LAN timeout")
      await phone.paired.stop()
    }
  }

  @Test func iphoneLearnsSelfHostedRelayAutomaticallyFromInviteAndHotSwitchesOnOverride() async throws {
    try await Client.withFolder { folder in
      let builtInRelay = LoopbackRelay()
      let selfHostedOne = LoopbackRelay()
      let selfHostedTwo = LoopbackRelay()
      let router = MultiRelayDialer([
        "wss://default.relay.invalid": builtInRelay,
        "wss://relay1.selfhosted.example": selfHostedOne,
        "wss://relay2.selfhosted.example": selfHostedTwo,
      ])

      let macKey = try DeviceKey()
      let mac = Machine(id: macKey.machineID, name: "Home Studio", model: .studio)
      let secret = Data(repeating: 5, count: 32)
      let relayOneURL = try #require(URL(string: "wss://relay1.selfhosted.example"))
      let relayTwoURL = try #require(URL(string: "wss://relay2.selfhosted.example"))

      let hostOne = SelfHostedMac(
        machine: mac, key: macKey, secret: secret, relayURL: relayOneURL, dialer: router, loop: selfHostedOne)
      await hostOne.start()
      let hostTwo = SelfHostedMac(
        machine: mac, key: macKey, secret: secret, relayURL: relayTwoURL, dialer: router, loop: selfHostedTwo)
      await hostTwo.start()

      let phoneKey = try DeviceKey()
      let phone = PairedMacs(
        as: .phone(Phone(id: PhoneID(publicKey: phoneKey.publicKey), name: "iPhone")),
        key: phoneKey,
        access: RelayAccess(
          optionalRelay: nil, dialer: router,
          heartbeat: Heartbeat(interval: .seconds(5), missesAllowed: 3, dialTimeout: .milliseconds(500)),
          backoff: Backoff(first: .milliseconds(10), longest: .milliseconds(50))),
        folder: folder,
        now: { Client.now })
      await phone.start()

      let invite = try #require(
        Invite(
          id: EntityID(), name: mac.name, model: mac.model, address: macKey.address, secret: secret,
          expires: Timestamp(millisecondsSince1970: Client.now.millisecondsSince1970 + 60_000),
          relayURL: relayOneURL))
      let scanned = try #require(Invite(pasted: invite.link))
      let pairedMachine = try await phone.accept(scanned)

      #expect(pairedMachine == mac)
      #expect(await phone.relayURL(for: mac.id) == relayOneURL)
      #expect(folder.roster().first?.relayURL == relayOneURL)
      #expect(await firstOf(phone.macs()) { $0.first?.link == .connected(.relay) } != nil)
      #expect(await builtInRelay.clientDials(to: macKey.routeToken) == 0)
      #expect(await selfHostedOne.clientDials(to: macKey.routeToken) >= 2)

      let remoteHost = phone.open(mac.id)
      await #expect(throws: FakeMac.served) { _ = try await remoteHost.run(ListItems()) }

      let updated = try await phone.setRelayURL("https://relay2.selfhosted.example/", for: mac.id)
      #expect(updated == relayTwoURL)
      #expect(folder.roster().first?.relayURL == relayTwoURL)
      #expect(await until { await selfHostedTwo.clientDials(to: macKey.routeToken) >= 1 })
      await #expect(throws: FakeMac.served) { _ = try await remoteHost.run(ListItems()) }

      await phone.stop()
      await hostOne.stop()
      await hostTwo.stop()
    }
  }

  @Test func prewarmDataOpensAuthenticatedDataLaneBeforeFirstMediaCommand() async throws {
    try await Client.withFolder { folder in
      let relay = LoopbackRelay()
      let studio = try await FakeMac("Mac Studio", on: relay, answer: .welcome)
      try folder.saveRoster([studio.peer])
      let key = try DeviceKey()
      let paired = PairedMacs(
        as: .phone(Phone(id: PhoneID(publicKey: key.publicKey), name: "iPhone")),
        key: key,
        access: RelayAccess(
          relay: relay.relay, dialer: relay,
          heartbeat: Heartbeat(interval: .seconds(5), missesAllowed: 3, dialTimeout: .milliseconds(500)),
          prewarmData: true),
        folder: folder,
        now: { Client.now })
      await paired.start()

      #expect(await until { await relay.clientDials(to: studio.key.routeToken) == 2 })
      await paired.stop()
    }
  }
}

private final class BlackholeDiscovery: NearbyDiscovery {
  let dials = Mutex(0)

  func advertise(
    _ mac: NearbyMac, listening: @escaping @Sendable (UInt16) async -> Void,
    serving: @escaping @Sendable (any WebSocket, Route) async -> Void
  ) async {}

  func browse() -> AsyncStream<[Sighting]> {
    AsyncStream { $0.yield([]) }
  }

  func dial(_ sighting: Sighting) async throws(SocketError) -> any WebSocket {
    dials.withLock { $0 += 1 }
    try? await Task.sleep(for: .seconds(60))
    throw .timedOut
  }
}

private final class MultiRelayDialer: SocketDialer {
  let relays: [String: LoopbackRelay]

  init(_ relays: [String: LoopbackRelay]) {
    self.relays = relays
  }

  func dial(_ url: URL) async throws(SocketError) -> any WebSocket {
    guard let scheme = url.scheme, let host = url.host else { throw .notOnRelay }
    let key = "\(scheme)://\(host)"
    guard let target = relays[key] else { throw .notOnRelay }
    return try await target.dial(url)
  }
}

private final class SelfHostedMac: Sendable {
  let machine: Machine
  let key: DeviceKey
  let secret: Data
  let relayURL: URL
  let dialer: MultiRelayDialer
  let loop: LoopbackRelay
  private let task = Mutex<Task<Void, Never>?>(nil)

  init(
    machine: Machine, key: DeviceKey, secret: Data, relayURL: URL, dialer: MultiRelayDialer, loop: LoopbackRelay
  ) {
    self.machine = machine
    self.key = key
    self.secret = secret
    self.relayURL = relayURL
    self.dialer = dialer
    self.loop = loop
  }

  func start() async {
    let agent = RelayAgent(relay: Relay(address: relayURL, registrationKey: nil), token: key.routeToken, dialer: dialer)
    let machine = machine
    let key = key
    let secret = secret
    let relayURL = relayURL
    let running = Task {
      for await event in agent.run() {
        guard case .connection(let socket) = event else { continue }
        Task {
          guard
            let answered = try? await Greeting.answer(
              socket, as: key,
              decide: { hello in
                switch hello.purpose {
                case .invite: .welcome(machine, preSharedKey: secret)
                case .open, .pair: .welcome(machine, preSharedKey: nil)
                }
              })
          else { return }
          switch answered.purpose {
          case .invite:
            _ = try? await answered.channel.receive()
          case .open:
            while let message = try? await answered.channel.receive() {
              switch Frame(message) {
              case .call(let id, _, _):
                try? await answered.channel.send(Frame.failure(id: id, FakeMac.served).encoded)
              case .subscribe(let id, let name, _):
                if name == DirectAddress.feed {
                  let empty = (try? JSONEncoder().encode([DirectAddress]())) ?? Data()
                  try? await answered.channel.send(Frame.feed(id: id, body: empty).encoded)
                } else if name == RelaySettings.feed {
                  let list = (try? JSONEncoder().encode([relayURL.absoluteString])) ?? Data()
                  try? await answered.channel.send(Frame.feed(id: id, body: list).encoded)
                } else {
                  try? await answered.channel.send(Frame.failure(id: id, FakeMac.served).encoded)
                }
              default:
                continue
              }
            }
          case .pair:
            break
          }
        }
      }
    }
    task.withLock { $0 = running }
    await loop.registration(of: key.routeToken)
  }

  func stop() async {
    task.withLock {
      $0?.cancel()
      $0 = nil
    }
  }
}
