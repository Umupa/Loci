import LociMobileUI
import LociModel
import SwiftUI

/// The phone's interface on made-up data, opened on the scene named after `--scene`: `library`, `search`, `article`,
/// `note`, `paper`, `book`, `article-bars`, `article-look`, `book-bars`, `book-contents`, `listen`, `listen-waiting`,
/// `listening`, `offline`, `away`, `hub`, `mac-direct`, `mac-tunnel`, `mac-relay`, `mac-away`, `find`, `found`,
/// `code`, `paired`, `scan`, `scan-failed`, `no-camera`, `share`, `share-unpaired`, `waiting`, `waiting-list`, or one
/// of the iPad's in `SampleTablet`. Only for looking at it; `script/ios-snapshots` photographs each scene.
@main
struct GalleryApp: App {
  private let samples = Samples()

  var body: some Scene {
    WindowGroup {
      root
        .task { await announce() }
    }
  }

  /// How long a scene takes to load its made-up data and let its springs come to rest; a book waits for its web
  /// view to start and lay out its first page.
  private var settling: Duration { scene.contains("book") ? .seconds(8) : .seconds(2) }

  /// Says on standard output that the scene is on screen and at rest, as `ready <scene>`: what
  /// `script/ios-snapshots` waits for before it takes the screen.
  private func announce() async {
    try? await Task.sleep(for: settling)
    FileHandle.standardOutput.write(Data("ready \(scene)\n".utf8))
  }

  private var scene: String {
    let arguments = ProcessInfo.processInfo.arguments
    guard let flag = arguments.firstIndex(of: "--scene"), arguments.indices.contains(flag + 1) else {
      return "library"
    }
    return arguments[flag + 1]
  }

  @ViewBuilder private var root: some View {
    let host = SampleHost(samples: samples)
    let mac = Machine(id: MachineID(publicKey: Data("gallery".utf8)), name: "MacBook Pro", model: .laptop)
    switch scene {
    case "offline": MobileRoot(host: host, mac: mac, link: .offline)
    case "hub":
      MobileRoot(
        host: host, mac: mac, link: .connected(.direct), others: [Self.mini],
        look: MobileLook(listening: samples.shelf?.episode, listenedTo: .seconds(1214), hubOpen: true))
    case let pairing where SamplePairing.scenes.contains(pairing): SamplePairing.screen(pairing)
    case "mac-direct", "mac-tunnel", "mac-relay", "mac-away":
      MobileRoot(
        host: host, mac: mac, link: Self.link(scene), reach: scene == "mac-away" ? .localOnly : .automatic,
        look: MobileLook(macOpen: true))
    case "away": MobileRoot(host: host, mac: mac, link: .away, reach: .localOnly)
    case "share", "share-unpaired", "waiting", "waiting-list":
      SampleShare.screen(scene, root: MobileRoot(host: host, mac: mac, link: .connected(.direct)))
    case let tablet where tablet.hasPrefix("ipad-"): SampleTablet.screen(tablet, samples: samples, host: host, mac: mac)
    case let reading where SampleReading.scenes.contains(reading):
      SampleReading.screen(reading, samples: samples, host: host, mac: mac)
    default: MobileRoot(host: host, mac: mac, link: .connected(.direct))
    }
  }

  /// A second paired Mac, reached through the relay.
  private static let mini = PairedMachine(
    machine: Machine(id: MachineID(publicKey: Data("gallery-mini".utf8)), name: "Mac mini", model: .mini),
    link: .connected(.relay))

  private static func link(_ scene: String) -> LociModel.Link {
    switch scene {
    case "mac-relay": .connected(.relay)
    case "mac-tunnel": .connected(.tunnel)
    case "mac-away": .away
    default: .connected(.direct)
    }
  }
}
