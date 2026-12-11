import Darwin
import Foundation
import LociModel
import Synchronization

/// Stat-validated in-memory cache for frequently read files under the store root so disk stays authoritative
/// while hot reads avoid repeated directory scans, file opens, and JSON decoding.
final class FileCache: Sendable {
  typealias Stamp = FolderIndex.Stamp

  struct CachedPanelFile: Sendable {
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

  struct CachedPanelFolder: Sendable {
    let folderStamp: Stamp?
    let files: [CachedPanelFile]
    let entries: [PanelEntry]
  }

  struct CachedPanelState: Sendable {
    let stamp: Stamp?
    let value: PanelState
  }

  struct CachedProjectSlot: Sendable {
    let filePath: String
    let stamp: Stamp?
    let project: Project?
  }

  struct CachedProjectsFolder: Sendable {
    let folderStamp: Stamp?
    let slots: [CachedProjectSlot]
    let sorted: [Project]
  }

  struct CachedProjectFile: Sendable {
    let stamp: Stamp
    let project: Project
  }

  struct CachedHostSettings: Sendable {
    let stamp: Stamp?
    let value: HostSettings
  }

  struct CachedModelSettings: Sendable {
    let stamp: Stamp?
    let value: ModelSettings
  }

  struct State: Sendable {
    var panelFolders: [String: CachedPanelFolder] = [:]
    var singlePanels: [String: CachedPanelFile] = [:]
    var panelStates: [String: CachedPanelState] = [:]
    var projectsFolder: CachedProjectsFolder?
    var projectsByPath: [String: CachedProjectFile] = [:]
    var seenOnlyStamps: [String: Stamp] = [:]
    var hostSettings: CachedHostSettings?
    var modelSettings: CachedModelSettings?
  }

  let state = Mutex(State())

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
      var cacheable = true
      var updatedFiles: [CachedPanelFile] = []
      var entries: [PanelEntry] = []
      updatedFiles.reserveCapacity(cached.files.count)
      entries.reserveCapacity(cached.files.count)
      for file in cached.files {
        if file.isValid() {
          updatedFiles.append(file)
          entries.append(file.entry)
        } else {
          changed = true
          guard let fresh = readCachedPanel(file.url, shownFolder: shownFolder, readEntry: readEntry) else {
            cacheable = false
            continue
          }
          entries.append(fresh.entry)
          if let cachedFile = fresh.cached {
            updatedFiles.append(cachedFile)
          } else {
            cacheable = false
          }
        }
      }
      if !changed { return cached.entries }
      if cacheable, Stamp.of(folderPath) == currentFolderStamp {
        storePanelFolder(folderPath, folderStamp: currentFolderStamp, files: updatedFiles, entries: entries)
      } else {
        state.withLock { _ = $0.panelFolders.removeValue(forKey: folderPath) }
      }
      return entries
    }

    guard currentFolderStamp != nil else {
      if Stamp.of(shownFolderPath) != nil { gcShown([]) }
      if Stamp.of(folderPath) == nil {
        state.withLock {
          $0.panelFolders[folderPath] = CachedPanelFolder(folderStamp: nil, files: [], entries: [])
        }
      }
      return []
    }

    let urls = list()
    let names = Set(urls.map { $0.deletingPathExtension().lastPathComponent })
    if Stamp.of(shownFolderPath) != nil { gcShown(names) }

    var previous: [String: CachedPanelFile] = Dictionary(minimumCapacity: cached?.files.count ?? 0)
    for file in cached?.files ?? [] { previous[file.path] = file }

    var cacheable = true
    var files: [CachedPanelFile] = []
    var entries: [PanelEntry] = []
    files.reserveCapacity(urls.count)
    entries.reserveCapacity(urls.count)
    for url in urls {
      let path = url.path(percentEncoded: false)
      if let reused = previous[path], reused.isValid() {
        files.append(reused)
        entries.append(reused.entry)
      } else if let fresh = readCachedPanel(url, shownFolder: shownFolder, readEntry: readEntry) {
        entries.append(fresh.entry)
        if let cachedFile = fresh.cached {
          files.append(cachedFile)
        } else {
          cacheable = false
        }
      } else {
        cacheable = false
      }
    }
    if cacheable, Stamp.of(folderPath) == currentFolderStamp {
      storePanelFolder(folderPath, folderStamp: currentFolderStamp, files: files, entries: entries)
    } else {
      state.withLock { _ = $0.panelFolders.removeValue(forKey: folderPath) }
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
    state.withLock { $0.singlePanels[path] = fresh.cached }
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
    } else {
      state.withLock { _ = $0.panelStates.removeValue(forKey: path) }
    }
    return value
  }

  func rememberPanelState(_ value: PanelState, at url: URL) {
    let path = url.path(percentEncoded: false)
    let stamp = Stamp.of(path)
    state.withLock { $0.panelStates[path] = CachedPanelState(stamp: stamp, value: value) }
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
    } else {
      state.withLock { $0.hostSettings = nil }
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

  private func readCachedPanel(
    _ url: URL, shownFolder: URL, readEntry: (URL) -> PanelEntry
  ) -> (entry: PanelEntry, cached: CachedPanelFile?)? {
    let path = url.path(percentEncoded: false)
    guard let beforeStamp = Stamp.of(path) else { return nil }
    let name = url.deletingPathExtension().lastPathComponent
    let shownPath = shownFolder.appending(path: "\(name).json").path(percentEncoded: false)
    let beforeShownStamp = Stamp.of(shownPath)
    let entry = readEntry(url)
    guard Stamp.of(path) == beforeStamp else {
      state.withLock { _ = $0.singlePanels.removeValue(forKey: path) }
      return (entry, nil)
    }
    if entry.problems.isEmpty {
      let file = CachedPanelFile(
        url: url, path: path, stamp: beforeStamp, shownPath: nil, shownStamp: nil, entry: entry)
      return (entry, file)
    }
    guard Stamp.of(shownPath) == beforeShownStamp else {
      state.withLock { _ = $0.singlePanels.removeValue(forKey: path) }
      return (entry, nil)
    }
    let file = CachedPanelFile(
      url: url, path: path, stamp: beforeStamp, shownPath: shownPath, shownStamp: beforeShownStamp, entry: entry)
    return (entry, file)
  }

  private func storePanelFolder(
    _ folderPath: String, folderStamp: Stamp?, files: [CachedPanelFile], entries: [PanelEntry]
  ) {
    state.withLock { state in
      state.panelFolders[folderPath] = CachedPanelFolder(folderStamp: folderStamp, files: files, entries: entries)
      for file in files { state.singlePanels[file.path] = file }
    }
  }
}
