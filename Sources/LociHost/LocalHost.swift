import Foundation
import LociMedia
import LociModel
import LociStore

/// The host in this process, over the Loci folder and its database.
///
/// Commands run concurrently: the store and the database are values, and the database serializes its
/// own writes. The hub tracks subscriptions and the cover reader remembers where each item lives.
public final class LocalHost: LociModel.Host, CommandHandler {
  let store: Store
  let database: StoreDatabase
  let coverReader: CoverReader
  let environment: HostEnvironment
  let hub: Hub
  let loci: LociAgent
  let panels: PanelKeeper
  let worker: Worker
  let connectorKeeper: ConnectorKeeper
  let scheduler: Scheduler
  let courses: CourseKeeper
  let deletions = Gate(limit: 1)
  let library: LibraryRuntime
  let agents: HostAgents
  let agentModels: AgentModelCatalog
  let sources: SourceService
  /// Keeps what each fetch of a data source got.
  let sourceKeeper: SourceKeeper
  let sourceLine: SourceLine
  /// The follows, and what reading them found.
  let follows: FollowKeeper
  let watchTriage: WatchTriage
  let nextUpExpiry: NextUpExpiry
  /// Previews of the links Loci's replies show as cards.
  let links: LinkPreviewReader
  /// The CLIs' session files, read for the usage page.
  let sessionFiles: SessionFileReader
  let readingProgress = ReadingProgressCache()

  private init(
    store: Store, database: StoreDatabase, environment: HostEnvironment, prompts: Prompts, readingStateLost: Bool,
    refreshed: (any SourceRefreshed)?
  ) {
    self.store = store
    self.database = database
    coverReader = CoverReader(store)
    self.environment = environment
    let hub = Hub(health: Health(database: .rebuilding, readingStateLost: readingStateLost, fileProblems: []))
    self.hub = hub
    let follower = Follower(store: store, database: database, hub: hub)
    let library = LibraryRuntime(store: store, database: database, environment: environment, follower: follower)
    self.library = library
    let agents = HostAgents(store: store, environment: environment, library: library.context)
    self.agents = agents
    agentModels = AgentModelCatalog(
      database: database, list: environment.models,
      version: { provider in
        await environment.detectAgents(false).lazy.compactMap { installation -> String? in
          guard case .installed(let found) = installation, found.provider == provider else { return nil }
          return found.version
        }.first
      },
      now: environment.now, changed: { await follower.follow([.agentModels]) })
    let context = AgentContext(
      store: store, database: database, environment: environment, follower: follower, prompts: prompts, agents: agents,
      feelings: FeelingsKeeper(store: store, environment: environment, follower: follower), life: HomeLife())
    nextUpExpiry = NextUpExpiry(context: context)
    let loci = LociAgent(context: context)
    self.loci = loci
    courses = CourseKeeper(context: context, loci: loci)
    let worker = Worker(
      context: context, talking: { await loci.isWorking },
      tell: { text, conversation in await loci.tell(text, in: conversation) },
      say: { text, conversation, id, closing throws(HostError) in
        try await loci.say(text, in: conversation, as: id, closing: closing)
      })
    self.worker = worker
    let scheduler = Scheduler(context: context)
    self.scheduler = scheduler
    let panels = PanelKeeper(context: context, worker: worker, scheduler: scheduler)
    self.panels = panels
    let models = library.context.models
    let watchTriage = WatchTriage(context: context, panels: panels, worker: worker) { prompt in
      try await models.answer(prompt, for: .watch)
    }
    self.watchTriage = watchTriage
    let connectorKeeper = ConnectorKeeper(database: database, environment: environment, follower: follower)
    self.connectorKeeper = connectorKeeper
    let sources = SourceService(context: library.context)
    self.sources = sources
    let keeper = SourceKeeper(
      context: context, connectors: connectorKeeper,
      refreshed: refreshed, watch: watchTriage)
    sourceKeeper = keeper
    let libraryContext = library.context
    let follows = FollowKeeper(
      store: store, database: database, reader: environment.media.follows, now: environment.now,
      newID: environment.newID, ytDlp: { try? await libraryContext.ytDlp(needing: [], anonymous: true) },
      notify: { await follower.follow($0) })
    self.follows = follows
    sourceLine = SourceLine(keeper: keeper, follows: follows)
    links = LinkPreviewReader(network: environment.media.network)
    sessionFiles = SessionFileReader(folders: environment.sessionFiles, timeZone: environment.timeZone)
  }

  /// Opens the database and starts serving from it at once, while the mirrors are rebuilt from the files
  /// in the background. A database that cannot be used is reported, not repaired.
  public static func start(root: URL, database url: URL, environment: HostEnvironment)
    async throws(HostStartError) -> LocalHost
  {
    try await start(root: root, database: url, environment: environment, refreshed: nil)
  }

  /// As `start`, with `refreshed` observing each accepted source fetch.
  static func start(root: URL, database url: URL, environment: HostEnvironment, refreshed: (any SourceRefreshed)?)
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
      readingStateLost: false, refreshed: refreshed)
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

  /// Gives Loci its folder before anything else, so the first turn finds its soul. Watching starts before
  /// the rebuild, and changes wait in order until it is done: a change made while the rebuild was reading is
  /// applied after the rebuild has written, never overwritten by it.
  static func begin(
    store: Store, database: StoreDatabase, environment: HostEnvironment, readingStateLost: Bool,
    refreshed: (any SourceRefreshed)? = nil,
    rebuild: @escaping @Sendable (Store, StoreDatabase) async throws -> [FileProblem] = { store, database in
      try database.rebuild(from: store)
    }
  ) async throws(HostStartError) -> LocalHost {
    let prompts: Prompts
    do {
      prompts = try Prompts.bundled()
      try store.prepareAgent(soul: prompts.soul, replacing: prompts.previousSoul)
      store.clearHeldUploads()
      try store.migrateWatch(in: database)
    } catch {
      throw .storage(String(describing: error))
    }
    let host = LocalHost(
      store: store, database: database, environment: environment, prompts: prompts, readingStateLost: readingStateLost,
      refreshed: refreshed)
    let changes = store.changes()
    let coverFolders = store.foldersForCoverBackfill()
    let work = Task {
      await host.rebuild(using: rebuild)
      for await batch in changes { await host.follow(batch) }
    }
    try? database.recoverRunning()
    host.agents.settleUpgradedRuntimes()
    await host.recoverNextUps()
    await host.nextUpExpiry.look()
    for home in [Home.chat] + store.projects().map({ .project($0.id) }) {
      try? store.home(home).setMemoryWritable(false)
    }
    let ticks = environment.ticks()
    let reviews = Task {
      let started = Day(containing: environment.now(), in: environment.timeZone)
      var lastPurge: Day? = await host.sources.purge() ? started : nil
      for await _ in ticks {
        let today = Day(containing: environment.now(), in: environment.timeZone)
        if lastPurge != today, !(await host.loci.isWorking), await host.worker.status == nil,
          !(await host.library.queue.isWorking), await host.sources.purge(whenIdle: true)
        {
          lastPurge = today
        }
        await host.nextUpExpiry.look()
        await host.watchTriage.look()
        await host.scheduler.look()
        await host.worker.consider()
      }
    }
    await host.hub.hold(work)
    await host.hub.hold(reviews)
    await host.hub.hold(Task { await host.connectorKeeper.watchSites() })
    let fetchTicks = environment.ticks()
    await host.hub.hold(Task { for await _ in fetchTicks { await host.sourceLine.look() } })
    if let tool = environment.tool {
      try? store.home(.chat).writeSkill(named: "loci", ToolGuide.skill)
      await host.hub.hold(Task { await ToolGateway.serve(host, at: tool.socket) })
    }
    await host.discardSetAside()
    await host.discardSetAsideProjects()
    await host.courses.recoverWork()
    await host.library.queue.resume()
    if let coverFolders {
      await host.hub.hold(Task { await host.library.context.backfillCovers(in: coverFolders) })
    }
    await host.provisionPiIfSelected(retry: false)
    await host.hub.hold(Task { await host.warmAgentModels() })
    return host
  }

  /// Stops watching the folder and stops Loci. Subscriptions stay open but receive nothing more.
  public func close() async {
    await library.queue.close()
    await library.picker.close()
    await courses.close()
    await discardSetAside()
    await discardSetAsideProjects()
    await watchTriage.close()
    await worker.close()
    await connectorKeeper.close()
    await loci.close()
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
    case .agentFolder: url = store.agentFolder
    case .media(let item): url = try? store.mediaFile(of: item)
    case .item(let item): url = try? store.itemFolder(item)
    }
    return url.map(LocalFile.init)
  }

  public func health() async -> Health {
    await hub.current()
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
    await Follower(store: store, database: database, hub: hub).follow(changes)
  }
}
