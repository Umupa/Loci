import LociModel
import SwiftUI

/// What every page of the window shares: covers, pictures, deletions and pictures in flight.
struct WindowShared: ViewModifier {
  let covers: Covers
  let itemPages: ItemPageCache
  let deletions: Deletions
  let pictures: WebPictures
  let flights: Flights
  let followCardLink: URL?

  func body(content: Content) -> some View {
    content
      .environment(\.covers, covers)
      .environment(\.itemPages, itemPages)
      .environment(\.deletions, deletions)
      .environment(\.webPictures, pictures)
      .environment(\.flights, flights)
      .environment(\.followCardLink, followCardLink)
  }
}

/// Stable reference controller for window-level closures so `MachineWindow.body` updates never recreate
/// environment action structs or invalidate descendants.
@MainActor
final class WindowActionBox {
  var openPageHandler: (Page) -> Void = { _ in }
  var openPlaceHandler: (Place) -> Void = { _ in }
  var showFailureHandler: (HostError) -> Void = { _ in }
  var attachHandler: () -> Void = {}

  lazy var openPage = OpenPage { [weak self] in self?.openPageHandler($0) }
  lazy var openPlace = OpenPlace { [weak self] in self?.openPlaceHandler($0) }
  lazy var showFailure = ShowFailure { [weak self] in self?.showFailureHandler($0) }
  lazy var attach: () -> Void = { [weak self] in self?.attachHandler() }
  lazy var failed: (HostError) -> Void = { [weak self] in self?.showFailureHandler($0) }
}
