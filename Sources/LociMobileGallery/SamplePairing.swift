import Foundation
import LociMobileUI
import LociModel
import SwiftUI

/// The pairing screen's scenes: `scan` shows the viewfinder, `scan-failed` the viewfinder after it saw an
/// expired invite, `no-camera` the screen of a phone whose camera was denied.
enum SamplePairing {
  @MainActor static func screen(_ scene: String) -> some View {
    PairingScreen(
      machines: SampleMacs(failure: .expired),
      camera: Camera(
        access: scene == "no-camera" ? .denied : .ready, request: { .denied }, openSettings: {},
        viewfinder: { found in StillCamera(sees: scene == "scan-failed" ? invite : nil, found: found) }),
      clipboard: { nil })
  }

  static let invite: String? = PeerAddress(
    routeToken: String(repeating: "A", count: 43), publicKey: Data(repeating: 1, count: 32)
  ).flatMap {
    Invite(
      id: EntityID(), name: "MacBook Pro", model: .laptop, address: $0, secret: Data(repeating: 7, count: 32),
      expires: Timestamp(millisecondsSince1970: 4_000_000_000_000))?.link
  }
}

/// Pairing that always fails the same way.
private struct SampleMacs: PairedMachines {
  let failure: PairingFailure

  func macs() -> AsyncStream<[PairedMachine]> { AsyncStream { $0.finish() } }
  func open(_ machine: MachineID) -> any LociModel.Host { SampleHost(samples: Samples()) }
  func accept(_ invite: Invite) async throws(PairingFailure) -> Machine { throw failure }
  func remove(_ machine: MachineID) async {}
}

/// A still stand-in for the camera: a Mac's screen showing a code, in a dim room. Hands over `sees` once.
private struct StillCamera: View {
  let sees: String?
  let found: @MainActor (String) -> Void

  var body: some View {
    ZStack {
      LinearGradient(
        colors: [Color(red: 0.22, green: 0.18, blue: 0.14), Color(red: 0.08, green: 0.07, blue: 0.06)],
        startPoint: .top, endPoint: .bottom)
      RoundedRectangle(cornerRadius: 18, style: .continuous)
        .fill(Color(red: 0.93, green: 0.91, blue: 0.87))
        .frame(width: 330, height: 250)
        .overlay { Code().frame(width: 150, height: 150) }
        .rotationEffect(.degrees(-4))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 20)
        .blur(radius: 0.6)
    }
    .task { if let sees { found(sees) } }
  }
}

/// A QR-like pattern: three finder squares and a seeded scatter of modules.
private struct Code: View {
  var body: some View {
    Canvas { context, size in
      let cells = 25
      let unit = size.width / CGFloat(cells)
      var walk = Walk(seed: 9)
      for row in 0..<cells {
        for column in 0..<cells where Self.finder(row, column, cells) ?? Bool.random(using: &walk) {
          context.fill(
            Path(CGRect(x: CGFloat(column) * unit, y: CGFloat(row) * unit, width: unit, height: unit)),
            with: .color(.black))
        }
      }
    }
  }

  /// Inside a finder square, whether the module is dark; `nil` elsewhere.
  static func finder(_ row: Int, _ column: Int, _ cells: Int) -> Bool? {
    for (top, left) in [(0, 0), (0, cells - 7), (cells - 7, 0)]
    where (top..<top + 7).contains(row) && (left..<left + 7).contains(column) {
      let r = row - top
      let c = column - left
      let ring = min(r, c, 6 - r, 6 - c)
      return ring != 1
    }
    return nil
  }
}
