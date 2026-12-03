import Foundation
import LociModel
import LociRemote

extension PairedMacs {
  /// How long a pairing waits for the other Mac to allow it.
  package static let pairingPatience = Duration.seconds(120)

  public nonisolated func nearby() -> AsyncStream<[NearbyMac]> {
    let (macs, continuation) = AsyncStream.makeStream(of: [NearbyMac].self, bufferingPolicy: .bufferingNewest(1))
    let found = direct.discovery.browse()
    let browsing = Task {
      for await sightings in found {
        await self.saw(sightings)
        continuation.yield(await self.unpaired(in: sightings))
      }
      continuation.finish()
    }
    continuation.onTermination = { _ in browsing.cancel() }
    return macs
  }

  public func setReach(_ reach: Reach, for machine: MachineID) async {
    guard let index = peers.firstIndex(where: { $0.machine.id == machine }), peers[index].reach != reach else { return }
    peers[index].reach = reach
    save()
    publishRoster()
    await links[machine]?.setReach(reach)
  }

  /// Passes what was just seen on the local network to the link of each paired Mac.
  func saw(_ found: [Sighting]) async {
    sightings = found
    hasLooked = true
    lookWaiter?.resume()
    lookWaiter = nil
    for peer in peers { await links[peer.machine.id]?.seen(sighting(of: peer.address)) }
  }

  /// Waits for the first look at the local network, for as long as one direct dial may take, so a Mac on the
  /// same network is dialed directly from the start.
  func firstLook() async {
    guard !hasLooked else { return }
    let clock = access.clock
    let patience = direct.patience
    let timer = Task { [weak self] in
      guard (try? await clock.sleep(for: patience)) != nil else { return }
      await self?.stopLooking()
    }
    await withCheckedContinuation { lookWaiter = $0 }
    timer.cancel()
  }

  private func stopLooking() {
    lookWaiter?.resume()
    lookWaiter = nil
  }

  /// The paired Mac with this key as last seen nearby; one that takes direct connections is preferred.
  func sighting(of address: PeerAddress) -> Sighting? {
    let seen = sightings.filter { $0.publicKey == address.publicKey }
    return seen.first(where: \.acceptsDirect) ?? seen.first
  }

  private func unpaired(in found: [Sighting]) -> [NearbyMac] {
    let known = Set(peers.map(\.machine.id)).union([key.machineID])
    var listed: [MachineID: NearbyMac] = [:]
    for sighting in found where !known.contains(sighting.id) && listed[sighting.id] == nil {
      listed[sighting.id] = sighting.mac
    }
    return found.compactMap { listed.removeValue(forKey: $0.id) }
  }

  /// The Mac as seen nearby, waiting up to `limit` for it to be seen.
  func waitForSighting(of mac: NearbyMac, within limit: Duration) async -> Sighting? {
    if let seen = sighting(of: mac.address) { return seen }
    let found = direct.discovery.browse()
    let clock = access.clock
    return await withTaskGroup(of: Sighting?.self) { group in
      group.addTask {
        for await sightings in found {
          let seen = sightings.filter { $0.publicKey == mac.address.publicKey }
          if let best = seen.first(where: \.acceptsDirect) ?? seen.first { return best }
        }
        return nil
      }
      group.addTask {
        try? await clock.sleep(for: limit)
        return nil
      }
      let first = await group.next() ?? nil
      group.cancelAll()
      return first
    }
  }
}

extension PairingVerdict {
  /// The other end's answer on `channel`, or `nil` when it hung up, the wait ran out, or the task was cancelled.
  package static func awaited(on channel: SecureChannel, within limit: Duration, clock: any Clock<Duration>) async
    -> PairingVerdict?
  {
    await withTaskGroup(of: PairingVerdict?.self) { group in
      group.addTask {
        await withTaskCancellationHandler {
          (try? await channel.receive()).flatMap(PairingVerdict.init)
        } onCancel: {
          Task { await channel.close() }
        }
      }
      group.addTask {
        try? await clock.sleep(for: limit)
        return nil
      }
      let first = await group.next() ?? nil
      group.cancelAll()
      return first
    }
  }
}
