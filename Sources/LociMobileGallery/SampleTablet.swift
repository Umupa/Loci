import LociMobileUI
import LociModel
import SwiftUI

/// The interface on an iPad, at the widths an iPad's windows take: `ipad-home` and `ipad-quote` upright,
/// `ipad-wide`, `ipad-projects`, `ipad-project`, `ipad-opened`, `ipad-library`, `ipad-reading` and `ipad-listen`
/// lying down, and `ipad-narrow` a narrow window.
/// simctl cannot turn the simulator and the system turns a request to lie down into a smaller window, so the
/// scenes lying down are laid out at the 13-inch iPad's landscape size and shrunk to fit the upright screen.
enum SampleTablet {
  static let lyingDown = CGSize(width: 1366, height: 1024)

  @MainActor @ViewBuilder static func screen(
    _ scene: String, samples: Samples, host: SampleHost, mac: Machine
  ) -> some View {
    let upright = ["ipad-home", "ipad-quote", "ipad-narrow"].contains(scene)
    Window(size: upright ? nil : lyingDown, width: scene == "ipad-narrow" ? 600 : nil) {
      switch scene {
      case "ipad-projects": MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .projects)
      case "ipad-project":
        MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .projects, project: samples.invest)
      case "ipad-opened":
        MobileRoot(
          host: host, mac: mac, link: .connected(.direct), tab: .projects, project: samples.invest,
          look: MobileLook(opened: samples.openedPanels))
      case "ipad-library":
        MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .library)
      case "ipad-reading":
        MobileRoot(
          host: host, mac: mac, link: .connected(.direct), tab: .library,
          look: MobileLook(reading: samples.shelf?.article))
      case "ipad-listen":
        MobileRoot(
          host: host, mac: mac, link: .connected(.direct), tab: .library,
          look: MobileLook(listening: samples.shelf?.episode, listenedTo: .seconds(1214), listenOpen: true))
      case "ipad-quote":
        MobileRoot(
          host: host, mac: mac, link: .connected(.direct), tab: .home, look: MobileLook(quote: "红利低波 1.284 +1.12%"))
      default: MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .home)
      }
    }
  }
}

/// The interface on a plain desk: laid out at `size` and shrunk to fit the screen, or in a window `width` wide as
/// Stage Manager or a split screen would hold it, or over the whole screen when neither is given.
private struct Window<Content: View>: View {
  let size: CGSize?
  let width: CGFloat?
  @ViewBuilder var content: Content

  var body: some View {
    if let size {
      GeometryReader { proxy in
        let scale = min(proxy.size.width / size.width, proxy.size.height / size.height)
        ZStack {
          Color(white: 0.42)
          content
            .safeAreaPadding(.top, 24)
            .safeAreaPadding(.bottom, 20)
            .frame(width: size.width, height: size.height)
            .clipShape(.rect(cornerRadius: 24, style: .continuous))
            .scaleEffect(scale)
            .frame(width: size.width * scale, height: size.height * scale)
        }
        .frame(width: proxy.size.width, height: proxy.size.height)
      }
      .ignoresSafeArea()
    } else if let width {
      ZStack {
        Color(white: 0.42).ignoresSafeArea()
        content
          .frame(width: width)
          .clipShape(.rect(cornerRadius: 18, style: .continuous))
          .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
          .padding(.vertical, 24)
      }
    } else {
      content
    }
  }
}
