import Foundation
import LociClient
import LociModel
import LociRemote
import LociStore
import Testing

@testable import LociHost

/// Against a real relay, skipped unless `LOCI_RELAY_URL` and `LOCI_RELAY_KEY` are set. It registers two
/// throwaway Macs, pairs them, runs a command and a subscription, sends a file, and prints the round trip.
@Suite(.enabled(if: LiveRelay.relay != nil), .timeLimit(.minutes(2)))
struct RelayLiveTests {
  static func mac(_ name: String, model: MachineModel, relay: Relay) async throws -> TwoMacs.OneMac {
    let place = Place()
    let local = try await LocalHost.start(
      root: place.root, database: place.database, environment: TestWorld().environment)
    let key = try DeviceKey()
    let folder = MachineFolder(root: place.root.appending(path: ".machines"))
    let awake = RecordedSleep()
    let member = await LoopbackLAN().device()
    let service = MachinesService(
      this: Machine(id: key.machineID, name: name, model: model), key: key, local: local,
      access: RelayAccess(relay: relay, dialer: NetworkDialer()), folder: folder,
      phones: PairedPhones(root: folder.root), discovery: member,
      sleepGuard: awake, now: { Timestamp(.now) }, newID: { EntityID() })
    await service.start()
    return TwoMacs.OneMac(
      service: service, local: local, place: place, machineFolder: folder, key: key, awake: awake, member: member)
  }

  @Test func twoMacsPairAndWorkThroughTheRelay() async throws {
    let relay = try #require(LiveRelay.relay)
    let studio = try await Self.mac("Live Studio", model: .studio, relay: relay)
    let laptop = try await Self.mac("Live Laptop", model: .laptop, relay: relay)
    defer {
      Task {
        for mac in [studio, laptop] {
          await mac.service.stop()
          await mac.local.close()
          mac.place.remove()
        }
      }
    }

    let invite = try await studio.service.invite()
    var paired: Machine?
    for _ in 0..<20 where paired == nil {
      paired = try? await laptop.service.accept(invite)
      if paired == nil { try await Task.sleep(for: .milliseconds(500)) }
    }
    #expect(paired == studio.machine)

    let remote = laptop.service.open(studio.machine.id)
    var times: [Duration] = []
    for _ in 0..<7 {
      let started = ContinuousClock.now
      _ = try await remote.run(ListItems())
      times.append(ContinuousClock.now - started)
    }
    let items = remote.subscribe(AllItems())
    #expect(await value(items, within: .seconds(20)) { $0.isEmpty } != nil)
    _ = try await studio.local.run(AddTextItem(fileName: "cfs.md", text: "# CFS"))
    #expect(await value(items, within: .seconds(20)) { $0.count == 1 } != nil)

    let file = laptop.place.root.appending(path: ".outside/big.bin")
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let bytes = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
    try bytes.write(to: file)
    _ = try await remote.upload(LocalFile(file))
    let arrived = FileManager.default.enumerator(at: studio.machineFolder.root, includingPropertiesForKeys: nil)?
      .compactMap { $0 as? URL }.first { $0.lastPathComponent == "big.bin" }
    #expect(arrived.flatMap { try? Data(contentsOf: $0) } == bytes)

    let sorted = times.sorted()
    print("relay round trip: median \(sorted[sorted.count / 2]), fastest \(sorted[0]), slowest \(sorted.last ?? .zero)")
  }

  /// IP-S15: a phone that uses the invite of a Mac the moment it started pairs, rather than being told the relay
  /// has no such Mac yet.
  @Test func anInviteMadeAsTheMacStartsPairsAPhoneAtOnce() async throws {
    let relay = try #require(LiveRelay.relay)
    let place = Place()
    let local = try await LocalHost.start(
      root: place.root, database: place.database, environment: TestWorld().environment)
    let key = try DeviceKey()
    let folder = MachineFolder(root: place.root.appending(path: ".machines"))
    let service = MachinesService(
      this: Machine(id: key.machineID, name: "Live Studio", model: .studio), key: key, local: local,
      access: RelayAccess(relay: relay, dialer: NetworkDialer()), folder: folder,
      phones: PairedPhones(root: folder.root), discovery: NoNetworkNearby(), sleepGuard: RecordedSleep(),
      now: { Timestamp(.now) }, newID: { EntityID() })
    let phonePlace = Place()
    defer {
      Task {
        await service.stop()
        await local.close()
        place.remove()
        phonePlace.remove()
      }
    }
    let phoneKey = try DeviceKey()
    let phone = PairedMacs(
      as: .phone(Phone(id: PhoneID(publicKey: phoneKey.publicKey), name: "Live iPhone")), key: phoneKey,
      access: RelayAccess(relay: relay, dialer: NetworkDialer()), folder: MachineFolder(root: phonePlace.root),
      now: { Timestamp(.now) })

    await service.start()
    let invite = try await service.invite()

    #expect(try await phone.accept(invite) == service.this)
  }

  /// IP-S18: through the relay, a phone can still tell a Mac whose Loci cannot read its hello from one it
  /// cannot reach.
  @Test func aPhoneTellsAMacFromBeforePhonesThroughTheRelay() async throws {
    let relay = try #require(LiveRelay.relay)
    let older = try await OlderMac(on: relay)
    defer { older.stop() }
    let phonePlace = Place()
    defer { phonePlace.remove() }
    let phoneKey = try DeviceKey()
    let phone = PairedMacs(
      as: .phone(Phone(id: PhoneID(publicKey: phoneKey.publicKey), name: "Live iPhone")), key: phoneKey,
      access: RelayAccess(relay: relay, dialer: NetworkDialer()), folder: MachineFolder(root: phonePlace.root),
      now: { Timestamp(.now) })

    await #expect(throws: PairingFailure.olderMac) { _ = try await phone.accept(try older.invite()) }
  }

  /// A Mac hands a push to the relay in the relay's own format and hears what came of it. The token is not one
  /// Apple issues, so a relay with Apple's key turns it away itself and nothing reaches Apple; one without says
  /// it does not forward pushes. Neither leaves the Mac waiting.
  @Test func aPushIsAnsweredByTheRelay() async throws {
    let relay = try #require(LiveRelay.relay)
    let agent = RelayAgent(relay: relay, token: try DeviceKey().routeToken, dialer: NetworkDialer())
    let stream = agent.run()
    var events = stream.makeAsyncIterator()
    guard case .registered = await events.next() else { throw Unexpected() }
    let envelope = PushEnvelope.background(Data([1]), thread: try DeviceKey().machineID)

    let outcome = await agent.push(envelope, to: PushTarget(token: Data([1, 2, 3]), environment: .sandbox))

    print("relay push: \(outcome)")
    #expect(outcome == .tokenGone || outcome == .unsupported)
    withExtendedLifetime(stream) {}
  }

  @Test func aSecondRegistrationOfTheSameTokenStopsTheFirst() async throws {
    let relay = try #require(LiveRelay.relay)
    let token = try DeviceKey().routeToken
    var first = RelayAgent(relay: relay, token: token, dialer: NetworkDialer()).run().makeAsyncIterator()
    guard case .registered(let proto) = await first.next() else { throw Unexpected() }
    print("relay protocol: \(proto)")
    let second = RelayAgent(relay: relay, token: token, dialer: NetworkDialer()).run()
    var secondEvents = second.makeAsyncIterator()
    guard case .registered = await secondEvents.next() else { throw Unexpected() }

    guard case .stopped(let reason) = await first.next() else { throw Unexpected() }

    #expect(reason == .displaced)
  }
}

enum LiveRelay {
  static var relay: Relay? {
    let environment = ProcessInfo.processInfo.environment
    guard let address = environment["LOCI_RELAY_URL"].flatMap(URL.init(string:)),
      let key = environment["LOCI_RELAY_KEY"], !key.isEmpty
    else { return nil }
    return Relay(address: address, registrationKey: key)
  }
}
