import Foundation
import LociModel
import LociRemote

extension Route {
  /// How close the way is: the same network, then a tunnel, then the relay.
  var closeness: Int {
    switch self {
    case .direct: 2
    case .tunnel: 1
    case .relay: 0
    }
  }
}

extension PeerLink {
  /// What dialing straight to the Mac came to.
  enum Straight {
    case connected(Connection)
    /// The Mac answered that this one is not in its roster.
    case refused
    case unanswered
  }

  /// The ways straight to the Mac closer than `route`, in the order they are tried: the Mac seen nearby on its
  /// own, then every address it gave at once.
  func ways(closerThan route: Route) -> [[Sighting]] {
    let mac = NearbyMac(name: peer.machine.name, model: peer.machine.model, address: peer.address)
    let nearby = [sighting].compactMap { $0 }.filter(\.acceptsDirect)
    let given = addresses.map { Sighting(mac, at: $0) }
    return [nearby, given].map { $0.filter { $0.route.closeness > route.closeness } }.filter { !$0.isEmpty }
  }

  /// The first way closer than `route` that answers within the patience, trying each group of ways in turn.
  func straight(_ lane: Lane, closerThan route: Route) async -> Straight {
    var refused = false
    for group in ways(closerThan: route) {
      switch await race(lane, group) {
      case .connected(let connection): return .connected(connection)
      case .refused: refused = true
      case .unanswered: continue
      }
    }
    return refused ? .refused : .unanswered
  }

  /// Dials every way at once and keeps the first to answer, closing any that answer later.
  private func race(_ lane: Lane, _ ways: [Sighting]) async -> Straight {
    let patience = direct.patience
    return await withTaskGroup(of: Result<Connection, GreetingError>.self) { group in
      for way in ways {
        group.addTask {
          do throws(GreetingError) {
            return .success(try await self.dial(lane, via: way, within: patience))
          } catch {
            return .failure(error)
          }
        }
      }
      var winner: Connection?
      var refused = false
      for await outcome in group {
        switch outcome {
        case .success(let connection) where winner == nil:
          winner = connection
          group.cancelAll()
        case .success(let connection): await connection.session.close()
        case .failure(.refused(.unknown)): refused = true
        case .failure: continue
        }
      }
      if let winner { return .connected(winner) }
      return refused ? .refused : .unanswered
    }
  }

  /// Moves the control connection to a closer way in the background, when there may be one.
  func considerMoving() {
    guard !isStopped, upgrading == nil, let control, !ways(closerThan: control.route).isEmpty else { return }
    upgrading = Task { await self.move() }
  }

  private func move() async {
    guard let from = control?.route, case .connected(let opened) = await straight(.control, closerThan: from) else {
      upgrading = nil
      return
    }
    guard !isStopped, let old = control, opened.route.closeness > old.route.closeness else {
      upgrading = nil
      return await opened.session.close()
    }
    control = opened
    await set(.connected(opened.route))
    hear(opened.session)
    retireData()
    await old.session.retire()
    upgrading = nil
    considerMoving()
  }

  /// Follows the addresses the Mac gives on `session`, for as long as it is the control connection. A Mac that
  /// does not know the feed refuses it, and is not asked again on this connection.
  func hear(_ session: CallerSession) {
    hearing?.cancel()
    hearing = Task { await self.follow(addressesOn: session) }
  }

  private func follow(addressesOn session: CallerSession) async {
    let (id, frames) = await session.subscribe(DirectAddress.feed, body: Data("{}".utf8))
    await withTaskCancellationHandler {
      var current: JSONValue?
      for await frame in frames {
        switch frame {
        case .whole(let json): current = json
        case .delta(let delta):
          guard let base = current, let next = try? delta.apply(to: base) else {
            current = nil
            await session.resend(id)
            continue
          }
          current = next
        case .refused: return
        }
        guard let body = try? current?.data(), let given = try? JSONDecoder().decode([DirectAddress].self, from: body)
        else { continue }
        await heard(given)
      }
    } onCancel: {
      Task { await session.unsubscribe(id) }
    }
  }

  private func heard(_ given: [DirectAddress]) async {
    guard given != addresses, !isStopped else { return }
    addresses = given
    await report(.addresses(given))
    considerMoving()
  }
}
