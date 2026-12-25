import AppKit
import LociModel
import SwiftUI

/// What a snapshot draws in place of things that do not render off screen — a web page, a video's frames —
/// and the moment of a reader it opens on. The app never sets it.
struct StandIns {
  var webPage: NSImage?
  /// This page is open over the conversation.
  var overlayPage: URL?
  /// What the page open over the conversation reports about itself.
  var overlayFacts: PageFacts?
  /// The list under the library button, over a page or beside the browser's address, is open.
  var keepListOpen = false
  /// What was just kept from the page, with the note under the library button up.
  var keeping: Keeping?
  var moment: MediaMoment?
  /// The pointer rests on the sidebar's foot, or on the first Mac in settings' list.
  var pointerOnMachineFoot = false
  var pointerOnFirstPairedMac = false
  /// Words of the reading text selected, with the bar over them.
  var selection: String?
  /// The pointer rests on this card in the gallery.
  var pointedCard: EntityID?
  /// The task dock is opened into its list.
  var taskDockOpen = false
  /// The follow card is up for this link.
  var followCard: URL?
  /// The gallery is scrolled to its end.
  var galleryAtEnd = false
  /// The episode playing in the play bar.
  var listening: EntityID?
  /// How far down the reading text is.
  var readThrough: Double?
  /// Typed into the library's link field, with the keyboard in it.
  var typed: String?
  /// The library shows only the items this far along.
  var libraryFilter: LibraryFilter?
  /// Expands the self-hosted relay group in Remote Settings.
  var relayExpanded = false
}

/// A reader of a video or audio item caught part way through.
struct MediaMoment {
  var playing = true
  /// Sentences chosen in the transcript, by index.
  var chosen: ClosedRange<Int>?
  /// The transcript was scrolled away from the sentence playing.
  var scrolledAway = false
  var subtitleMenuOpen = false
  var panel: MediaTab?
  var onlyKeyPoints = false
  /// The panel is folded away.
  var panelFolded = false
  /// How subtitles look is open in the panel.
  var styling = false
  /// The video fills the window.
  var fullScreen = false
}

extension EnvironmentValues {
  @Entry var standIns: StandIns?
}
