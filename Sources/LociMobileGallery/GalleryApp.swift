import LociMobileUI
import LociModel
import SwiftUI

/// The phone's interface on made-up data, opened on the scene named after `--scene`: `home`, `chat`, `projects`,
/// `project`, `trends`, `board`, `desk`, `tokyo`, `offline`, `away`, `hub`, `mac-direct`, `mac-relay`, `mac-away`,
/// `opened`, `swipe`, `declined`, `find`, `found`, `code`, `paired`, `scan`, `scan-failed`, `no-camera`, `widgets-home`, `widgets-lock`, `island`, `share`, `share-unpaired`, `waiting`, `waiting-list`, `chat-document`, `chat-float`,
/// `push-lock`, `push-expanded`, or one of the iPad's in `SampleTablet`. Only for looking at it;
/// `script/ios-snapshots` photographs each scene.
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
    guard let flag = arguments.firstIndex(of: "--scene"), arguments.indices.contains(flag + 1) else { return "home" }
    return arguments[flag + 1]
  }

  @ViewBuilder private var root: some View {
    let host = SampleHost(samples: samples)
    let mac = Machine(id: MachineID(publicKey: Data("gallery".utf8)), name: "MacBook Pro", model: .laptop)
    switch scene {
    case "chat": MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .chat)
    case "projects": MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .projects)
    case "project": MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .projects, project: samples.invest)
    case "trends": MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .projects, project: samples.trends)
    case "board": MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .projects, project: samples.board)
    case "desk": MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .projects, project: samples.desk)
    case "tokyo": MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .projects, project: samples.tokyo)
    case "offline": MobileRoot(host: host, mac: mac, link: .offline, tab: .home)
    case "hub":
      MobileRoot(
        host: host, mac: mac, link: .connected(.direct), others: [Self.mini], tab: .home,
        look: MobileLook(listening: samples.shelf?.episode, listenedTo: .seconds(1214), hubOpen: true))
    case let pairing where SamplePairing.scenes.contains(pairing): SamplePairing.screen(pairing)
    case "mac-direct", "mac-tunnel", "mac-relay", "mac-away":
      MobileRoot(
        host: host, mac: mac, link: Self.link(scene), reach: scene == "mac-away" ? .localOnly : .automatic, tab: .home,
        look: MobileLook(macOpen: true))
    case "away": MobileRoot(host: host, mac: mac, link: .away, reach: .localOnly, tab: .home)
    case "widgets-home", "widgets-lock", "island": SampleGlance.screen(scene, samples: samples)
    case "push-lock", "push-expanded": SamplePush.screen(scene)
    case "share", "share-unpaired", "waiting", "waiting-list":
      SampleShare.screen(scene, root: MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .home))
    case let tablet where tablet.hasPrefix("ipad-"): SampleTablet.screen(tablet, samples: samples, host: host, mac: mac)
    case let chat where SampleChat.scenes.contains(chat): SampleChat.screen(chat, samples: samples, mac: mac)
    case let reading where SampleReading.scenes.contains(reading):
      SampleReading.screen(reading, samples: samples, host: host, mac: mac)
    case "opened":
      MobileRoot(
        host: host, mac: mac, link: .connected(.direct), tab: .projects, project: samples.invest,
        look: MobileLook(opened: samples.openedPanels))
    case "swipe":
      MobileRoot(
        host: host, mac: mac, link: .connected(.direct), tab: .projects, project: samples.desk,
        look: MobileLook(slid: ["3": 96, "1": -54], typed: ["today": "订周四的会议室"]))
    case "declined":
      MobileRoot(
        host: host, mac: mac, link: .connected(.direct), tab: .home,
        look: MobileLook(declined: samples.deck(of: .chat).first))
    default: MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .home)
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
