import Foundation
import LociModel

/// What the app keeps about the panels beside the files Loci writes: the order the person left the column
/// in, when each panel was last refreshed by the app's clock, and the person's take on lines of their lists.
public struct PanelState: Hashable, Codable, Sendable {
  public var order: [PanelPlace] = []
  public var refreshed: [String: Timestamp] = [:]
  /// By panel name, then by line.
  public var marks: [String: [PanelLineKey: PanelLineMark]] = [:]
  /// Items the person removed, by panel name, so a copy Loci saves from before cannot bring them back, even
  /// one it wrote that the person took and then removed.
  public var removals: [String: [Removal]] = [:]
  /// Panels whose refresh the person paused.
  public var paused: Set<String> = []
  /// For a panel that follows a source's entries, the `seq` of the last entry a finished run was offered.
  public var fed: [String: Int64] = [:]
  /// For a panel that follows a source's entries, what the run under way was offered.
  public var offers: [String: PanelOffer] = [:]
  /// The entries watch triage chose for each panel that follows a source, newest first: all a refresh of it is
  /// offered.
  public var shownEntries: [String: [String]] = [:]

  /// The entries one run of a panel that follows a source was shown: only these may be picked in it.
  public struct PanelOffer: Hashable, Codable, Sendable {
    public let run: EntityID
    public let ids: [String]
    /// The `seq` of the last entry shown; the panel's `fed` once the run is done.
    public let through: Int64

    public init(run: EntityID, ids: [String], through: Int64) {
      self.run = run
      self.ids = ids
      self.through = through
    }
  }

  /// An item the person removed, and when.
  public struct Removal: Hashable, Codable, Sendable {
    public let id: String
    public let at: Timestamp
  }

  /// How many removals a panel keeps, and for how long; Loci's copies are never older than a refresh.
  public static let removalsKept = 50
  public static let removalsLast: Int64 = 7 * 24 * 3_600_000

  public init(
    order: [PanelPlace] = [], refreshed: [String: Timestamp] = [:],
    marks: [String: [PanelLineKey: PanelLineMark]] = [:]
  ) {
    self.order = order
    self.refreshed = refreshed
    self.marks = marks
  }

  /// Remembers that the person removed the item, forgetting removals too old or too many.
  public mutating func remember(removed id: String, from panel: String, at now: Timestamp) {
    let kept = (removals[panel] ?? []).filter { $0.id != id && Self.recent($0, now: now) }
    removals[panel] = Array((kept + [Removal(id: id, at: now)]).suffix(Self.removalsKept))
  }

  /// The ids of the items the person removed from the panel lately.
  public func removed(from panel: String, now: Timestamp) -> Set<String> {
    Set((removals[panel] ?? []).filter { Self.recent($0, now: now) }.map(\.id))
  }

  private static func recent(_ removal: Removal, now: Timestamp) -> Bool {
    now.millisecondsSince1970 - removal.at.millisecondsSince1970 < removalsLast
  }

  private enum CodingKeys: String, CodingKey {
    case order, refreshed, marks, removals, paused, fed, offers, shownEntries
  }

  /// A file that cannot be read is an empty state: the column falls back to its first order.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    order = (try? container.decodeIfPresent([PanelPlace].self, forKey: .order)) ?? []
    refreshed = (try? container.decodeIfPresent([String: Timestamp].self, forKey: .refreshed)) ?? [:]
    marks = (try? container.decodeIfPresent([String: [PanelLineKey: PanelLineMark]].self, forKey: .marks)) ?? [:]
    removals = (try? container.decodeIfPresent([String: [Removal]].self, forKey: .removals)) ?? [:]
    paused = (try? container.decodeIfPresent(Set<String>.self, forKey: .paused)) ?? []
    fed = (try? container.decodeIfPresent([String: Int64].self, forKey: .fed)) ?? [:]
    offers = (try? container.decodeIfPresent([String: PanelOffer].self, forKey: .offers)) ?? [:]
    shownEntries = (try? container.decodeIfPresent([String: [String]].self, forKey: .shownEntries)) ?? [:]
  }
}

extension Store {
  static let panelsFolder = "panels"
  static let panelStateFile = "panels.json"
  static let shownPanelsFolder = "panels-shown"
}

/// `panels/`: the panels Loci keeps beside the home's conversation. Loci writes them with `loci panel save`,
/// and the person may edit them by hand. In the home's state folder, out of Loci's reach, `panels.json`
/// keeps the rest and `panels-shown/` the last copy of each panel that could be shown.
extension HomeFiles {
  var panelsFolderURL: URL { folder.appending(path: Store.panelsFolder, directoryHint: .isDirectory) }
  private var shownPanelsURL: URL { stateFolder.appending(path: Store.shownPanelsFolder, directoryHint: .isDirectory) }

  /// Every panel file, by name. A file that can be shown is copied aside; one that cannot is shown as its
  /// last copy, so a file broken by hand leaves the panel as it was, even after the app restarts. A copy
  /// whose file is gone is forgotten.
  public func panels() -> [PanelEntry] {
    store.fileCache.panels(
      in: panelsFolderURL, shownFolder: shownPanelsURL,
      list: { store.files(in: panelsFolderURL, withExtension: "json") },
      gcShown: { names in
        for copy in store.files(in: shownPanelsURL, withExtension: "json")
        where !names.contains(copy.deletingPathExtension().lastPathComponent) {
          try? FileManager.default.removeItem(at: copy)
        }
      },
      readEntry: entry)
  }

  /// One panel file, as `panels()` reads it; `nil` when there is no such file.
  public func panel(named name: String) -> PanelEntry? {
    store.fileCache.panel(at: panelFile(named: name), shownFolder: shownPanelsURL, readEntry: entry)
  }

  private func entry(_ url: URL) -> PanelEntry {
    let name = url.deletingPathExtension().lastPathComponent
    let problems: [PanelProblem]
    do throws(PanelProblems) {
      let panel = try PanelCheck.read(try readPanelFile(url), name: name)
      keepShown(panel, source: url)
      return PanelEntry(name: name, panel: panel)
    } catch {
      problems = error.all
    }
    return PanelEntry(name: name, panel: shownPanel(named: name), problems: problems)
  }

  /// Writes the panel as `<name>.json`, in place of the one there.
  public func savePanel(_ panel: Panel) throws {
    try store.write(Formats.document(panel), to: panelFile(named: panel.name))
  }

  /// Removes the file and its copy; `notFound` when there is no such panel.
  public func removePanel(named name: String) throws {
    let url = panelFile(named: name)
    guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
      throw StoreError.notFound(store.relativePath(of: url))
    }
    try store.discard(url)
    try? FileManager.default.removeItem(at: shownPanelsURL.appending(path: "\(name).json"))
    store.fileCache.invalidatePanel(at: url)
  }

  public func panelState() -> PanelState {
    let url = stateFolder.appending(path: Store.panelStateFile)
    return store.fileCache.panelState(at: url) {
      (try? store.decodeJSON(PanelState.self, at: url)) ?? PanelState()
    }
  }

  @discardableResult
  public func changePanelState(_ change: (inout PanelState) -> Void) throws -> PanelState {
    let url = stateFolder.appending(path: Store.panelStateFile)
    var state = panelState()
    change(&state)
    try store.write(Formats.document(state), to: url)
    store.fileCache.rememberPanelState(state, at: url)
    return state
  }

  private func readPanelFile(_ url: URL) throws(PanelProblems) -> Data {
    do {
      return try store.read(url)
    } catch {
      throw PanelProblems(all: [PanelProblem("", "cannot be read: \(error)")])
    }
  }

  /// Writes the copy only when it differs, so reading the panels again and again writes nothing.
  private func keepShown(_ panel: Panel, source: URL) {
    let url = shownPanelsURL.appending(path: "\(panel.name).json")
    let sourcePath = source.path(percentEncoded: false)
    let shownPath = url.path(percentEncoded: false)
    if store.folderIndex.panelSynced(sourcePath: sourcePath, shownPath: shownPath) { return }
    guard let data = try? Formats.document(panel) else { return }
    if (try? store.read(url)) != data {
      try? store.write(data, to: url)
    }
    store.folderIndex.rememberPanelSynced(sourcePath: sourcePath, shownPath: shownPath)
  }

  private func shownPanel(named name: String) -> Panel? {
    guard let data = try? store.read(shownPanelsURL.appending(path: "\(name).json")) else { return nil }
    return try? PanelCheck.read(data, name: name)
  }

  private func panelFile(named name: String) -> URL {
    panelsFolderURL.appending(path: "\(name).json")
  }
}
