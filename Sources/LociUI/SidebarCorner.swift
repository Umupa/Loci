import LociModel
import SwiftUI

/// The foot of the sidebar: the play bar while an episode plays, and under it how the library is and the update
/// button.
struct SidebarCorner: View {
  let health: Health?
  let nowPlaying: NowPlaying
  let front: EntityID?
  let open: (EntityID) -> Void

  var body: some View {
    VStack(spacing: Spacing.xxs) {
      PlayingBar(nowPlaying: nowPlaying, front: front, place: .sidebar, open: open)
        .padding(.horizontal, Spacing.xs)
        .padding(.top, Spacing.xxs)
      HStack {
        HealthIndicator(health: health)
        Spacer(minLength: 0)
        UpdateButton()
      }
      .padding(.horizontal, Spacing.s)
    }
    .padding(.bottom, Spacing.xs)
  }
}
