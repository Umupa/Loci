import Foundation
import LociClient
import LociModel
import LociRemote
import LociStore
import LociTestSupport
import Synchronization
import Testing

@testable import LociHost

/// Self-hosted relay lifecycle on a Mac build with no built-in relay (`optionalRelay: nil`): starts at
/// `.missingRelay` with zero dials, goes live at `.available` as soon as a custom relay is configured, embeds
/// the custom relay in invites, and returns to `.missingRelay` when cleared.
@Suite(.timeLimit(.minutes(1)))
struct SelfHostedRelayServiceTests {
  @Test func keylessMacTransitionsFromMissingRelayToAvailableOnSelfHostedRelayAndBackWhenCleared() async throws {
    let place = Place()
    defer { place.remove() }
    let relayConfigRoot = place.root.appending(path: ".relay-config", directoryHint: .isDirectory)
    let coordinator = RelayCoordinator(store: RelayConfigStore(root: relayConfigRoot))
    let world = TestWorld()
    let env = HostEnvironment(
      newID: world.environment.newID, now: world.environment.now, discard: world.environment.discard,
      relayCoordinator: coordinator)
    let local = try await LocalHost.start(root: place.root, database: place.database, environment: env)

    let selfHostedLoop = LoopbackRelay(registrationKey: "self-hosted-secret")
    let dialer = CountingMultiRelayDialer(["wss://my-relay.selfhosted.example": selfHostedLoop])
    let key = try DeviceKey()
    let folder = MachineFolder(root: place.root.appending(path: ".machines"))
    let lan = LoopbackLAN()
    let member = await lan.device()

    let service = MachinesService(
      this: Machine(id: key.machineID, name: "Mac Studio", model: .studio),
      key: key, local: local,
      access: RelayAccess(
        optionalRelay: nil, dialer: dialer,
        heartbeat: Heartbeat(interval: .seconds(5), missesAllowed: 3, dialTimeout: .seconds(2)),
        backoff: Backoff(first: .milliseconds(10), longest: .milliseconds(50))),
      folder: folder, phones: PairedPhones(root: folder.root), discovery: member,
      sleepGuard: RecordedSleep(), now: { TestWorld.instant }, newID: { EntityID() },
      relayCoordinator: coordinator)

    #expect(service.availability == .missingRelay)
    await service.start()
    try await Task.sleep(for: .milliseconds(50))
    #expect(service.availability == .missingRelay)
    #expect(dialer.dialedURLs.withLock { $0 }.isEmpty)

    let applied = try await service.setRelaySettings(
      SetRelaySettings(
        url: "https://my-relay.selfhosted.example/",
        registrationKey: .set("self-hosted-secret")))
    #expect(applied.url?.absoluteString == "wss://my-relay.selfhosted.example")
    #expect(applied.hasRegistrationKey)
    #expect(service.availability == .available)

    let readViaHost = try await local.run(ReadRelaySettings())
    #expect(readViaHost == applied)

    await selfHostedLoop.registration(of: key.routeToken)
    let invite = try await service.invite()
    #expect(invite.relayURL?.absoluteString == "wss://my-relay.selfhosted.example")

    let cleared = try await service.setRelaySettings(
      SetRelaySettings(url: nil, registrationKey: .set(nil)))
    #expect(cleared == RelaySettings(url: nil, hasRegistrationKey: false))
    #expect(service.availability == .missingRelay)

    let dialedBeforeStop = dialer.dialedURLs.withLock { $0 }
    #expect(dialedBeforeStop.allSatisfy { $0.host == "my-relay.selfhosted.example" })

    await service.stop()

    _ = try await local.run(
      SetRelaySettings(
        url: "wss://my-relay.selfhosted.example",
        registrationKey: .set("self-hosted-secret")))
    let freshCoordinator = RelayCoordinator(store: RelayConfigStore(root: relayConfigRoot))
    let restarted = MachinesService(
      this: Machine(id: key.machineID, name: "Mac Studio", model: .studio),
      key: key, local: local,
      access: RelayAccess(
        optionalRelay: nil, dialer: dialer,
        heartbeat: Heartbeat(interval: .seconds(5), missesAllowed: 3, dialTimeout: .seconds(2)),
        backoff: Backoff(first: .milliseconds(10), longest: .milliseconds(50))),
      folder: folder, phones: PairedPhones(root: folder.root), discovery: member,
      sleepGuard: RecordedSleep(), now: { TestWorld.instant }, newID: { EntityID() },
      relayCoordinator: freshCoordinator)
    #expect(restarted.availability == .available)
    await restarted.start()
    await selfHostedLoop.registration(of: key.routeToken)
    await restarted.stop()
    await local.close()
  }
}

private final class CountingMultiRelayDialer: SocketDialer {
  let relays: [String: LoopbackRelay]
  let dialedURLs = Mutex<[URL]>([])

  init(_ relays: [String: LoopbackRelay]) {
    self.relays = relays
  }

  func dial(_ url: URL) async throws(SocketError) -> any WebSocket {
    dialedURLs.withLock { $0.append(url) }
    guard let scheme = url.scheme, let host = url.host,
      let target = relays["\(scheme)://\(host)"]
    else { throw .notOnRelay }
    return try await target.dial(url)
  }
}
