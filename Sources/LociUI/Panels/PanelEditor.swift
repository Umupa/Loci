import Foundation
import LociModel
import SwiftUI

/// The person's edits to a panel that the host has not shown back yet, so each shows the moment it is made.
struct PendingEdits: Equatable {
  private(set) var edits: [PanelEdit] = []

  mutating func add(_ edit: PanelEdit) {
    edits.append(edit)
  }

  mutating func drop(_ edit: PanelEdit) {
    if let index = edits.firstIndex(of: edit) { edits.remove(at: index) }
  }

  /// The host's panel with the edits still on their way made on it.
  func shown(over panel: Panel) -> Panel {
    edits.reduce(panel) { shown, edit in (try? shown.applying(edit)) ?? shown }
  }

  /// Forgets the edits the host's panel already has.
  mutating func settle(on panel: Panel) {
    edits.removeAll { edit in
      switch edit {
      case .put: (try? panel.applying(edit)) == panel
      case .remove(let id): panel.place(of: id) == nil
      }
    }
  }
}

/// Loci's items new to a panel since it was last shown, ringed in amber for a moment.
enum Arrivals {
  static func new(in panel: Panel, since before: Panel?) -> Set<String> {
    guard let before else { return [] }
    let known = Set(before.sections.flatMap { $0.items.map(\.id) })
    return Set(panel.sections.flatMap { $0.items.filter { $0.by == .loci && !known.contains($0.id) }.map(\.id) })
  }
}

/// One panel's edits as the person makes them: shown at once, sent to the host, and each with its undo.
@MainActor
@Observable
final class PanelEditor {
  private(set) var pending = PendingEdits()
  /// Loci's items that just came in.
  private(set) var arrived: Set<String>
  /// Increments only when the non-item body shape of the panel changes, giving `.id(...)` an O(1) integer key.
  private(set) var faceGeneration = 0
  /// How long an item that came in stays ringed.
  static let ringed = Duration.milliseconds(2400)
  @ObservationIgnored private var latest: Panel?
  @ObservationIgnored private var latestFace: PanelBody?
  @ObservationIgnored private weak var undoManager: UndoManager?

  init(arrived: Set<String> = []) {
    self.arrived = arrived
  }

  func shown(_ panel: Panel) -> Panel {
    pending.shown(over: panel)
  }

  /// Takes in the host's panel as it is now.
  func settle(on panel: Panel) {
    let previous = latest
    let new = Arrivals.new(in: panel, since: previous)
    if previous != panel {
      let nextFace = panel.body.face
      if let latestFace, latestFace != nextFace {
        faceGeneration += 1
      }
      latestFace = nextFace
    }
    latest = panel
    pending.settle(on: panel)
    guard !new.isEmpty else { return }
    arrived.formUnion(new)
    Task {
      try? await Task.sleep(for: Self.ringed)
      arrived.subtract(new)
    }
  }

  /// Makes the edit on the panel as shown, and registers the edit that takes it back.
  func make(_ edit: PanelEdit, send: @escaping @MainActor (PanelEdit) async -> Bool, undoManager: UndoManager?) {
    self.undoManager = undoManager
    guard let latest else { return }
    let shown = shown(latest)
    guard (try? shown.applying(edit)) != nil, let back = edit.reverse(in: shown) else { return }
    pending.add(edit)
    Task {
      if await !send(edit) { pending.drop(edit) }
    }
    undoManager?.registerUndo(withTarget: self) { editor in
      MainActor.assumeIsolated { editor.make(back, send: send, undoManager: editor.undoManager) }
    }
  }

  /// Keeps the person's take on a list line, and registers the take it had before.
  func mark(
    _ line: PanelLineKey, _ mark: PanelLineMark, was: PanelLineMark,
    send: @escaping @MainActor (PanelLineKey, PanelLineMark) async -> Bool, undoManager: UndoManager?
  ) {
    self.undoManager = undoManager
    Task { _ = await send(line, mark) }
    undoManager?.registerUndo(withTarget: self) { editor in
      MainActor.assumeIsolated { editor.mark(line, was, was: mark, send: send, undoManager: editor.undoManager) }
    }
  }
}

/// What a panel's rows can do to the panel they are in; kept as a stable observable controller so passing it
/// through the environment never invalidates descendants unless the fields they read actually change.
@MainActor
@Observable
final class PanelEditing: Equatable {
  /// Whether edits are currently allowed (false when viewing an offline remote Mac).
  var enabled: Bool
  /// Loci's items that just came in, ringed in amber for a moment.
  var arrived: Set<String>
  /// The person's take on the lines of the panel's lists.
  var marks: [PanelLineKey: PanelLineMark]
  /// The panel as shown, with the edits on their way made on it.
  @ObservationIgnored var panel: Panel
  @ObservationIgnored var make: (PanelEdit) -> Void
  @ObservationIgnored var mark: (PanelLineKey, PanelLineMark) -> Void
  /// The id of an item the person adds.
  @ObservationIgnored var newID: () -> String

  init(
    panel: Panel, enabled: Bool = true, make: @escaping (PanelEdit) -> Void = { _ in },
    mark: @escaping (PanelLineKey, PanelLineMark) -> Void = { _, _ in },
    newID: @escaping () -> String = PanelItemIDs.random.make,
    arrived: Set<String> = [], marks: [PanelLineKey: PanelLineMark] = [:]
  ) {
    self.panel = panel
    self.enabled = enabled
    self.make = make
    self.mark = mark
    self.newID = newID
    self.arrived = arrived
    self.marks = marks
  }

  /// Updates non-observed handlers and panel snapshot in place without touching observed state.
  func updateHandlers(
    panel: Panel, make: @escaping (PanelEdit) -> Void, mark: @escaping (PanelLineKey, PanelLineMark) -> Void,
    newID: @escaping () -> String
  ) {
    self.panel = panel
    self.make = make
    self.mark = mark
    self.newID = newID
  }

  /// Updates observed state outside `body` (e.g. in `onChange`), mutating only when values differ.
  func syncState(enabled: Bool, arrived: Set<String>, marks: [PanelLineKey: PanelLineMark]) {
    if self.enabled != enabled { self.enabled = enabled }
    if self.arrived != arrived { self.arrived = arrived }
    if self.marks != marks { self.marks = marks }
  }

  nonisolated static func == (lhs: PanelEditing, rhs: PanelEditing) -> Bool {
    lhs === rhs
  }
}

extension EnvironmentValues {
  @Entry var panelEditing: PanelEditing?
}
