import LociModel
import LociReaderKit
import SwiftUI

/// The one thing playing in a window, a podcast episode or a video, kept by the window rather than its page,
/// so the sound goes on wherever the window goes. It always shows in the play bar under the page; a video left
/// while playing also shows its picture, in a corner of the page or in the system's picture in picture.
@MainActor
@Observable
final class NowPlaying {
  /// Where the picture of a video shows, besides its own page.
  enum Picture: Equatable {
    case none, corner
    /// In the system's picture in picture, over every app.
    case system
  }

  private(set) var item: Item?
  private(set) var player: Player?
  private var inSystem = false
  private var pictureAway = false

  /// Plays `item` on the player its page made, stopping whatever played before where it was.
  func play(_ item: Item, on player: Player) {
    if let current = self.player, current !== player { stop() }
    self.item = item
    self.player = player
    pictureAway = false
    player.play()
  }

  /// The player of `item`, if it is what plays.
  func player(of item: EntityID) -> Player? {
    self.item?.id == item ? player : nil
  }

  /// Stops the sound, keeping where it got to.
  func stop() {
    player?.close()
    player = nil
    item = nil
    inSystem = false
    pictureAway = false
  }

  /// The page of `item` was left: what plays goes on, and a video that does not play stops.
  func left(_ item: EntityID) {
    guard self.item?.id == item, case .video = self.item?.kind, player?.playing != true else { return }
    stop()
  }

  /// Puts the picture of a video away, or brings it back; its sound goes on either way.
  func togglePicture() {
    pictureAway.toggle()
  }

  /// The video went to the system's picture in picture, or came back from it.
  func handOver(toSystem: Bool) {
    inSystem = toSystem
  }

  /// Whether the play bar shows while `front` is the item whose page is on top: always, but on a video's own page,
  /// which has the controls under the picture.
  func showsBar(front: EntityID?) -> Bool {
    guard let item else { return false }
    return item.isVideo ? front != item.id : true
  }

  func picture(front: EntityID?) -> Picture {
    guard let item, item.isVideo, front != item.id else { return .none }
    return inSystem ? .system : pictureAway ? .none : .corner
  }
}

extension Item {
  var isVideo: Bool {
    if case .video = kind { true } else { false }
  }
}

extension EnvironmentValues {
  @Entry var nowPlaying: NowPlaying?
}
