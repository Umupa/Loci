import Foundation
import LociModel

extension FileCache {
  func projects(
    in projectsFolder: URL, listSubfolders: () -> [URL], fileName: String, load: (URL) -> Project?
  ) -> [Project] {
    let folderPath = projectsFolder.path(percentEncoded: false)
    let currentFolderStamp = Stamp.of(folderPath)
    let cached = state.withLock { $0.projectsFolder }

    if let cached, cached.folderStamp == currentFolderStamp {
      guard currentFolderStamp != nil else { return [] }
      var changed = false
      var cacheable = true
      var updatedSlots: [CachedProjectSlot] = []
      updatedSlots.reserveCapacity(cached.slots.count)
      for slot in cached.slots {
        let currentStamp = Stamp.of(slot.filePath)
        if currentStamp == slot.stamp {
          updatedSlots.append(slot)
        } else {
          changed = true
          let read = readProjectSlot(filePath: slot.filePath, stamp: currentStamp, load: load)
          updatedSlots.append(read.slot)
          if !read.cacheable { cacheable = false }
        }
      }
      if !changed { return cached.sorted }
      let sorted = Self.sortedProjects(updatedSlots)
      if cacheable, Stamp.of(folderPath) == currentFolderStamp {
        storeProjectsFolder(folderStamp: currentFolderStamp, slots: updatedSlots, sorted: sorted)
      } else {
        state.withLock { $0.projectsFolder = nil }
      }
      return sorted
    }

    guard currentFolderStamp != nil else {
      if Stamp.of(folderPath) == nil {
        state.withLock { $0.projectsFolder = CachedProjectsFolder(folderStamp: nil, slots: [], sorted: []) }
      }
      return []
    }

    let subfolders = listSubfolders()
    var previous: [String: CachedProjectSlot] = Dictionary(minimumCapacity: cached?.slots.count ?? 0)
    for slot in cached?.slots ?? [] { previous[slot.filePath] = slot }

    var cacheable = true
    var slots: [CachedProjectSlot] = []
    slots.reserveCapacity(subfolders.count)
    for folder in subfolders {
      let fileURL = folder.appending(path: fileName)
      let filePath = fileURL.path(percentEncoded: false)
      let stamp = Stamp.of(filePath)
      if let reused = previous[filePath], reused.stamp == stamp {
        slots.append(reused)
      } else {
        let read = readProjectSlot(filePath: filePath, stamp: stamp, load: load)
        slots.append(read.slot)
        if !read.cacheable { cacheable = false }
      }
    }
    let sorted = Self.sortedProjects(slots)
    if cacheable, Stamp.of(folderPath) == currentFolderStamp {
      storeProjectsFolder(folderStamp: currentFolderStamp, slots: slots, sorted: sorted)
    } else {
      state.withLock { $0.projectsFolder = nil }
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
    } else {
      state.withLock { _ = $0.projectsByPath.removeValue(forKey: path) }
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

  private func readProjectSlot(
    filePath: String, stamp: Stamp?, load: (URL) -> Project?
  ) -> (slot: CachedProjectSlot, cacheable: Bool) {
    guard let stamp else { return (CachedProjectSlot(filePath: filePath, stamp: nil, project: nil), true) }
    if let single = state.withLock({ $0.projectsByPath[filePath] }), single.stamp == stamp {
      return (CachedProjectSlot(filePath: filePath, stamp: stamp, project: single.project), true)
    }
    let project = load(URL(filePath: filePath))
    guard Stamp.of(filePath) == stamp else {
      state.withLock { _ = $0.projectsByPath.removeValue(forKey: filePath) }
      return (CachedProjectSlot(filePath: filePath, stamp: stamp, project: project), false)
    }
    if let project {
      state.withLock { $0.projectsByPath[filePath] = CachedProjectFile(stamp: stamp, project: project) }
    }
    return (CachedProjectSlot(filePath: filePath, stamp: stamp, project: project), true)
  }

  private func storeProjectsFolder(folderStamp: Stamp?, slots: [CachedProjectSlot], sorted: [Project]) {
    state.withLock { $0.projectsFolder = CachedProjectsFolder(folderStamp: folderStamp, slots: slots, sorted: sorted) }
  }

  private static func sortedProjects(_ slots: [CachedProjectSlot]) -> [Project] {
    slots.compactMap(\.project).sorted { ($0.createdAt, $0.id.description) < ($1.createdAt, $1.id.description) }
  }
}
