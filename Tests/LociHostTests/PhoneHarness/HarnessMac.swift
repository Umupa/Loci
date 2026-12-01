import Foundation
import LociClient
import LociModel
import LociRemote
import LociStore

@testable import LociHost

/// The Mac a simulated phone pairs with: a real host on a throwaway folder, reached through the real relay.
/// Going offline stops its relay service and leaves the host, its data and its key as they are.
actor HarnessMac {
  static let name = "Studio"

  let world: TestWorld
  let local: LocalHost
  let place: Place
  let pushes: FolderPushRelay
  private let relay: Relay
  private let key: DeviceKey
  private let machineFolder: MachineFolder
  private(set) var service: MachinesService?
  private var clockTask: Task<Void, Never>?

  init(relay: Relay, pushes: FolderPushRelay, agent: FakeAgent) async throws {
    self.relay = relay
    self.pushes = pushes
    world = TestWorld(agent: agent)
    world.set(to: Timestamp(.now))
    place = Place()
    local = try await LocalHost.start(root: place.root, database: place.database, environment: world.environment)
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

  func goOnline() async {
    guard service == nil else { return }
    let service = MachinesService(
      this: machine, key: key, local: local, access: RelayAccess(relay: relay, dialer: NetworkDialer()),
      folder: machineFolder, phones: PairedPhones(root: machineFolder.root), discovery: FakeLocalNetwork(),
      sleepGuard: RecordedSleep(), now: { Timestamp(.now) }, newID: { EntityID() }, pushes: pushes)
    await service.start()
    self.service = service
  }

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
    return await firstOf(service.roster(), within: .seconds(2)) { _ in true }?.phones ?? []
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
