import Foundation
import LociModel
import LociRemote

extension PairedMacs {
  /// Pairs with the Mac that made the invite. When the invite carries the Mac's self-hosted relay URL, this device
  /// dials that relay immediately and remembers it for future sessions with that Mac.
  public func accept(_ invite: Invite) async throws(PairingFailure) -> Machine {
    guard !Task.isCancelled else { throw .cancelled }
    guard !invite.hasExpired(at: now()) else { throw .expired }
    guard invite.from.id != key.machineID else { throw .selfInvite }
    let greeted: Greeted
    switch await dialInvite(invite) {
    case .success(let done): greeted = done
    case .failure(let error): throw Task.isCancelled ? .cancelled : Self.failure(error)
    }
    guard !Task.isCancelled else {
      await greeted.channel.close()
      throw .cancelled
    }
    do {
      try await greeted.channel.send(PairingVerdict.allowed.encoded)
    } catch {
      await greeted.channel.close()
      throw .unreachable
    }
    await add(greeted.peer, at: invite.address, relayURL: invite.relayURL)
    await greeted.channel.close()
    return greeted.peer
  }

  private func dialInvite(_ invite: Invite) async -> Result<Greeted, GreetingError> {
    let socket: any MessageSocket
    do {
      socket = try await access.open(
        invite.address, lane: .control, relayURL: invite.relayURL ?? clientCustomRelay)
    } catch {
      return .failure(.channel(.socket(error)))
    }
    let identity = identity
    return await withTaskCancellationHandler {
      do throws(GreetingError) {
        return .success(
          try await Greeting.dial(
            socket, as: key, identity, to: invite.address, purpose: .invite(invite.id), preSharedKey: invite.secret))
      } catch {
        return .failure(error)
      }
    } onCancel: {
      Task { await socket.close(code: 1000) }
    }
  }

  private static func failure(_ error: GreetingError) -> PairingFailure {
    switch error {
    case .refused(.inviteExpired): .expired
    case .refused(.inviteUsed): .used
    case .notUnderstood: .olderMac
    default: .unreachable
    }
  }
}

extension Greeting {
  /// Dials a Mac as whoever this device is.
  static func dial(
    _ socket: any MessageSocket, as key: DeviceKey, _ identity: Identity, to address: PeerAddress,
    purpose: Purpose, preSharedKey: Data? = nil
  ) async throws(GreetingError) -> Greeted {
    switch identity {
    case .mac(let machine):
      try await dial(socket, as: key, me: machine, to: address, purpose: purpose, preSharedKey: preSharedKey)
    case .phone(let phone):
      try await dial(socket, as: key, phone: phone, to: address, purpose: purpose, preSharedKey: preSharedKey)
    }
  }
}
