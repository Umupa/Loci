import Foundation
import LociGlance
import LociModel
import SwiftUI

/// The widgets and live activities on made-up data: `widgets-home` is a home screen of panel widgets,
/// `widgets-lock` a lock screen with the small ones and the countdown, `island` the Dynamic Island's shapes.
/// Drawn as the system would place them; the lock screen's tinting is the system's own and only imitated here.
enum SampleGlance {
  @MainActor @ViewBuilder static func screen(_ scene: String, samples: Samples) -> some View {
    let glance = glance(samples)
    switch scene {
    case "widgets-lock": LockScreen(glance: glance)
    case "island": Island(glance: glance)
    default: HomeScreen(glance: glance)
    }
  }

  static func glance(_ samples: Samples) -> Glance {
    let desk = samples.column(of: Home(samples.desk.id)).slots.compactMap { slot -> PanelSlot? in
      guard case .panel(let panel) = slot else { return nil }
      return .pinned(samples.desk.id, panel)
    }
    let reply = NextUp(
      id: EntityID(), home: .project(samples.job.id), key: "e2b", kind: .ask(question: "回 E2B"), what: "回 E2B",
      shownAt: Timestamp(.now.addingTimeInterval(-2 * 3600)),
      deadline: Timestamp(.now.addingTimeInterval(3 * 3600 + 15 * 60)))
    return Glance.make(
      mac: Machine(id: MachineID(publicKey: Data("gallery".utf8)), name: "MacBook Pro", model: .laptop), online: true,
      companion: "Loci", avatar: face, column: PanelColumn(slots: desk + samples.column(of: .chat).slots),
      order: [], cards: [reply], at: Timestamp(.now))
  }

  /// The companion's drawing, from the interface module's resources inside the gallery.
  static var face: Data? {
    Bundle.main.url(forResource: "Loci_LociMobileUI", withExtension: "bundle").flatMap(Bundle.init(url:))?
      .url(forResource: "loci-face", withExtension: "png").flatMap { try? Data(contentsOf: $0) }
      .flatMap { Glance.thumbnail(of: $0) }
  }
}

/// A warm wallpaper, as the mockup's lock screen.
private struct Wallpaper: View {
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    let dark = scheme == .dark
    ZStack {
      LinearGradient(
        colors: dark ? [Color(white: 0.1), Color(white: 0.05)] : [Color(white: 0.97), Color(white: 0.9)],
        startPoint: .top, endPoint: .bottom)
      RadialGradient(
        colors: [Color.orange.opacity(dark ? 0.35 : 0.4), .clear], center: UnitPoint(x: 0.75, y: 0.3), startRadius: 0,
        endRadius: 320)
    }
    .ignoresSafeArea()
  }
}

private struct HomeScreen: View {
  let glance: Glance

  var body: some View {
    ZStack {
      Wallpaper()
      VStack(spacing: 22) {
        HStack(spacing: 22) {
          Tile(panel: glance.panels.first, family: .small, width: 170, height: 170)
          Tile(panel: glance.panels.first { PanelFace.small($0).isCell }, family: .small, width: 170, height: 170)
        }
        Tile(panel: glance.panels.dropFirst().first, family: .medium, width: 362, height: 170)
        Tile(
          panel: glance.panels.first, following: Array(glance.panels.dropFirst()), family: .large, width: 362,
          height: 380)
      }
      .padding(.top, 40)
    }
  }
}

private struct Tile: View {
  let panel: GlancePanel?
  var following: [GlancePanel] = []
  let family: GlanceFamily
  let width: CGFloat
  let height: CGFloat

  var body: some View {
    PanelWidgetView(panel: panel, following: following, family: family) { _, item in CheckCircle(done: item.done) }
      .padding(16)
      .frame(width: width, height: height)
      .background(Ink.card, in: .rect(cornerRadius: 24, style: .continuous))
  }
}

private struct LockScreen: View {
  @Environment(\.colorScheme) private var scheme
  let glance: Glance

  var body: some View {
    ZStack(alignment: .top) {
      Wallpaper()
      VStack(spacing: 10) {
        PanelWidgetView(panel: glance.panels.first, family: .inline) { _, _ in EmptyView() }
          .font(.system(size: 15, weight: .semibold)).lineLimit(1).padding(.horizontal, 40)
        Text("14:45").font(.system(size: 96, weight: .bold)).monospacedDigit()
        HStack(spacing: 12) {
          Accessory(width: 72) {
            PanelWidgetView(panel: glance.panels.first, family: .circular) { _, _ in EmptyView() }
          }
          Accessory(width: 72) {
            PanelWidgetView(panel: glance.panels.first { PanelFace.small($0).isCell }, family: .circular) { _, _ in
              EmptyView()
            }
          }
          Accessory(width: 158) {
            PanelWidgetView(panel: glance.panels.dropFirst().first, family: .rectangular) { _, _ in EmptyView() }
          }
        }
        Spacer()
        if let deadline = glance.deadlines.first {
          DeadlineLockView(deadline: deadline, picture: glance.avatar, companion: glance.companion)
            .background(.ultraThinMaterial, in: .rect(cornerRadius: 30, style: .continuous))
            .padding(.horizontal, 10)
            .padding(.bottom, 110)
        }
      }
      .foregroundStyle(scheme == .dark ? Color(white: 0.95) : Color(white: 0.15))
      .padding(.top, 70)
    }
  }
}

private struct Accessory<Content: View>: View {
  let width: CGFloat
  @ViewBuilder let content: Content

  var body: some View {
    content
      .padding(.horizontal, width > 72 ? 12 : 0)
      .frame(width: width, height: 72)
      .background(.white.opacity(0.14), in: .rect(cornerRadius: width > 72 ? 20 : 36, style: .continuous))
  }
}

private struct Island: View {
  let glance: Glance

  var body: some View {
    VStack(spacing: 28) {
      if let deadline = glance.deadlines.first {
        Pill {
          IslandParts.avatar(glance.avatar, companion: glance.companion)
        } trailing: {
          IslandParts.countdown(to: deadline.deadline)
        }
        Pill {
          IslandParts.avatar(glance.avatar, companion: glance.companion)
        } trailing: {
          IslandParts.thinking()
        }
        DeadlineLockView(deadline: deadline, picture: glance.avatar, companion: glance.companion)
          .background(.black, in: .rect(cornerRadius: 44, style: .continuous))
        ReplyLockView(
          companion: glance.companion, picture: glance.avatar, startedAt: Timestamp(.now.addingTimeInterval(-74))
        )
        .background(.black, in: .rect(cornerRadius: 44, style: .continuous))
      }
    }
    .environment(\.colorScheme, .dark)
    .foregroundStyle(.white)
    .padding(.horizontal, 12)
    .padding(.top, 60)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(Color(white: 0.92))
  }
}

/// The compact island: the camera's black capsule with something on each side.
private struct Pill<Leading: View, Trailing: View>: View {
  @ViewBuilder let leading: Leading
  @ViewBuilder let trailing: Trailing

  var body: some View {
    HStack {
      leading
      Spacer(minLength: 126)
      trailing
    }
    .padding(.horizontal, 10)
    .frame(width: 250, height: 37)
    .background(.black, in: .capsule)
  }
}

extension PanelFace {
  fileprivate var isCell: Bool {
    if case .cell = self { return true }
    return false
  }
}
