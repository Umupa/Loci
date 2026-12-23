import LociModel
import LociReaderKit
import SwiftUI

/// A restrained floating capsule at the foot of the library while an episode plays: cover, title, hairline progress,
/// and play or pause. Tapping opens `ListenPage`, forming a cross-platform visual pair with the Mac's play bar.
struct MiniPlayer: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.listening) private var listening

  var body: some View {
    if let item = listening?.item {
      let player = listening?.player
      VStack(spacing: 0) {
        HStack(spacing: 10) {
          ItemFace(item: item, size: CGSize(width: 36, height: 36))
            .clipShape(.rect(cornerRadius: 8, style: .continuous))
          VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: item.title)
              .font(Typeface.line)
              .foregroundStyle(Ink.ink)
              .lineLimit(1)
            if let from = item.site ?? item.authors.first {
              Text(verbatim: from)
                .font(Typeface.small)
                .foregroundStyle(Ink.inkMuted)
                .lineLimit(1)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          Button {
            player?.toggle()
          } label: {
            Image(systemName: player?.playing == true ? "pause.fill" : "play.fill")
              .font(.system(size: 14, weight: .bold))
              .foregroundStyle(Ink.onAccent)
              .frame(width: 34, height: 34)
              .background(Ink.accent, in: .circle)
              .contentShape(.circle)
          }
          .buttonStyle(.plain)
          .pointerLift()
          .disabled(player == nil)
          .accessibilityLabel(Text(player?.playing == true ? .mobile("listen.pause") : .mobile("listen.play")))
        }
        .padding(.leading, 10)
        .padding(.trailing, 10)
        .padding(.top, 8)
        .padding(.bottom, 6)
        MiniPlayerProgress(player: player, fallbackLength: item.length)
          .padding(.horizontal, 18)
          .padding(.bottom, 3)
      }
      .background(Ink.cardVeil, in: Capsule(style: .circular))
      .lociGlass(in: Capsule(style: .circular), interactive: true)
      .overlay {
        Capsule(style: .circular)
          .strokeBorder(Ink.line, lineWidth: Metrics.hairline)
          .allowsHitTesting(false)
      }
      .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
      .contentShape(Capsule(style: .circular))
      .onTapGesture { shell.listenOpen = true }
      .accessibilityAddTraits(.isButton)
      .accessibilityLabel(Text(.mobile("listen.miniOpen")))
      .padding(.bottom, 8)
    }
  }
}

/// Isolates 4 Hz playback time updates to the 2 pt hairline inside `MiniPlayer` so the cover and title stay static.
private struct MiniPlayerProgress: View {
  let player: Player?
  let fallbackLength: Duration?

  var body: some View {
    let progress = ListenRing.progress(player?.time ?? .zero, of: player?.length ?? fallbackLength)
    GeometryReader { proxy in
      ZStack(alignment: .leading) {
        Capsule().fill(Ink.fillStrong)
        Capsule().fill(Ink.accent).frame(width: proxy.size.width * progress)
      }
    }
    .frame(height: 2)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
