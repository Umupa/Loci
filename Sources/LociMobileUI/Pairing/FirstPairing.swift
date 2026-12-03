import LociModel
import SwiftUI

/// Where the first screen of a phone with no Mac is.
enum FirstPairingStage: Hashable {
  /// Looking for Macs on this network, none found yet.
  case looking
  /// Macs found, as cards to choose from.
  case found
  /// Pairing with a Mac: its code once both sides show it, then waiting for the Mac to allow.
  case code(NearbyMac, PairingCode?)
  /// The Mac allowed; the code turns amber before the home screen.
  case paired(NearbyMac, PairingCode?)
  /// The viewfinder: nothing was found in time, or the person chose to scan. Macs are still looked for.
  case scanning
}

/// Looks for Macs on this network and pairs with the one chosen by the code both sides show. With none found in
/// `patience` — or no leave to look, which finds none — it turns to the scanner; a Mac found after that still
/// brings the cards back, unless the person chose to scan.
@MainActor @Observable
final class FirstPairing {
  private(set) var stage = FirstPairingStage.looking
  private(set) var nearby: [NearbyMac] = []
  /// Why the last Mac chosen did not pair, when it was not the Mac saying no or the person giving up.
  private(set) var problem: PairingProblem?
  /// Whether the screen should stay up although a Mac may already be paired: from the code on, until the pairing
  /// ends or the home screen takes over.
  private(set) var holding = false
  @ObservationIgnored private let machines: any PairedMachines
  @ObservationIgnored private let patience: Duration
  @ObservationIgnored private let wait: @Sendable (Duration) async -> Void
  @ObservationIgnored private var patienceOver = false
  @ObservationIgnored private var scanChosen = false

  init(
    machines: any PairedMachines, patience: Duration = .seconds(4),
    wait: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
  ) {
    self.machines = machines
    self.patience = patience
    self.wait = wait
  }

  /// Looks for as long as the caller's task runs.
  func look() async {
    let patience = Task { [wait, patience] in
      await wait(patience)
      guard !Task.isCancelled else { return }
      patienceOver = true
      if stage == .looking { stage = .scanning }
    }
    defer { patience.cancel() }
    for await found in machines.nearby() { self.found(found) }
  }

  /// The paired Mac's home screen takes over.
  func letGo() {
    holding = false
  }

  func scan() {
    scanChosen = true
    problem = nil
    stage = .scanning
  }

  /// Pairs with `mac` for as long as the caller's task runs; cancelling it gives up on both sides.
  func pair(with mac: NearbyMac) async {
    problem = nil
    holding = true
    stage = .code(mac, nil)
    var code: PairingCode?
    for await step in machines.pair(with: mac) {
      switch step {
      case .code(let shown):
        code = shown
        stage = .code(mac, shown)
      case .paired:
        stage = .paired(mac, code)
        return
      case .failed(.declined), .failed(.cancelled):
        back()
        return
      case .failed(let failure):
        problem = .failure(failure)
        back()
        return
      }
    }
    back()
  }

  private func found(_ macs: [NearbyMac]) {
    nearby = macs
    switch stage {
    case .looking where !macs.isEmpty: stage = .found
    case .scanning where !macs.isEmpty && !scanChosen: stage = .found
    case .found where macs.isEmpty: stage = patienceOver ? .scanning : .looking
    default: break
    }
  }

  private func back() {
    holding = false
    stage = nearby.isEmpty ? (patienceOver || scanChosen ? .scanning : .looking) : .found
  }
}
