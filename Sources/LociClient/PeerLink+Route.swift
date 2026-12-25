import Foundation
import LociModel
import LociRemote

extension PeerLink {
  private enum RaceStep: Sendable {
    case direct(Straight)
    case relay(Dialed)
  }

  /// The Mac was seen on the local network, or left it when `nil`. A link on a farther way moves to a direct
  /// connection; one waiting to dial again dials now.
  func seen(_ sighting: Sighting?) {
    if self.sighting != sighting {
      waysGeneration &+= 1
    }
    self.sighting = sighting
    guard !isStopped, let sighting, sighting.acceptsDirect else { return }
    if control != nil {
      considerMoving()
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
      isDialingControl = true
      resumeAfterDial = false
      let outcome = await dialControl()
      isDialingControl = false
      switch outcome {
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
        await waitWhileAway(attempt: attempt)
        attempt += 1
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

  /// Connects directly on the local network when reachable, racing Happy-Eyeballs against the relay so stale
  /// remembered LAN addresses never stall relay startup when off-network.
  private func dialControl() async -> Dialed {
    let candidates = ways(closerThan: .relay)
    guard reach == .automatic else {
      if candidates.isEmpty { return sighting?.acceptsDirect == true ? .failed : .away }
      switch await straight(.control, closerThan: .relay) {
      case .connected(let connection): return .connected(connection)
      case .refused: return .refused
      case .unanswered: return sighting?.acceptsDirect == true ? .failed : .away
      }
    }
    guard !candidates.isEmpty else {
      return await dialRelayControl()
    }
    if sighting?.acceptsDirect == true {
      switch await straight(.control, closerThan: .relay) {
      case .connected(let connection): return .connected(connection)
      case .refused: return .refused
      case .unanswered: return await dialRelayControl()
      }
    }
    return await raceDirectAndRelay()
  }

  private func dialRelayControl() async -> Dialed {
    do throws(GreetingError) {
      return .connected(try await dial(.control, via: nil))
    } catch .refused(.unknown) {
      return .refused
    } catch {
      return .failed
    }
  }

  /// Happy-Eyeballs parallel race: dials direct LAN candidates immediately and starts the relay dial after a short
  /// head-start (or at once if direct fails immediately), keeping whichever connects first.
  private func raceDirectAndRelay() async -> Dialed {
    let headStart =
      sighting?.acceptsDirect == true
      ? min(direct.patience, .milliseconds(250))
      : min(direct.patience, .milliseconds(50))
    let (relayTrigger, triggerContinuation) = AsyncStream.makeStream(
      of: Void.self, bufferingPolicy: .bufferingNewest(1))
    let clock = access.clock
    let timer = Task {
      guard (try? await clock.sleep(for: headStart)) != nil else { return }
      triggerContinuation.yield()
    }
    defer {
      timer.cancel()
      triggerContinuation.finish()
    }

    return await withTaskGroup(of: RaceStep.self) { group in
      group.addTask {
        let outcome = await self.straight(.control, closerThan: .relay)
        if case .unanswered = outcome {
          triggerContinuation.yield()
        }
        return .direct(outcome)
      }
      group.addTask {
        var iterator = relayTrigger.makeAsyncIterator()
        guard await iterator.next() != nil, !Task.isCancelled else { return .relay(.failed) }
        return .relay(await self.dialRelayControl())
      }

      var winner: Dialed?
      for await step in group {
        switch step {
        case .direct(.connected(let connection)):
          if winner == nil {
            winner = .connected(connection)
            timer.cancel()
            triggerContinuation.finish()
            group.cancelAll()
          } else {
            await connection.session.close()
          }
        case .direct(.refused):
          if winner == nil {
            winner = .refused
            timer.cancel()
            triggerContinuation.finish()
            group.cancelAll()
          }
        case .direct(.unanswered):
          continue
        case .relay(.connected(let connection)):
          if winner == nil {
            winner = .connected(connection)
            timer.cancel()
            triggerContinuation.finish()
            group.cancelAll()
          } else {
            await connection.session.close()
          }
        case .relay(.refused):
          if winner == nil {
            winner = .refused
            timer.cancel()
            triggerContinuation.finish()
            group.cancelAll()
          }
        case .relay(.failed), .relay(.away):
          continue
        }
      }
      return winner ?? .failed
    }
  }

  /// The data connection, the way the control connection goes, given up after one dial's timeout.
  func dialData() async -> CallerSession? {
    let way = control?.way
    if let session = try? await dial(.data, via: way, within: access.heartbeat.dialTimeout).session {
      return session
    }
    guard way != nil, reach == .automatic else { return nil }
    return try? await dial(.data, via: nil, within: access.heartbeat.dialTimeout).session
  }

  private func waitWhileAway(attempt: Int) async {
    let hasUsableAddresses = !routableAddresses.isEmpty
    let timer =
      !hasUsableAddresses
      ? nil
      : Task { [access] in
        await access.pause(attempt: attempt)
        guard !Task.isCancelled else { return }
        self.wakeFromAway()
      }
    defer { timer?.cancel() }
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

  func dial(_ lane: Lane, via way: Sighting?, within limit: Duration) async throws(GreetingError) -> Connection {
    let clock = access.clock
    let outcome = await withTaskGroup(of: Result<Connection, GreetingError>?.self) { group in
      group.addTask {
        do throws(GreetingError) {
          return .success(try await self.dial(lane, via: way))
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

  private func dial(_ lane: Lane, via way: Sighting?) async throws(GreetingError) -> Connection {
    let socket: any WebSocket
    do throws(SocketError) {
      if let way {
        socket = await access.heartbeat.keep(try await direct.discovery.dial(way), on: access.clock)
      } else {
        socket = try await access.open(peer.address, lane: lane, relayURL: activeRelayURL)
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
    return Connection(session: session, socket: socket, way: way)
  }
}
