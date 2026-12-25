import Foundation
import LociMedia
import LociModel
import LociStore

/// The host in this process, over the Loci folder and its database.
///
/// Commands run concurrently: the store and the database are values, and the database serializes its
/// own writes. The hub tracks subscriptions and the cover reader remembers where each item lives.
public final class LocalHost: LociModel.Host, CommandHandler, RelaySettingsHandling {
  let store: Store
  let database: StoreDatabase
  let coverReader: CoverReader
  let environment: HostEnvironment
  let hub: Hub
  let storageCache = StorageCache()
  let deletions = Gate(limit: 1)
  let library: LibraryRuntime
  /// The follows, and what reading them found.
  let follows: FollowKeeper
  let followLine: FollowLine
  /// Pictures fetched from web pages for follow headers and covers.
  let pictures: WebPictureReader
  let relayCoordinator: RelayCoordinator

  private init(store: Store, database: StoreDatabase, environment: HostEnvironment, readingStateLost: Bool) {
    self.store = store
    self.database = database
    coverReader = CoverReader(store)
    self.environment = environment
    relayCoordinator =
      environment.relayCoordinator
      ?? RelayCoordinator(
        store: RelayConfigStore(root: store.root.appending(path: ".secrets", directoryHint: .isDirectory)))
    let hub = Hub(health: Health(database: .rebuilding, readingStateLost: readingStateLost, fileProblems: []))
    self.hub = hub
    let follower = Follower(store: store, database: database, hub: hub, storageCache: storageCache)
    let library = LibraryRuntime(store: store, database: database, environment: environment, follower: follower)
    self.library = library
    let libraryContext = library.context
    let follows = FollowKeeper(
      store: store, database: database, reader: environment.media.follows, now: environment.now,
      newID: environment.newID, ytDlp: { try? await libraryContext.ytDlp(needing: [], anonymous: true) },
      notify: { await follower.follow($0) })
    self.follows = follows
    followLine = FollowLine(follows: follows, now: environment.now)
    pictures = WebPictureReader(network: environment.media.network)
  }

  /// Opens the database and starts serving from it at once, while the mirrors are rebuilt from the files
  /// in the background. A database that cannot be used is reported, not repaired.
  public static func start(root: URL, database url: URL, environment: HostEnvironment)
    async throws(HostStartError) -> LocalHost
  {
    let database: StoreDatabase
    do throws(DatabaseOpenError) {
      database = try StoreDatabase.open(at: url)
    } catch {
      switch error {
      case .unreadable(let reason): throw .databaseUnreadable(reason)
      case .newerVersion(let unknown): throw .databaseFromNewerVersion(unknownMigrations: unknown)
      }
    }
    return try await begin(
      store: Store(root: root, discard: environment.discard), database: database, environment: environment,
      readingStateLost: false)
  }

  /// Starts with a new database, setting the unusable one aside. Reading positions are lost, and `Health`
  /// says so.
  public static func startReplacingDatabase(root: URL, database url: URL, environment: HostEnvironment)
    async throws(HostStartError) -> LocalHost
  {
    let database: StoreDatabase
    do {
      database = try StoreDatabase.replace(at: url, now: environment.now()).database
    } catch {
      throw .storage(String(describing: error))
    }
    return try await begin(
      store: Store(root: root, discard: environment.discard), database: database, environment: environment,
      readingStateLost: true)
  }

  /// Watching starts before the rebuild, and changes wait in order until it is done: a change made while
  /// the rebuild was reading is applied after the rebuild has written, never overwritten by it.
  static func begin(
    store: Store, database: StoreDatabase, environment: HostEnvironment, readingStateLost: Bool,
    rebuild: @escaping @Sendable (Store, StoreDatabase) async throws -> [FileProblem] = { store, database in
      try database.sync(from: store)
    }
  ) async throws(HostStartError) -> LocalHost {
    store.clearHeldUploads()
    let host = LocalHost(
      store: store, database: database, environment: environment, readingStateLost: readingStateLost)
    let changes = store.changes()
    let coverFolders = store.foldersForCoverBackfill()
    let work = Task {
      await host.rebuild(using: rebuild)
      for await batch in changes { await host.follow(batch) }
    }
    await host.hub.hold(work)
    let ticks = environment.ticks()
    await host.hub.hold(Task { for await _ in ticks { await host.followLine.look() } })
    await host.discardSetAside()
    await host.library.queue.resume()
    if let coverFolders {
      await host.hub.hold(Task { await host.library.context.backfillCovers(in: coverFolders) })
    }
    return host
  }

  /// Stops watching the folder and stops background work. Subscriptions stay open but receive nothing more.
  public func close() async {
    await library.queue.close()
    await library.picker.close()
    await library.chat.close()
    await discardSetAside()
    await hub.stop()
  }

  public func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
    try await command.run(on: self)
  }

  public func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> {
    let (feed, continuation) = AsyncStream.makeStream(of: Feed<S.Value>.self, bufferingPolicy: .bufferingNewest(1))
    let hub = hub
    let registration = Task {
      await hub.attach(subscription, handler: self, continuation: continuation)
    }
    continuation.onTermination = { _ in
      Task { await hub.detach(subscription, token: await registration.value) }
    }
    return feed
  }

  public func upload(_ file: LocalFile) async throws(HostError) -> Upload {
    let upload = Upload(id: environment.newID())
    await hub.keep(file.url, as: upload.id)
    return upload
  }

  public func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload {
    let upload = Upload(id: environment.newID())
    let file = try attempt { try store.holdUpload(bytes, named: name, id: upload.id) }
    await hub.keep(file, as: upload.id)
    return upload
  }

  public func localFile(_ place: LocalPlace) async -> LocalFile? {
    let url: URL?
    switch place {
    case .dataFolder: url = store.root
    case .media(let item): url = try? store.mediaFile(of: item)
    case .item(let item): url = try? store.itemFolder(item)
    }
    return url.map(LocalFile.init)
  }

  public func health() async -> Health {
    await hub.current()
  }

  public func dataLocation() async -> HostPath {
    HostPath(store.root)
  }

  public func relaySettings() async throws(HostError) -> RelaySettings {
    let fallback = (try? store.settings())?.customRelayURL
    return await relayCoordinator.currentSettings(fallbackURL: fallback)
  }

  public func setRelaySettings(_ command: SetRelaySettings) async throws(HostError) -> RelaySettings {
    let fallback = (try? store.settings())?.customRelayURL
    let updated = try await relayCoordinator.apply(command, fallbackURL: fallback)
    let store = self.store
    _ = try attempt {
      try store.changeSettings { $0.customRelayURL = updated.url }
    }
    return updated.settings
  }

  private func rebuild(using rebuild: @Sendable (Store, StoreDatabase) async throws -> [FileProblem]) async {
    do {
      await hub.rebuilt(problems: try await rebuild(store, database))
    } catch {
      await hub.failed(String(describing: error))
    }
    await hub.refresh([.everything])
  }

  /// Brings the database up to date with changed files, then tells the subscriptions they affect.
  func follow(_ changes: Set<ContentChange>) async {
    await Follower(store: store, database: database, hub: hub, storageCache: storageCache).follow(changes)
  }
}
