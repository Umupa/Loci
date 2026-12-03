import Foundation
import LociModel
import LociRemote

extension PeerLink {
  /// The Mac was seen on the local network, or left it when `nil`. A link on the relay moves to a direct
  /// connection; one waiting to dial again dials now.
  func seen(_ sighting: Sighting?) {
    self.sighting = sighting
    guard !isStopped, let sighting, sighting.acceptsDirect else { return }
    if let control {
      if control.route == .relay, upgrading == nil { upgrading = Task { await self.upgrade(to: sighting) } }
    } else {
      retryNow()
      wakeFromAway()
    }
  }

  /// Keeps the new reach and chooses the way again: a connection through the relay is let go when the reach
  /// becomes local only.
  func setReach(_ reach: Reach) async {
    self.reach = reach
    guard !isStopped else { return }
    if reach == .localOnly, let control, control.route == .relay {
      retryNow()
      retireData()
      await control.session.retire()
    } else if control == nil {
      retryNow()
      wakeFromAway()
    }
  }

  func keepConnected() async {
    var attempt = 0
    while !Task.isCancelled, !isStopped {
      switch await dialControl() {
      case .connected(let connection):
        attempt = 0
        retry = .backoff
        await connected(connection)
        await followControl()
      case .refused:
        await report(.refused)
        return
      case .away:
        await set(.away)
        await waitWhileAway()
        continue
      case .failed:
        await set(.offline)
      }
      guard !isStopped, !Task.isCancelled else { return }
      if case .backoff = retry {
        let delay = Task { [access, attempt] in await access.pause(attempt: attempt) }
        retry = .waiting(delay)
        await delay.value
      }
      if case .immediate = retry { attempt = 0 } else { attempt += 1 }
      retry = .backoff
    }
  }

  /// Straight to the Mac when it is seen nearby and answers within the patience; through the relay otherwise,
  /// unless the reach is local only.
  private func dialControl() async -> Dialed {
    if let sighting, sighting.acceptsDirect {
      do throws(GreetingError) {
        return .connected(try await dial(.control, over: .direct, within: direct.patience))
      } catch .refused(.unknown) {
        return .refused
      } catch {}
    }
    guard reach == .automatic else { return sighting?.acceptsDirect == true ? .failed : .away }
    do throws(GreetingError) {
      return .connected(try await dial(.control, over: .relay))
    } catch .refused(.unknown) {
      return .refused
    } catch {
      return .failed
    }
  }

  /// The data connection, the way the control connection goes, given up after one dial's timeout.
  func dialData() async -> CallerSession? {
    let route = control?.route ?? .relay
    if let session = try? await dial(.data, over: route, within: access.heartbeat.dialTimeout).session {
      return session
    }
    guard route == .direct, reach == .automatic else { return nil }
    return try? await dial(.data, over: .relay, within: access.heartbeat.dialTimeout).session
  }

  private func upgrade(to sighting: Sighting) async {
    defer { upgrading = nil }
    guard let opened = try? await dial(.control, over: .direct, within: direct.patience) else { return }
    guard !isStopped, let old = control, old.route == .relay else { return await opened.session.close() }
    control = opened
    await set(.connected(.direct))
    retireData()
    await old.session.retire()
  }

  private func waitWhileAway() async {
    await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        guard !isStopped, reach == .localOnly, sighting?.acceptsDirect != true, !Task.isCancelled else {
          return continuation.resume()
        }
        awayWaiter = continuation
      }
    } onCancel: {
      Task { await self.wakeFromAway() }
    }
  }

  func wakeFromAway() {
    awayWaiter?.resume()
    awayWaiter = nil
  }

  /// A connection over `route` with its handshake done, or an error once `limit` has passed.
  private func dial(_ lane: Lane, over route: Route, within limit: Duration) async throws(GreetingError)
    -> Connection
  {
    let clock = access.clock
    let outcome = await withTaskGroup(of: Result<Connection, GreetingError>?.self) { group in
      group.addTask {
        do throws(GreetingError) {
          return .success(try await self.dial(lane, over: route))
        } catch {
          return .failure(error)
        }
      }
      group.addTask {
        guard (try? await clock.sleep(for: limit)) != nil else { return nil }
        return .failure(.channel(.socket(.timedOut)))
      }
      let first = await group.next() ?? nil
      group.cancelAll()
      for await late in group {
        if case .success(let connection) = late { await connection.session.close() }
      }
      return first ?? .failure(.channel(.socket(.timedOut)))
    }
    return try outcome.get()
  }

  private func dial(_ lane: Lane, over route: Route) async throws(GreetingError) -> Connection {
    let socket: any WebSocket
    do throws(SocketError) {
      switch route {
      case .relay: socket = try await access.open(peer.address)
      case .direct:
        guard let sighting, sighting.acceptsDirect else { throw .failed("not on this network") }
        socket = await access.heartbeat.keep(try await direct.discovery.dial(sighting), on: access.clock)
      }
    } catch {
      throw .channel(.socket(error))
    }
    let greeted = try await Greeting.dial(socket, as: key, identity, to: peer.address, purpose: .open(lane))
    let report = report
    let session = CallerSession(channel: greeted.channel, capabilities: greeted.peerCapabilities) {
      await report(.unpaired)
    }
    await session.start()
    return Connection(session: session, socket: socket, route: route)
  }
}
