import LociModel
import SwiftUI

/// Stable reference controller for window-level closures so `MachineWindow.body` updates never recreate
/// environment action structs or invalidate descendants.
@MainActor
final class WindowActionBox {
  var openPageHandler: (Page) -> Void = { _ in }
  var openPlaceHandler: (Place) -> Void = { _ in }
  var showFailureHandler: (HostError) -> Void = { _ in }
  var attachHandler: () -> Void = {}
  var openedHandler: (WindowState) -> Void = { _ in }

  lazy var openPage = OpenPage { [weak self] in self?.openPageHandler($0) }
  lazy var openPlace = OpenPlace { [weak self] in self?.openPlaceHandler($0) }
  lazy var showFailure = ShowFailure { [weak self] in self?.showFailureHandler($0) }
  lazy var attach: () -> Void = { [weak self] in self?.attachHandler() }
  lazy var opened: (WindowState) -> Void = { [weak self] in self?.openedHandler($0) }
  lazy var failed: (HostError) -> Void = { [weak self] in self?.showFailureHandler($0) }
}
