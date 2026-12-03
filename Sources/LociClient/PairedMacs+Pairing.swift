import Foundation
import LociModel
import LociRemote

extension PairedMacs {
  public nonisolated func pair(with mac: NearbyMac) -> AsyncStream<PairingStep> {
    let (steps, continuation) = AsyncStream.makeStream(of: PairingStep.self)
    let pairing = Task {
      await self.pairing(with: mac) { continuation.yield($0) }
      continuation.finish()
    }
    continuation.onTermination = { _ in pairing.cancel() }
    return steps
  }

  /// Dials the Mac straight on the local network. A Mac whose Loci predates direct connections is asked through
  /// the relay by another Mac; a phone cannot ask it by code at all.
  private func pairing(with mac: NearbyMac, show: @Sendable (PairingStep) -> Void) async {
    guard let sighting = await waitForSighting(of: mac, within: access.heartbeat.dialTimeout) else {
      return show(.failed(.unreachable))
    }
    let greeted: Greeted
    switch await dialToPair(mac, seen: sighting) {
    case .success(let done): greeted = done
    case .failure(let failure): return show(.failed(Task.isCancelled ? .cancelled : failure))
    }
    show(.code(greeted.code))
    let verdict = await PairingVerdict.awaited(on: greeted.channel, within: Self.pairingPatience, clock: access.clock)
    await greeted.channel.close()
    guard verdict == .allowed else { return show(.failed(Task.isCancelled ? .cancelled : .declined)) }
    await add(greeted.peer, at: mac.address)
    show(.paired(greeted.peer))
  }

  private func dialToPair(_ mac: NearbyMac, seen sighting: Sighting) async -> Result<Greeted, PairingFailure> {
    let socket: any WebSocket
    do throws(SocketError) {
      switch (sighting.acceptsDirect, identity) {
      case (true, _):
        let dialed = try await withinDial { () async throws(SocketError) in
          try await self.direct.discovery.dial(sighting)
        }
        socket = await access.heartbeat.keep(dialed, on: access.clock)
      case (false, .mac): socket = try await access.open(mac.address)
      case (false, .phone): return .failure(.olderMac)
      }
    } catch {
      return .failure(.unreachable)
    }
    do throws(GreetingError) {
      return .success(try await Greeting.dial(socket, as: key, identity, to: mac.address, purpose: .pair))
    } catch .notUnderstood {
      return .failure(.olderMac)
    } catch {
      return .failure(.unreachable)
    }
  }

  private func withinDial(_ work: @escaping @Sendable () async throws(SocketError) -> any WebSocket)
    async throws(SocketError) -> any WebSocket
  {
    try await within(access.heartbeat.dialTimeout, on: access.clock, work)
  }
}
