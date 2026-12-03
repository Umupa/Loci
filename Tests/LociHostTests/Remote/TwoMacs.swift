import Foundation
import LociClient
import LociModel
import LociRemote
import LociStore
import LociTestSupport
import Synchronization
import Testing

@testable import LociHost

/// Two Macs in one process: each with its own Loci folder, host and roster, meeting through one
/// in-process relay, and on one in-process local network when the setting puts them there.
struct TwoMacs {
  let relay: LoopbackRelay
  let studio: OneMac
  let laptop: OneMac
  /// The studio's local network; the laptop's too when they are on the same one.
  let network: LoopbackLAN
  let setting: Setting

  /// What the Macs share besides the relay: their clock, the time they think it is, and whether they are on
  /// the same local network. The clock moves only when a test moves it, so heartbeats, dial timeouts and pauses
  /// before dialing again happen when the test says and never because the machine running it is busy.
  struct Setting: Sendable {
    var clock = ManualClock()
    var dataIdle: Duration = .seconds(60)
    var sameNetwork = false
    /// Whether each Mac gives the addresses it has on its network and its tunnels.
    var givesAddresses = false
    let time = TestTime()
  }

  struct OneMac {
    let service: MachinesService
    let local: LocalHost
    let place: Place
    let machineFolder: MachineFolder
    let key: DeviceKey
    let awake: RecordedSleep
    let member: LoopbackLAN.Member
    var machine: Machine { service.this }
  }

  /// On the setting's manual clock. Its interval and dial timeout are far longer than any pause in `soon`, so
  /// letting the pauses pass never fires a heartbeat or gives up a dial; a test that wants those moves the clock
  /// by them.
  static let quick = Heartbeat(interval: .seconds(5), missesAllowed: 3, dialTimeout: .seconds(5))
  static let soon = Backoff(first: .milliseconds(10), longest: .milliseconds(50))

  /// A Mac, or the same Mac started again with its key, folder and roster when `reusing` is given.
  static func mac(
    _ name: String, model: MachineModel, relay: LoopbackRelay, network: LoopbackLAN, agent: FakeAgent,
    setting: Setting = Setting(), reusing earlier: OneMac? = nil
  ) async throws -> OneMac {
    let place = earlier?.place ?? Place()
    let local: LocalHost
    if let earlier {
      local = earlier.local
    } else {
      let world = TestWorld(agent: agent)
      local = try await LocalHost.start(root: place.root, database: place.database, environment: world.environment)
    }
    let key = try earlier?.key ?? DeviceKey()
    let folder = MachineFolder(root: place.root.appending(path: ".machines"))
    let awake = RecordedSleep()
    let member = await network.device()
    let service = MachinesService(
      this: Machine(id: key.machineID, name: name, model: model), key: key, local: local,
      access: RelayAccess(
        relay: relay.relay, dialer: relay, heartbeat: quick, backoff: soon, clock: setting.clock,
        random: { 0 }, dataIdle: setting.dataIdle),
      folder: folder, phones: PairedPhones(root: folder.root), discovery: member,
      addresses: setting.givesAddresses ? member : NoLocalAddresses(), sleepGuard: awake,
      now: { [time = setting.time] in time.now },
      newID: { EntityID() })
    await service.start()
    await relay.registration(of: key.routeToken)
    return OneMac(
      service: service, local: local, place: place, machineFolder: folder, key: key, awake: awake, member: member)
  }

  /// Runs `body` with two Macs that are not paired yet, then stops both.
  static func with(
    agent: FakeAgent = FakeAgent(), relay: LoopbackRelay = LoopbackRelay(), setting: Setting = Setting(),
    _ body: (TwoMacs) async throws -> Void
  ) async throws {
    let network = LoopbackLAN()
    let studio = try await mac(
      "Mac Studio", model: .studio, relay: relay, network: network, agent: agent, setting: setting)
    let laptop = try await mac(
      "MacBook", model: .laptop, relay: relay, network: setting.sameNetwork ? network : LoopbackLAN(), agent: agent,
      setting: setting)
    let macs = TwoMacs(relay: relay, studio: studio, laptop: laptop, network: network, setting: setting)
    do {
      try await body(macs)
    } catch {
      await macs.stop()
      throw error
    }
    await macs.stop()
  }

  func stop() async {
    for mac in [studio, laptop] {
      await mac.service.stop()
      await mac.local.close()
      mac.place.remove()
    }
  }

  /// Pairs the two through an invite the studio made, and waits until each sees the other connected.
  func pair() async throws {
    let invite = try await studio.service.invite()
    _ = try await laptop.service.accept(invite)
    #expect(await connected(laptop, to: studio))
    #expect(await connected(studio, to: laptop))
  }

  /// Whether `mac` sees `other` with `link`, or connected either way when no link is given.
  func connected(_ mac: OneMac, to other: OneMac, link: Link? = nil) async -> Bool {
    await roster(of: mac) {
      $0.paired.contains { paired in
        paired.machine.id == other.machine.id && (link.map { $0 == paired.link } ?? paired.link.isConnected)
      }
    } != nil
  }

  /// The first roster of `mac` that matches. While waiting, the pauses before dialing again pass, so a Mac that
  /// lost the other dials again; nothing else on the clock moves.
  func roster(of mac: OneMac, within timeout: Duration = .seconds(5), where match: @escaping @Sendable (Roster) -> Bool)
    async -> Roster?
  {
    await whilePausesPass { await firstOf(mac.service.roster(), within: timeout, where: match) }
  }

  /// Runs `body` while the pauses before dialing again pass, for a wait that needs a Mac to dial again.
  func whilePausesPass<Value: Sendable>(_ body: @escaping @Sendable () async -> Value) async -> Value {
    let passing = Task { await passPauses() }
    defer { passing.cancel() }
    return await body()
  }

  /// Moves the clock past each pause before dialing again as soon as someone waits on one, until cancelled.
  func passPauses() async {
    let clock = setting.clock
    while !Task.isCancelled {
      if clock.remainingSleeps.contains(where: { $0 <= Self.soon.longest }) { clock.advance(by: Self.soon.longest) }
      try? await Task.sleep(for: .milliseconds(5))
    }
  }
}

/// The first element of a stream that matches, or `nil` after `timeout`.
func firstOf<Element: Sendable>(
  _ stream: AsyncStream<Element>, within timeout: Duration = .seconds(5),
  where match: @escaping @Sendable (Element) -> Bool
) async -> Element? {
  await withTaskGroup(of: Element?.self) { group in
    group.addTask {
      for await element in stream where match(element) { return element }
      return nil
    }
    group.addTask {
      try? await Task.sleep(for: timeout)
      return nil
    }
    let found = await group.next() ?? nil
    group.cancelAll()
    return found
  }
}

/// The time the Macs think it is, moved by hand.
final class TestTime: Sendable {
  private let current = Mutex(TestWorld.instant)

  var now: Timestamp { current.withLock { $0 } }

  func advance(seconds: Int64) {
    current.withLock { $0 = Timestamp(millisecondsSince1970: $0.millisecondsSince1970 + seconds * 1000) }
  }
}

/// Whether the Mac was last asked to stay awake.
actor RecordedSleep: SleepGuard {
  private(set) var isKeptAwake = false

  func keepAwake(_ awake: Bool) {
    isKeptAwake = awake
  }
}
