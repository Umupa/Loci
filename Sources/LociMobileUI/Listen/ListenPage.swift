import LociModel
import LociReaderKit
import SwiftUI

#if canImport(UIKit)
  import AVKit
#endif

/// The episode playing, over everything: its cover, its title, where it is, the controls, and a drawer for
/// chapters and bilingual transcript. Pulling it down, or the chevron, leaves the sound playing with the mini
/// player floating at the foot of the library.
struct ListenPage: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.listening) private var listening
  @Environment(\.chromeInsets) private var insets
  @Environment(\.locale) private var locale
  @State private var media: Feed<MediaPage>?
  @State private var drawerOpen = false

  var body: some View {
    ZStack(alignment: .top) {
      Backdrop()
      if let item = listening?.item {
        let player = listening?.player
        VStack(spacing: 22) {
          HStack {
            GlassCircleButton(symbol: "chevron.down", label: .mobile("listen.close")) { shell.listenOpen = false }
            Spacer(minLength: 0)
            DownloadButton(item: item)
          }
          Spacer(minLength: 0)
          ItemFace(item: item, size: CGSize(width: 240, height: 240))
            .shadow(color: .black.opacity(0.25), radius: 24, y: 14)
          VStack(spacing: 6) {
            Text(verbatim: item.title).font(.system(size: 21, weight: .semibold)).foregroundStyle(Ink.ink)
              .multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            if let from = item.site ?? item.authors.first {
              Text(verbatim: from).font(Typeface.small).foregroundStyle(Ink.inkMuted)
            }
          }
          Scrubber(player: player, length: player?.length ?? item.length)
          Controls(player: player)
          if let trouble = listening?.trouble {
            TroubleLine(trouble: trouble)
          }
          Spacer(minLength: 0)
          Button {
            drawerOpen = true
          } label: {
            Label {
              Text(.mobile("listen.drawer"))
                .font(Typeface.small.weight(.medium))
            } icon: {
              Image(systemName: "text.alignleft")
                .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(Ink.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(Ink.fill, in: Capsule(style: .circular))
            .contentShape(Capsule(style: .circular))
          }
          .buttonStyle(.plain)
          .pointerHighlight()
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 28)
        .padding(.top, insets.top + 4)
        .padding(.bottom, insets.bottom + 12)
        .ignoresSafeArea()
        .subscribing(ItemMedia(item: item.id), into: $media)
        .sheet(isPresented: $drawerOpen) {
          ListenMediaDrawer(media: media?.value, player: player)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
      }
    }
    .gesture(DragGesture(minimumDistance: 30).onEnded { if $0.translation.height > 120 { shell.listenOpen = false } })
  }
}

/// Where the episode is, to drag to another place, with the time gone and the time left. Still until the
/// player is ready.
private struct Scrubber: View {
  let player: Player?
  let length: Duration?
  @State private var dragging: Double?

  var body: some View {
    let total = Double((length ?? .zero).roundedMilliseconds)
    let time = player?.time ?? .zero
    let now = dragging ?? (total > 0 ? Double(time.roundedMilliseconds) / total : 0)
    VStack(spacing: 8) {
      GeometryReader { proxy in
        ZStack(alignment: .leading) {
          Capsule().fill(Ink.fillStrong).frame(height: 5)
          Capsule().fill(Ink.accent).frame(width: proxy.size.width * min(max(now, 0), 1), height: 5)
        }
        .frame(maxHeight: .infinity)
        .contentShape(.rect)
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { dragging = min(max($0.location.x / max(proxy.size.width, 1), 0), 1) }
            .onEnded { _ in
              if let dragging, total > 0 { player?.seek(to: .milliseconds(Int(dragging * total))) }
              dragging = nil
            })
      }
      .frame(height: 24)
      HStack {
        Text(verbatim: ListenClock.text(time)).font(Typeface.monoSmall).foregroundStyle(Ink.inkMuted)
        Spacer(minLength: 0)
        if let length {
          Text(verbatim: "−" + ListenClock.text(max(length - time, .zero)))
            .font(Typeface.monoSmall).foregroundStyle(Ink.inkMuted)
        }
      }
    }
  }
}

/// How fast, back fifteen seconds, play or pause, on thirty seconds, and where the sound goes; there but not
/// working until the player is ready.
private struct Controls: View {
  let player: Player?

  var body: some View {
    HStack(spacing: 0) {
      Button {
        player?.set(PlaybackSpeedCycle.next(after: player?.speed ?? .normal))
      } label: {
        Text(verbatim: (player?.speed ?? .normal).label).font(.system(size: 15, weight: .semibold).monospacedDigit())
          .foregroundStyle(Ink.inkMuted)
          .frame(width: 52, height: 52)
      }
      .buttonStyle(.plain)
      .pointerHighlight()
      .accessibilityLabel(Text(.mobile("listen.speed")))
      .accessibilityValue(Text(verbatim: (player?.speed ?? .normal).label))
      Spacer(minLength: 8)
      round("gobackward.15", .mobile("listen.back")) { player?.skip(by: .seconds(-15)) }
      Spacer(minLength: 8)
      Button {
        player?.toggle()
      } label: {
        Image(systemName: player?.playing == true ? "pause.fill" : "play.fill")
          .font(.system(size: 28, weight: .bold)).foregroundStyle(Ink.onAccent)
          .frame(width: 72, height: 72)
          .background(Ink.accent, in: .circle)
      }
      .buttonStyle(.plain)
      .pointerLift()
      .keyboardShortcut(.space, modifiers: [])
      .accessibilityLabel(Text(player?.playing == true ? .mobile("listen.pause") : .mobile("listen.play")))
      Spacer(minLength: 8)
      round("goforward.30", .mobile("listen.forward")) { player?.skip(by: .seconds(30)) }
      Spacer(minLength: 8)
      AirPlayButton()
        .frame(width: 52, height: 52)
    }
    .disabled(player?.canPlay != true)
  }

  private func round(_ symbol: String, _ label: LocalizedStringResource, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 26, weight: .medium)).foregroundStyle(Ink.ink)
        .frame(width: 52, height: 52)
    }
    .buttonStyle(.plain)
    .pointerHighlight()
    .accessibilityLabel(Text(label))
  }
}

/// The system's AirPlay button.
private struct AirPlayButton: View {
  var body: some View {
    #if canImport(UIKit)
      AirPlayPicker()
    #else
      EmptyView()
    #endif
  }
}

#if canImport(UIKit)
  private struct AirPlayPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
      let picker = AVRoutePickerView()
      picker.tintColor = Ink.inkMuted.platform
      picker.activeTintColor = Ink.accent.platform
      return picker
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
  }
#endif

/// `12:04`, `1:02:13`: a clock of the episode.
enum ListenClock {
  static func text(_ duration: Duration) -> String {
    let seconds = max(0, duration.components.seconds)
    let (hours, minutes, rest) = (seconds / 3600, seconds % 3600 / 60, seconds % 60)
    return hours > 0
      ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
  }
}

/// The speeds a tap steps through, from normal up and back round.
enum PlaybackSpeedCycle {
  static let steps: [PlaybackSpeed] = [.normal, .quarterFaster, .halfFaster, .double, .threeQuarters]

  static func next(after speed: PlaybackSpeed) -> PlaybackSpeed {
    guard let index = steps.firstIndex(of: speed) else { return .normal }
    return steps[(index + 1) % steps.count]
  }
}

/// Why the episode is not playing, in a line under the controls.
private struct TroubleLine: View {
  let trouble: ListenTrouble

  var body: some View {
    Group {
      switch trouble {
      case .macAway: Text(.mobile("listen.macAway"))
      case .macSays(let reason): Text(verbatim: reason)
      case .wouldNotPlay: Text(.mobile("listen.wouldNotPlay"))
      }
    }
    .font(Typeface.small)
    .foregroundStyle(Ink.inkMuted)
    .multilineTextAlignment(.center)
    .lineLimit(3)
  }
}
