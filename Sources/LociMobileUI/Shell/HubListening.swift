import LociGlance
import LociModel
import LociReaderKit
import SwiftUI

/// The episode playing, at the top of the companion's hub: its cover, its title and show, play or pause, stop, and
/// a line of how far it has played that moves as it plays. Tapping it anywhere else opens the player.
struct NowListening: View {
  let item: Item
  let player: Player?
  let stop: () -> Void
  let open: () -> Void

  var body: some View {
    VStack(spacing: 14) {
      HStack(spacing: 14) {
        ItemFace(item: item, size: CGSize(width: 56, height: 56))
        VStack(alignment: .leading, spacing: 3) {
          Text(verbatim: item.title).font(Typeface.line).foregroundStyle(Ink.ink).lineLimit(2)
          if let from = item.site ?? item.authors.first {
            Text(verbatim: from).font(Typeface.small).foregroundStyle(Ink.inkMuted).lineLimit(1)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Button {
          player?.toggle()
        } label: {
          Image(systemName: player?.playing == true ? "pause.fill" : "play.fill")
            .font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.onAccent)
            .frame(width: 44, height: 44)
            .background(Ink.accent, in: .circle)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .pointerLift()
        .disabled(player == nil)
        .accessibilityLabel(Text(player?.playing == true ? .mobile("listen.pause") : .mobile("listen.play")))
        Button(action: stop) {
          Image(systemName: "stop.fill")
            .font(.system(size: 14, weight: .bold)).foregroundStyle(Ink.ink)
            .frame(width: 44, height: 44)
            .background(Ink.fill, in: .circle)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .pointerLift()
        .accessibilityLabel(Text(.mobile("listen.stop")))
      }
      GeometryReader { proxy in
        ZStack(alignment: .leading) {
          Capsule().fill(Ink.fillStrong)
          Capsule().fill(Ink.accent)
            .frame(
              width: proxy.size.width * ListenRing.progress(player?.time ?? .zero, of: player?.length ?? item.length))
        }
      }
      .frame(height: 3)
    }
    .padding(14)
    .padding(.bottom, 2)
    .cardFace(corner: Metrics.cardCorner)
    .contentShape(.rect(cornerRadius: Metrics.cardCorner, style: .continuous))
    .onTapGesture(perform: open)
    .accessibilityAddTraits(.isButton)
  }
}
