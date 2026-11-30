import Foundation
import LociModel
import SwiftUI

/// Why the last invite did not pair, in one sentence.
enum PairingProblem: Hashable, Sendable {
  case notAnInvite
  case failure(PairingFailure)

  var sentence: LocalizedStringResource {
    switch self {
    case .notAnInvite: .pairing("pairing.notAnInvite")
    case .failure(.expired): .pairing("pairing.expired")
    case .failure(.used): .pairing("pairing.used")
    case .failure(.selfInvite): .pairing("pairing.selfInvite")
    case .failure(.declined): .pairing("pairing.declined")
    case .failure(.unreachable), .failure(.cancelled): .pairing("pairing.unreachable")
    case .failure(.olderMac): .pairing("pairing.olderMac")
    }
  }
}

enum PairingState: Hashable, Sendable {
  case scanning
  case connecting
  case failed(PairingProblem)
}

/// Turns what the camera sees and what is pasted into one pairing at a time. A scanned code that is not an
/// invite is passed over; a scanned invite that failed is not tried again until another code is seen, so a
/// code left in front of the camera does not repeat its failure. A pasted link is always tried.
@MainActor @Observable
final class PairingAttempt {
  private(set) var state = PairingState.scanning
  @ObservationIgnored private let machines: any PairedMachines
  @ObservationIgnored private var failedCode: String?

  init(machines: any PairedMachines) {
    self.machines = machines
  }

  func scanned(_ code: String) async {
    guard state != .connecting, code != failedCode, let invite = Invite(pasted: code) else { return }
    await pair(invite, code: code)
  }

  func pasted(_ text: String) async {
    guard state != .connecting else { return }
    guard let invite = Invite(pasted: text) else {
      state = .failed(.notAnInvite)
      return
    }
    await pair(invite, code: text)
  }

  private func pair(_ invite: Invite, code: String) async {
    state = .connecting
    failedCode = nil
    do throws(PairingFailure) {
      _ = try await machines.accept(invite)
    } catch .cancelled {
      state = .scanning
    } catch {
      failedCode = code
      state = .failed(.failure(error))
    }
  }
}

extension LocalizedStringResource {
  /// Words of the pairing screen, from their own table in this module.
  static func pairing(_ key: String.LocalizationValue) -> LocalizedStringResource {
    LocalizedStringResource(key, table: "Pairing", bundle: .atURL(Bundle.module.bundleURL))
  }
}
