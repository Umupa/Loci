import Foundation
import LociClient
import LociModel
import LociRemote
import LociStore

@testable import LociHost

/// The Mac a simulated phone pairs with: a real host on a throwaway folder, reached through the real relay.
/// Going offline stops its relay service and leaves the host, its data and its key as they are. It can come
/// back online as a Loci from before push registration, and its `links` gate can refuse what is shared to it.
actor HarnessMac {
  static let name = "Studio"

  let world: TestWorld
  let local: LocalHost
  let place: Place
  let pushes: FolderPushRelay
  let links: LinkGate
  let relay: Relay
  private let key: DeviceKey
  private let machineFolder: MachineFolder
  private(set) var service: MachinesService?
  private(set) var isOlder = false
  var olderMac: OlderMac?
  private var clockTask: Task<Void, Never>?

  init(relay: Relay, pushes: FolderPushRelay, agent: FakeAgent) async throws {
    self.relay = relay
    self.pushes = pushes
    world = TestWorld(agent: agent)
    world.set(to: Timestamp(.now))
    place = Place()
    local = try await LocalHost.start(root: place.root, database: place.database, environment: world.environment)
    links = LinkGate(local)
    key = try DeviceKey()
    machineFolder = MachineFolder(root: place.root.appending(path: ".machines"))
  }

  var machine: Machine { Machine(id: key.machineID, name: Self.name, model: .studio) }

  /// Keeps the host's clock on the wall clock, so what the phone checks against its own time holds.
  func keepTime() {
    let world = world
    clockTask = Task {
      while !Task.isCancelled {
        world.set(to: Timestamp(.now))
        try? await Task.sleep(for: .milliseconds(500))
      }
    }
  }

  /// Serves the phone through the relay; `older` serves it as a Loci that predates push registration, which
  /// has never been told how to push to a phone.
  func goOnline(older: Bool = false) async {
    if service != nil, isOlder == older { return }
    await goOffline()
    let phones = PairedPhones(root: machineFolder.root)
    if older {
      try? phones.save(
        phones.load().map { phone in
          var unregistered = phone
          unregistered.push = nil
          return unregistered
        })
    }
    isOlder = older
    let service = MachinesService(
      this: machine, key: key, local: links, access: RelayAccess(relay: relay, dialer: NetworkDialer()),
      folder: machineFolder, phones: phones, discovery: NoNetworkNearby(), sleepGuard: RecordedSleep(),
      now: { Timestamp(.now) }, newID: { EntityID() }, pushes: pushes,
      capabilities: older ? Self.beforePushes : Wire.capabilities)
    await service.start()
    self.service = service
  }

  /// What a Loci from just before push registration understands.
  static let beforePushes = WireCapabilities(
    protocolVersion: Wire.protocolVersion, commands: Wire.capabilities.commands.subtracting([RegisterPush.name]),
    subscriptions: Wire.capabilities.subscriptions)

  func goOffline() async {
    await service?.stop()
    service = nil
  }

  func invite() async throws -> Invite {
    guard let service else { throw HarnessFailure("the Mac is offline") }
    return try await service.invite()
  }

  /// The phones paired with this Mac, as its roster has them now.
  func phones() async -> [Phone] {
    guard let service else { return [] }
    return await firstOf(service.roster(), within: .seconds(2)) { _ in true }?.phones.map(\.phone) ?? []
  }

  /// What a subscription of the host gives first.
  nonisolated func now<S: Subscription>(_ subscription: S) async throws -> S.Value {
    switch await firstOf(local.subscribe(subscription), within: .seconds(5), where: { _ in true }) {
    case .value(let value): return value
    case .unavailable(let error): throw error
    case nil: throw HarnessFailure("\(S.name) gave nothing")
    }
  }

  /// The paired phones with how each can be pushed to, as the Mac keeps them.
  func pairedPhones() async -> [PairedPhone] {
    await service?.phones ?? []
  }

  func close() async {
    clockTask?.cancel()
    await goOffline()
    olderMac?.stop()
    await local.close()
    place.remove()
  }
}

struct HarnessFailure: Error, CustomStringConvertible {
  let description: String

  init(_ description: String) {
    self.description = description
  }
}
