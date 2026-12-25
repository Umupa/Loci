import LociModel
import LociStore

/// Brings the database up to date with what changed and tells the subscriptions the changes affect.
struct Follower: Sendable {
  let store: Store
  let database: StoreDatabase
  let hub: Hub
  let storageCache: StorageCache?

  init(store: Store, database: StoreDatabase, hub: Hub, storageCache: StorageCache? = nil) {
    self.store = store
    self.database = database
    self.hub = hub
    self.storageCache = storageCache
  }

  func follow(_ changes: Set<ContentChange>) async {
    if let storageCache {
      if changes.contains(.everything) {
        await storageCache.invalidateAll()
      } else {
        for change in changes {
          if case .itemMedia(let id) = change {
            await storageCache.invalidate(id)
          }
        }
      }
    }
    let onDisk = changes.filter { !$0.leavesMirrorsAlone }
    if !onDisk.isEmpty {
      do {
        await hub.followed(onDisk, problems: try database.apply(onDisk, from: store))
      } catch {
        await hub.failed(String(describing: error))
      }
    }
    await hub.refresh(changes)
  }
}

extension ContentChange {
  /// Changes that leave the database's mirrors as they were: what the host keeps in memory, and files that
  /// are read afresh each time.
  var leavesMirrorsAlone: Bool {
    switch self {
    case .reading, .job, .media, .follows, .itemMedia, .translation, .chat: true
    case .item, .notes, .everything: false
    }
  }
}
