import Foundation
import LociModel
import LociStore

/// Caches per-item media sizes validated by stat/lstat so storage reports avoid scanning unchanged folders.
actor StorageCache {
  private var records: [EntityID: MediaSpaceRecord] = [:]
  private var dirty: Set<EntityID> = []
  private var allDirty = false
  private(set) var directoryScans = 0

  func invalidate(_ id: EntityID) {
    dirty.insert(id)
  }

  func invalidateAll() {
    allDirty = true
    dirty.removeAll()
  }

  func spaces(for items: [Item], in store: Store) -> [ItemSpace] {
    let forceAll = allDirty
    allDirty = false
    var activeIDs: Set<EntityID> = []
    var result: [ItemSpace] = []
    result.reserveCapacity(items.count)
    for item in items {
      let audio: Bool
      switch item.kind {
      case .video: audio = false
      case .audio: audio = true
      case .article, .paper, .repository, .book: continue
      }
      activeIDs.insert(item.id)
      let wasDirty = dirty.remove(item.id) != nil
      let previous = records[item.id]
      let forceScan = forceAll || (wasDirty && previous?.bytes == nil)
      let bytes: Int64?
      if let probed = try? store.mediaSpaceRecord(of: item.id, previous: previous, forceScan: forceScan) {
        records[item.id] = probed.record
        if probed.scanned { directoryScans += 1 }
        bytes = probed.record.bytes
      } else {
        records.removeValue(forKey: item.id)
        bytes = nil
      }
      result.append(ItemSpace(item: item.id, isAudio: audio, bytes: bytes, fromLink: item.source != nil))
    }
    if records.count > activeIDs.count {
      for id in records.keys where !activeIDs.contains(id) {
        records.removeValue(forKey: id)
      }
    }
    return result
  }
}

/// O-S6–O-S8: what the media takes, and giving it back or keeping it again.
extension LocalHost {
  public func storage() async throws(HostError) -> StorageReport {
    let items = try await listItems()
    let spaces = await storageCache.spaces(for: items, in: store)
    let disk = store.disk()
    return StorageReport(
      capacity: disk.capacity, available: disk.available, items: spaces,
      speechModels: await library.context.equipment.modelSpace())
  }

  public func freeMediaSpace(_ item: EntityID) async throws(HostError) -> Done {
    guard try attempt({ try store.item(item) }).source != nil else {
      throw .invalidRequest("only media that came from a link can be watched online instead")
    }
    await library.queue.pause(item)
    try attempt {
      try store.saveImportChoice(choice(of: item, keeping: .online), of: item)
      try store.deleteMedia(of: item)
    }
    await library.queue.forget(item)
    await follow([.item(item), .media])
    return Done()
  }

  public func saveMediaLocally(_ item: EntityID) async throws(HostError) -> Job {
    try attempt { try store.saveImportChoice(choice(of: item, keeping: .local), of: item) }
    await library.queue.begin(item, at: .download)
    await follow([.item(item), .media])
    return await library.queue.job(of: item) ?? Job(item: item, stage: .download, state: .queued)
  }

  /// The item's choice with how it is kept changed; an item taken in before choices were kept starts from the
  /// first one.
  private func choice(of item: EntityID, keeping: ImportChoice.Keeping) throws -> ImportChoice {
    let settings = try store.settings()
    var choice =
      try store.importChoice(of: item)
      ?? ImportChoice.first(
        readerLanguage: library.context.targetLanguage, speechModel: settings.speechModel ?? .recommended)
    choice.keeping = keeping
    return choice
  }
}
