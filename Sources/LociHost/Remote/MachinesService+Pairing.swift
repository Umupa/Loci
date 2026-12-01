import Foundation
import LociClient
import LociModel
import LociRemote
import LociStore

/// A pairing request waiting for the person to answer.
struct PendingRequest {
  let request: PairingRequest
  let verdict: CheckedContinuation<PairingVerdict?, Never>
}

extension MachinesService {
  /// How long a pairing request waits for an answer before it counts as declined.
  static let patience = Duration.seconds(120)
  /// Pairing requests shown at once, from different Macs.
  static let mostRequests = 3
  /// How long a Mac whose request was declined is not heard again.
  static let declinedQuiet: Int64 = 30 * 1000
  /// How long an invite link works.
  static let inviteLife: Int64 = 10 * 60 * 1000

  public nonisolated func nearby() -> AsyncStream<[NearbyMac]> {
    let (macs, continuation) = AsyncStream.makeStream(of: [NearbyMac].self, bufferingPolicy: .bufferingNewest(1))
    let browsing = Task {
      for await found in self.discovery.browse() {
        let known = await self.knownIDs
        continuation.yield(found.filter { !known.contains($0.id) })
      }
      continuation.finish()
    }
    continuation.onTermination = { _ in browsing.cancel() }
    return macs
  }

  private var knownIDs: Set<MachineID> {
    get async { await paired.ids.union([this.id]) }
  }

  public nonisolated func pair(with mac: NearbyMac) -> AsyncStream<PairingStep> {
    let (steps, continuation) = AsyncStream.makeStream(of: PairingStep.self)
    let pairing = Task {
      await self.pairing(with: mac) { continuation.yield($0) }
      continuation.finish()
    }
    continuation.onTermination = { _ in pairing.cancel() }
    return steps
  }

  private func pairing(with mac: NearbyMac, show: @Sendable (PairingStep) -> Void) async {
    let greeted: Greeted
    do {
      greeted = try await Greeting.dial(
        try await access.open(mac.address), as: key, me: this, to: mac.address, purpose: .pair)
    } catch {
      return show(.failed(.unreachable))
    }
    show(.code(greeted.code))
    let verdict = await Self.verdict(on: greeted.channel, within: Self.patience, clock: access.clock)
    await greeted.channel.close()
    guard verdict == .allowed else { return show(.failed(.declined)) }
    await add(greeted.peer, at: mac.address)
    show(.paired(greeted.peer))
  }

  /// The other Mac's answer, or `nil` when it hung up, the wait ran out, or the task was cancelled.
  private static func verdict(on channel: SecureChannel, within limit: Duration, clock: any Clock<Duration>) async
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

  public nonisolated func requests() -> AsyncStream<[PairingRequest]> {
    let (requests, continuation) = AsyncStream.makeStream(
      of: [PairingRequest].self, bufferingPolicy: .bufferingNewest(1))
    Task { await self.watchRequests(continuation) }
    return requests
  }

  private func watchRequests(_ continuation: AsyncStream<[PairingRequest]>.Continuation) {
    let id = allocateWatcher()
    requestWatchers[id] = continuation
    continuation.yield(currentRequests)
    continuation.onTermination = { _ in Task { await self.dropRequestWatcher(id) } }
  }

  private func dropRequestWatcher(_ id: Int) {
    requestWatchers[id] = nil
  }

  private var currentRequests: [PairingRequest] {
    pending.values.map(\.request).sorted { $0.id < $1.id }
  }

  private func publishRequests() {
    let requests = currentRequests
    for watcher in requestWatchers.values { watcher.yield(requests) }
  }

  public func answer(_ request: PairingRequest.ID, allow: Bool) async {
    guard let waiting = pending.removeValue(forKey: request) else { return }
    waiting.verdict.resume(returning: allow ? .allowed : .declined)
    publishRequests()
  }

  /// Made only once the relay has taken this Mac, so whoever uses it can reach this Mac at once; a Mac the relay
  /// does not take within `relayPatience` makes none.
  public func invite() async throws(PairingFailure) -> Invite {
    guard await isOnRelay(within: Self.relayPatience) else { throw .unreachable }
    let expires = Timestamp(millisecondsSince1970: now().millisecondsSince1970 + Self.inviteLife)
    guard
      let invite = Invite(
        id: newID(), name: String(this.name.prefix(60)), model: this.model, address: key.address,
        secret: makeSecret(), expires: expires)
    else { throw .unreachable }
    invites.issue(invite)
    return invite
  }

  /// Answers a Mac or a phone that opened this one through the relay.
  func answer(_ socket: any MessageSocket) async {
    let answered: Answered?
    do {
      answered = try await Greeting.answer(socket, as: key, capabilities: capabilities) { hello in
        await self.decide(hello)
      }
    } catch {
      Self.log.notice("a handshake failed: \(String(describing: error), privacy: .public)")
      return
    }
    guard let answered else { return }
    switch (answered.purpose, answered.caller) {
    case (.open, _):
      await gateway?.serve(answered)
    case (.pair, .mac(let machine, let address)):
      await hold(answered, from: machine, at: address)
    case (.pair, .phone):
      await answered.channel.close()
    case (.invite(let id), let caller):
      let confirmed = await Self.verdict(on: answered.channel, within: Self.patience, clock: access.clock) == .allowed
      await answered.channel.close()
      guard let issued = redeemed.removeValue(forKey: id) else { return }
      if confirmed {
        switch caller {
        case .mac(let machine, let address): await add(machine, at: address)
        case .phone(let phone, let key): await add(phone, key: key)
        }
      } else if issued.expires > now() {
        invites.reopen(issued)
      }
    }
  }

  private func decide(_ hello: Hello) async -> Decision {
    switch (hello.purpose, hello.caller) {
    case (.open, let caller):
      return await isPaired(caller) ? .welcome(this, preSharedKey: nil) : .refuse(.unknown)
    case (.pair, .phone):
      return .drop
    case (.pair, .mac(_, let address)):
      return mayAsk(address.publicKey) ? .welcome(this, preSharedKey: nil) : .drop
    case (.invite(let id), _):
      switch invites.redeem(id, at: now()) {
      case .success(let issued):
        redeemed[id] = issued
        return .welcome(this, preSharedKey: issued.secret)
      case .failure(let refusal): return .refuse(refusal)
      }
    }
  }

  /// One request per Mac, a few at a time, and none for a while from a Mac that was just declined.
  private func mayAsk(_ key: Data) -> Bool {
    let quietUntil = (declined[key]?.millisecondsSince1970 ?? .min) + Self.declinedQuiet
    return !asking.contains(key) && asking.count < Self.mostRequests && now().millisecondsSince1970 >= quietUntil
  }

  /// Shows the request until the person answers, the asking Mac hangs up, or the wait runs out. Checked
  /// again here, after the handshake, because two handshakes may have passed `decide` together.
  private func hold(_ answered: Answered, from machine: Machine, at address: PeerAddress) async {
    let key = address.publicKey
    guard mayAsk(key) else { return await answered.channel.close() }
    asking.insert(key)
    let request = PairingRequest(id: newID(), from: machine, code: answered.code)
    let clock = access.clock
    let verdict: PairingVerdict? = await withTaskGroup(of: PairingVerdict?.self) { group in
      group.addTask { await self.awaitAnswer(to: request) }
      group.addTask {
        _ = try? await answered.channel.receive()
        return nil
      }
      group.addTask {
        guard (try? await clock.sleep(for: Self.patience)) != nil else { return nil }
        return .declined
      }
      let first = await group.next() ?? nil
      group.cancelAll()
      return first
    }
    withdraw(request.id)
    asking.remove(key)
    if verdict == .declined {
      let time = now()
      declined = declined.filter { time.millisecondsSince1970 - $0.value.millisecondsSince1970 < Self.declinedQuiet }
      declined[key] = time
    }
    if let verdict { try? await answered.channel.send(verdict.encoded) }
    if verdict == .allowed { await add(machine, at: address) }
    await answered.channel.close()
  }

  private func awaitAnswer(to request: PairingRequest) async -> PairingVerdict? {
    await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        guard !Task.isCancelled else { return continuation.resume(returning: nil) }
        pending[request.id] = PendingRequest(request: request, verdict: continuation)
        publishRequests()
      }
    } onCancel: {
      Task { await self.withdraw(request.id) }
    }
  }

  private func withdraw(_ request: EntityID) {
    guard let waiting = pending.removeValue(forKey: request) else { return }
    waiting.verdict.resume(returning: nil)
    publishRequests()
  }
}
