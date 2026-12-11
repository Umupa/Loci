import Darwin
import Foundation
import LociModel
import Synchronization

/// Stat-validated in-memory cache for frequently read files under the store root so disk stays authoritative
/// while hot reads avoid repeated directory scans, file opens, and JSON decoding.
final class FileCache: Sendable {
  private typealias Stamp = FolderIndex.Stamp

  private struct CachedPanelFile: Sendable {
    let url: URL
    let path: String
    let stamp: Stamp
    let shownPath: String?
    let shownStamp: Stamp?
    let entry: PanelEntry

    func isValid() -> Bool {
      guard Stamp.of(path) == stamp else { return false }
      if let shownPath { return Stamp.of(shownPath) == shownStamp }
      return true
    }
  }

  private struct CachedPanelFolder: Sendable {
    let folderStamp: Stamp?
    let files: [CachedPanelFile]
    let entries: [PanelEntry]
  }

  private struct CachedPanelState: Sendable {
    let stamp: Stamp?
    let value: PanelState
  }

  private struct CachedProjectSlot: Sendable {
    let filePath: String
    let stamp: Stamp?
    let project: Project?
  }

  private struct CachedProjectsFolder: Sendable {
    let folderStamp: Stamp?
    let slots: [CachedProjectSlot]
    let sorted: [Project]
  }

  private struct CachedProjectFile: Sendable {
    let stamp: Stamp
    let project: Project
  }

  private struct CachedHostSettings: Sendable {
    let stamp: Stamp?
    let value: HostSettings
  }

  private struct CachedModelSettings: Sendable {
    let stamp: Stamp?
    let value: ModelSettings
  }

  private struct State: Sendable {
    var panelFolders: [String: CachedPanelFolder] = [:]
    var singlePanels: [String: CachedPanelFile] = [:]
    var panelStates: [String: CachedPanelState] = [:]
    var projectsFolder: CachedProjectsFolder?
    var projectsByPath: [String: CachedProjectFile] = [:]
    var seenOnlyStamps: [String: Stamp] = [:]
    var hostSettings: CachedHostSettings?
    var modelSettings: CachedModelSettings?
  }

  private let state = Mutex(State())

  func panels(
    in panelsFolder: URL, shownFolder: URL, list: () -> [URL], gcShown: (Set<String>) -> Void,
    readEntry: (URL) -> PanelEntry
  ) -> [PanelEntry] {
    let folderPath = panelsFolder.path(percentEncoded: false)
    let shownFolderPath = shownFolder.path(percentEncoded: false)
    let currentFolderStamp = Stamp.of(folderPath)
    let cached = state.withLock { $0.panelFolders[folderPath] }

    if let cached, cached.folderStamp == currentFolderStamp {
      guard currentFolderStamp != nil else { return [] }
      var changed = false
      var updatedFiles: [CachedPanelFile] = []
      updatedFiles.reserveCapacity(cached.files.count)
      for file in cached.files {
        if file.isValid() {
          updatedFiles.append(file)
        } else {
          changed = true
          if let fresh = readCachedPanel(file.url, shownFolder: shownFolder, readEntry: readEntry) {
            updatedFiles.append(fresh)
          }
        }
      }
      if !changed { return cached.entries }
      let entries = updatedFiles.map(\.entry)
      if Stamp.of(folderPath) == currentFolderStamp {
        storePanelFolder(folderPath, folderStamp: currentFolderStamp, files: updatedFiles, entries: entries)
      }
      return entries
    }

    guard currentFolderStamp != nil else {
      if Stamp.of(shownFolderPath) != nil { gcShown([]) }
      state.withLock {
        $0.panelFolders[folderPath] = CachedPanelFolder(folderStamp: nil, files: [], entries: [])
      }
      return []
    }

    let urls = list()
    let names = Set(urls.map { $0.deletingPathExtension().lastPathComponent })
    if Stamp.of(shownFolderPath) != nil { gcShown(names) }

    var previous: [String: CachedPanelFile] = Dictionary(minimumCapacity: cached?.files.count ?? 0)
    for file in cached?.files ?? [] { previous[file.path] = file }

    var files: [CachedPanelFile] = []
    files.reserveCapacity(urls.count)
    for url in urls {
      let path = url.path(percentEncoded: false)
      if let reused = previous[path], reused.isValid() {
        files.append(reused)
      } else if let fresh = readCachedPanel(url, shownFolder: shownFolder, readEntry: readEntry) {
        files.append(fresh)
      }
    }
    let entries = files.map(\.entry)
    if Stamp.of(folderPath) == currentFolderStamp {
      storePanelFolder(folderPath, folderStamp: currentFolderStamp, files: files, entries: entries)
    }
    return entries
  }

  func panel(at url: URL, shownFolder: URL, readEntry: (URL) -> PanelEntry) -> PanelEntry? {
    let path = url.path(percentEncoded: false)
    guard let currentStamp = Stamp.of(path) else {
      state.withLock { _ = $0.singlePanels.removeValue(forKey: path) }
      return nil
    }
    if let cached = state.withLock({ $0.singlePanels[path] }), cached.stamp == currentStamp, cached.isValid() {
      return cached.entry
    }
    guard let fresh = readCachedPanel(url, shownFolder: shownFolder, readEntry: readEntry) else { return nil }
    state.withLock { $0.singlePanels[path] = fresh }
    return fresh.entry
  }

  func invalidatePanel(at url: URL) {
    let path = url.path(percentEncoded: false)
    state.withLock { _ = $0.singlePanels.removeValue(forKey: path) }
  }

  func panelState(at url: URL, load: () -> PanelState) -> PanelState {
    let path = url.path(percentEncoded: false)
    let currentStamp = Stamp.of(path)
    if let cached = state.withLock({ $0.panelStates[path] }), cached.stamp == currentStamp {
      return cached.value
    }
    let value = currentStamp == nil ? PanelState() : load()
    if Stamp.of(path) == currentStamp {
      state.withLock { $0.panelStates[path] = CachedPanelState(stamp: currentStamp, value: value) }
    }
    return value
  }

  func rememberPanelState(_ value: PanelState, at url: URL) {
    let path = url.path(percentEncoded: false)
    let stamp = Stamp.of(path)
    state.withLock { $0.panelStates[path] = CachedPanelState(stamp: stamp, value: value) }
  }

  func projects(
    in projectsFolder: URL, listSubfolders: () -> [URL], fileName: String, load: (URL) -> Project?
  ) -> [Project] {
    let folderPath = projectsFolder.path(percentEncoded: false)
    let currentFolderStamp = Stamp.of(folderPath)
    let cached = state.withLock { $0.projectsFolder }

    if let cached, cached.folderStamp == currentFolderStamp {
      guard currentFolderStamp != nil else { return [] }
      var changed = false
      var updatedSlots: [CachedProjectSlot] = []
      updatedSlots.reserveCapacity(cached.slots.count)
      for slot in cached.slots {
        let currentStamp = Stamp.of(slot.filePath)
        if currentStamp == slot.stamp {
          updatedSlots.append(slot)
        } else {
          changed = true
          updatedSlots.append(readProjectSlot(filePath: slot.filePath, stamp: currentStamp, load: load))
        }
      }
      if !changed { return cached.sorted }
      let sorted = Self.sortedProjects(updatedSlots)
      if Stamp.of(folderPath) == currentFolderStamp {
        storeProjectsFolder(folderStamp: currentFolderStamp, slots: updatedSlots, sorted: sorted)
      }
      return sorted
    }

    guard currentFolderStamp != nil else {
      state.withLock { $0.projectsFolder = CachedProjectsFolder(folderStamp: nil, slots: [], sorted: []) }
      return []
    }

    let subfolders = listSubfolders()
    var previous: [String: CachedProjectSlot] = Dictionary(minimumCapacity: cached?.slots.count ?? 0)
    for slot in cached?.slots ?? [] { previous[slot.filePath] = slot }

    var slots: [CachedProjectSlot] = []
    slots.reserveCapacity(subfolders.count)
    for folder in subfolders {
      let fileURL = folder.appending(path: fileName)
      let filePath = fileURL.path(percentEncoded: false)
      let stamp = Stamp.of(filePath)
      if let reused = previous[filePath], reused.stamp == stamp {
        slots.append(reused)
      } else {
        slots.append(readProjectSlot(filePath: filePath, stamp: stamp, load: load))
      }
    }
    let sorted = Self.sortedProjects(slots)
    if Stamp.of(folderPath) == currentFolderStamp {
      storeProjectsFolder(folderStamp: currentFolderStamp, slots: slots, sorted: sorted)
    }
    return sorted
  }

  func project(at url: URL, relativePath: String, load: () throws -> Project) throws -> Project {
    let path = url.path(percentEncoded: false)
    guard let currentStamp = Stamp.of(path) else {
      state.withLock { _ = $0.projectsByPath.removeValue(forKey: path) }
      throw StoreError.notFound(relativePath)
    }
    if let cached = state.withLock({ $0.projectsByPath[path] }), cached.stamp == currentStamp {
      return cached.project
    }
    let decoded = try load()
    if Stamp.of(path) == currentStamp {
      state.withLock { $0.projectsByPath[path] = CachedProjectFile(stamp: currentStamp, project: decoded) }
    }
    return decoded
  }

  func rememberProject(_ project: Project, at url: URL, relativePath: String, seenOnly: Bool) {
    let path = url.path(percentEncoded: false)
    let stamp = Stamp.of(path)
    state.withLock { state in
      if let stamp {
        state.projectsByPath[path] = CachedProjectFile(stamp: stamp, project: project)
        if seenOnly {
          state.seenOnlyStamps[relativePath] = stamp
        } else {
          state.seenOnlyStamps.removeValue(forKey: relativePath)
        }
        if let folder = state.projectsFolder, let index = folder.slots.firstIndex(where: { $0.filePath == path }) {
          var slots = folder.slots
          slots[index] = CachedProjectSlot(filePath: path, stamp: stamp, project: project)
          state.projectsFolder = CachedProjectsFolder(
            folderStamp: folder.folderStamp, slots: slots, sorted: Self.sortedProjects(slots))
        }
      } else {
        state.projectsByPath.removeValue(forKey: path)
        state.seenOnlyStamps.removeValue(forKey: relativePath)
      }
    }
  }

  func invalidateProject(at url: URL, relativePath: String) {
    let path = url.path(percentEncoded: false)
    state.withLock { state in
      state.projectsByPath.removeValue(forKey: path)
      state.seenOnlyStamps.removeValue(forKey: relativePath)
      state.projectsFolder = nil
    }
  }

  /// Returns `true` when `relativePath` still has the exact file stamp written by `markProjectSeen`, so the
  /// echoed FSEvents callback can be suppressed without missing external edits.
  func consumeSeenOnlyEvent(relativePath: String, at url: URL) -> Bool {
    guard let recorded = state.withLock({ $0.seenOnlyStamps[relativePath] }) else { return false }
    if Stamp.of(url.path(percentEncoded: false)) == recorded { return true }
    state.withLock { state in
      if state.seenOnlyStamps[relativePath] == recorded {
        state.seenOnlyStamps.removeValue(forKey: relativePath)
      }
    }
    return false
  }

  func hostSettings(at url: URL, load: () throws -> HostSettings) throws -> HostSettings {
    let path = url.path(percentEncoded: false)
    let currentStamp = Stamp.of(path)
    if let cached = state.withLock({ $0.hostSettings }), cached.stamp == currentStamp {
      return cached.value
    }
    let decoded = currentStamp == nil ? HostSettings() : try load()
    if Stamp.of(path) == currentStamp {
      state.withLock { $0.hostSettings = CachedHostSettings(stamp: currentStamp, value: decoded) }
    }
    return decoded
  }

  func rememberHostSettings(_ value: HostSettings, at url: URL) {
    let stamp = Stamp.of(url.path(percentEncoded: false))
    state.withLock { $0.hostSettings = CachedHostSettings(stamp: stamp, value: value) }
  }

  func modelSettings(at url: URL, load: () throws -> ModelSettings) throws -> ModelSettings {
    let path = url.path(percentEncoded: false)
    let currentStamp = Stamp.of(path)
    if let cached = state.withLock({ $0.modelSettings }), cached.stamp == currentStamp {
      return cached.value
    }
    let decoded = currentStamp == nil ? ModelSettings() : try load()
    if Stamp.of(path) == currentStamp {
      state.withLock { $0.modelSettings = CachedModelSettings(stamp: currentStamp, value: decoded) }
    }
    return decoded
  }

  func rememberModelSettings(_ value: ModelSettings, at url: URL) {
    let stamp = Stamp.of(url.path(percentEncoded: false))
    state.withLock { $0.modelSettings = CachedModelSettings(stamp: stamp, value: value) }
  }

  private func readCachedPanel(_ url: URL, shownFolder: URL, readEntry: (URL) -> PanelEntry) -> CachedPanelFile? {
    let path = url.path(percentEncoded: false)
    guard let beforeStamp = Stamp.of(path) else { return nil }
    let entry = readEntry(url)
    let stamp = Stamp.of(path) ?? beforeStamp
    let shownPath =
      entry.problems.isEmpty
      ? nil : shownFolder.appending(path: "\(entry.name).json").path(percentEncoded: false)
    let shownStamp = shownPath.flatMap(Stamp.of)
    return CachedPanelFile(
      url: url, path: path, stamp: stamp, shownPath: shownPath, shownStamp: shownStamp, entry: entry)
  }

  private func storePanelFolder(
    _ folderPath: String, folderStamp: Stamp?, files: [CachedPanelFile], entries: [PanelEntry]
  ) {
    state.withLock { state in
      state.panelFolders[folderPath] = CachedPanelFolder(folderStamp: folderStamp, files: files, entries: entries)
      for file in files { state.singlePanels[file.path] = file }
    }
  }

  private func readProjectSlot(filePath: String, stamp: Stamp?, load: (URL) -> Project?) -> CachedProjectSlot {
    guard let stamp else { return CachedProjectSlot(filePath: filePath, stamp: nil, project: nil) }
    if let single = state.withLock({ $0.projectsByPath[filePath] }), single.stamp == stamp {
      return CachedProjectSlot(filePath: filePath, stamp: stamp, project: single.project)
    }
    let project = load(URL(filePath: filePath))
    let afterStamp = Stamp.of(filePath)
    if let project, afterStamp == stamp {
      state.withLock { $0.projectsByPath[filePath] = CachedProjectFile(stamp: stamp, project: project) }
    }
    return CachedProjectSlot(filePath: filePath, stamp: afterStamp, project: project)
  }

  private func storeProjectsFolder(folderStamp: Stamp?, slots: [CachedProjectSlot], sorted: [Project]) {
    state.withLock { $0.projectsFolder = CachedProjectsFolder(folderStamp: folderStamp, slots: slots, sorted: sorted) }
  }

  private static func sortedProjects(_ slots: [CachedProjectSlot]) -> [Project] {
    slots.compactMap(\.project).sorted { ($0.createdAt, $0.id.description) < ($1.createdAt, $1.id.description) }
  }
}
