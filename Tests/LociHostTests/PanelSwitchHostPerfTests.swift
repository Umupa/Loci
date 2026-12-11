import Foundation
import LociMedia
import LociModel
import LociStore
import Synchronization
import Testing
import os

@testable import LociHost

@Suite(.timeLimit(.minutes(2)))
struct PanelSwitchHostPerfTests {
  private static let log = Logger(subsystem: "com.loci.tests", category: "perf")

  @Test func seeProjectRefreshesOnlyProjectBarWithoutCascadingOrFSEventsStorm() async throws {
    try await withHost(agent: FakeAgent(provider: .codex)) { host, place, world in
      let projectA = world.nextID()
      let projectB = world.nextID()
      let earlier = Timestamp(millisecondsSince1970: world.now.millisecondsSince1970 - 60_000)
      try place.store.saveProject(Project(id: projectA, name: "Alpha", seen: earlier, createdAt: earlier))
      try place.store.saveProject(Project(id: projectB, name: "Beta", seen: earlier, createdAt: earlier))
      try place.store.home(.project(projectA)).changePanelState { $0.refreshed["p"] = world.now }
      await host.follow([.projects])

      let barUpdates = Mutex(0)
      let chatColumnUpdates = Mutex(0)
      let projectAColumnUpdates = Mutex(0)
      let projectBColumnUpdates = Mutex(0)
      let nextUpUpdates = Mutex(0)
      let conversationUpdates = Mutex(0)
      let healthUpdates = Mutex(0)

      let tasks = [
        Task { for await _ in host.subscribe(WatchProjects()) { barUpdates.withLock { $0 += 1 } } },
        Task { for await _ in host.subscribe(WatchPanelColumn(of: .chat)) { chatColumnUpdates.withLock { $0 += 1 } } },
        Task {
          for await _ in host.subscribe(WatchPanelColumn(of: .project(projectA))) {
            projectAColumnUpdates.withLock { $0 += 1 }
          }
        },
        Task {
          for await _ in host.subscribe(WatchPanelColumn(of: .project(projectB))) {
            projectBColumnUpdates.withLock { $0 += 1 }
          }
        },
        Task { for await _ in host.subscribe(WatchNextUps(of: .chat)) { nextUpUpdates.withLock { $0 += 1 } } },
        Task {
          for await _ in host.subscribe(OneConversation(.project(projectA))) {
            conversationUpdates.withLock { $0 += 1 }
          }
        },
        Task { for await _ in host.subscribe(HealthReport()) { healthUpdates.withLock { $0 += 1 } } },
      ]
      defer { for task in tasks { task.cancel() } }

      try await Self.waitUntil(timeout: .seconds(15)) {
        barUpdates.withLock { $0 >= 1 }
          && chatColumnUpdates.withLock { $0 >= 1 }
          && projectAColumnUpdates.withLock { $0 >= 1 }
          && projectBColumnUpdates.withLock { $0 >= 1 }
          && nextUpUpdates.withLock { $0 >= 1 }
          && conversationUpdates.withLock { $0 >= 1 }
          && healthUpdates.withLock { $0 >= 1 }
      }
      try await Task.sleep(for: .milliseconds(150))

      let beforeBar = barUpdates.withLock { $0 }
      let beforeChat = chatColumnUpdates.withLock { $0 }
      let beforeA = projectAColumnUpdates.withLock { $0 }
      let beforeB = projectBColumnUpdates.withLock { $0 }
      let beforeNextUps = nextUpUpdates.withLock { $0 }
      let beforeConv = conversationUpdates.withLock { $0 }
      let beforeHealth = healthUpdates.withLock { $0 }
      #expect(beforeHealth >= 1)

      world.advance(minutes: 1)
      _ = try await host.run(SeeProject(projectA))

      try await Self.waitUntil(timeout: .seconds(10)) { barUpdates.withLock { $0 > beforeBar } }
      try await Task.sleep(for: .milliseconds(250))

      #expect(barUpdates.withLock { $0 } == beforeBar + 1)
      #expect(chatColumnUpdates.withLock { $0 } == beforeChat)
      #expect(projectAColumnUpdates.withLock { $0 } == beforeA)
      #expect(projectBColumnUpdates.withLock { $0 } == beforeB)
      #expect(nextUpUpdates.withLock { $0 } == beforeNextUps)
      #expect(conversationUpdates.withLock { $0 } == beforeConv)
      #expect(healthUpdates.withLock { $0 } == beforeHealth)
      #expect(try place.store.project(projectA).seen == world.now)
    }
  }

  @Test func hubRetainsWarmWatchersWithoutRecomputingAndInvalidatesLazilyWhenIdle() async throws {
    try await withHost(agent: FakeAgent(provider: .codex)) { host, place, world in
      let projectA = world.nextID()
      let counter = CallCounter()
      let subscription = CountingPanelSubscription(home: .project(projectA), calls: counter)
      let hub = Hub(health: Health(database: .ready, readingStateLost: false, fileProblems: []))

      let first = await Self.once(subscription, on: hub, handler: host)
      #expect(first == .value(1))
      #expect(counter.value == 1)

      await hub.refresh([.projectSeen(projectA)])
      #expect(counter.value == 1)

      let warmHit = await Self.once(subscription, on: hub, handler: host)
      #expect(warmHit == .value(1))
      #expect(counter.value == 1)

      await hub.refresh([.panels(.project(projectA))])
      #expect(counter.value == 1)

      let afterDirty = await Self.once(subscription, on: hub, handler: host)
      #expect(afterDirty == .value(2))
      #expect(counter.value == 2)
      await hub.stop()

      try place.store.saveProject(Project(id: projectA, name: "A", createdAt: world.now))
      let panelV1 = Panel(name: "desk", title: "Desk v1", follow: "Track", body: .rows([.sentence("One")]))
      try place.store.home(.project(projectA)).savePanel(panelV1)

      var columnV1: PanelColumn?
      for await feed in host.subscribe(WatchPanelColumn(of: .project(projectA))) {
        if case .value(let column) = feed {
          columnV1 = column
          break
        }
      }
      var columnWarm: PanelColumn?
      for await feed in host.subscribe(WatchPanelColumn(of: .project(projectA))) {
        if case .value(let column) = feed {
          columnWarm = column
          break
        }
      }
      #expect(columnWarm == columnV1)

      let panelV2 = Panel(name: "desk", title: "Desk v2", follow: "Track", body: .rows([.sentence("Two")]))
      _ = try await host.run(SavePanel(panelV2, in: .project(projectA)))

      var columnV2: PanelColumn?
      for await feed in host.subscribe(WatchPanelColumn(of: .project(projectA))) {
        if case .value(let column) = feed {
          columnV2 = column
          break
        }
      }
      let titles = (columnV2?.slots ?? []).compactMap { slot -> String? in
        if case .panel(let panel) = slot { panel.title } else { nil }
      }
      #expect(titles == ["Desk v2"])
    }
  }

  @Test func hubDoesNotRetainUnavailableWhenLastSubscriberDetachesDuringRefresh() async throws {
    try await withHost(agent: FakeAgent(provider: .codex)) { host, _, _ in
      let controller = GatedFailingController()
      let subscription = GatedFailingSubscription(controller: controller)
      let hub = Hub(health: Health(database: .ready, readingStateLost: false, fileProblems: []))

      let (stream1, continuation1) = AsyncStream.makeStream(of: Feed<String>.self, bufferingPolicy: .bufferingNewest(1))
      let token1 = await hub.attach(subscription, handler: host, continuation: continuation1)
      var iterator1 = stream1.makeAsyncIterator()
      #expect(await iterator1.next() == .value("ok-1"))

      let refreshTask = Task { await hub.refresh([.panels(.chat)]) }
      await controller.waitForBlockedCall()
      await hub.detach(subscription, token: token1)
      await controller.releaseBlockedCallWithFailure()
      await refreshTask.value

      let recovered = await Self.once(subscription, on: hub, handler: host)
      #expect(recovered == .value("recovered-3"))
      #expect(await controller.callCount == 3)
      await hub.stop()
    }
  }

  @Test func readingBundledPiRuntimePerformsZeroDiskWrites() async throws {
    let place = Place()
    defer { place.remove() }
    let supportRoot = place.root.appending(path: "support", directoryHint: .isDirectory)
    let keys = MemoryModelKeys()
    var provider = ModelProvider(custom: EntityID(), api: .openAI)
    provider.address = ModelAddress("https://models.example.test/v1")
    provider.models = [ProviderModel(id: "gpt-fast", checked: true)]
    keys.setKey("secret-key", account: provider.keyAccount)
    try place.store.saveModelSettings(ModelSettings(providers: [provider]))
    try place.store.changeSettings { $0.defaultRuntimes[.main] = Runtime(provider: .bundledPi) }

    let disconnected = MediaEnvironment.disconnected
    let media = MediaEnvironment(
      support: supportRoot, runner: disconnected.runner, network: disconnected.network,
      transcriber: disconnected.transcriber, searchPaths: [], readerLanguage: "en")
    let environment = HostEnvironment(
      newID: { EntityID() }, now: { TestWorld.instant }, defaultRuntime: Runtime(provider: .codex),
      discard: .permanently, agents: { _ in nil }, media: media, modelKeys: keys,
      bundledPi: BundledPiEnvironment(variables: [:]))
    let host = try await LocalHost.start(root: place.root, database: place.database, environment: environment)
    do {
      let runtime = try await host.runtime(of: .main)
      let inUse = try await host.runtimeInUse(of: .main)
      let defaults = try await host.runtimeDefaults()

      let expectedModel = ModelChoice(provider: provider.id, model: "gpt-fast").runtimeModel
      #expect(runtime == Runtime(provider: .bundledPi, model: expectedModel))
      #expect(inUse.runtime == Runtime(provider: .bundledPi, model: expectedModel))
      #expect(defaults.kinds.first(where: { $0.kind == .main })?.runtime.model == expectedModel)
      #expect(!FileManager.default.fileExists(atPath: supportRoot.appending(path: "pi").path(percentEncoded: false)))
    } catch {
      await host.close()
      throw error
    }
    await host.close()
  }

  @Test func hostPanelSwitchingWorkloadProjectsReadingsAndLogsTimings() async throws {
    try await withHost(agent: FakeAgent(provider: .codex)) { host, place, world in
      let projects = try await Self.seedWorkload(host: host, place: place, world: world)
      let firstProject = try #require(projects.first)
      let sourceKey = SourceKey(.project(firstProject), "mkt-0")
      let sparkField = try #require(SourceField("mkt-0.rec.spark"))
      let lineField = try #require(SourceField("mkt-0.rec.series"))
      let candleField = try #require(SourceField("mkt-0.rec.candles"))
      let unusedField = try #require(SourceField("mkt-0.rec.unused"))

      let chatColumnUs = try await Self.measureMicroseconds(iterations: 10) {
        _ = try await host.panelColumn(of: .chat)
      }
      let projectColumn = try await host.panelColumn(of: .project(firstProject))
      #expect(projectColumn.readings.value(lineField, of: .project(firstProject)) == nil)
      #expect(projectColumn.readings.value(unusedField, of: .project(firstProject)) == nil)
      #expect(projectColumn.readings.snapshots[sourceKey]?.state == nil)
      if case .points(let spark)? = projectColumn.readings.value(sparkField, of: .project(firstProject)) {
        #expect(spark.count <= 60)
      } else {
        Issue.record("Expected projected sparkline points")
      }
      if case .candles(let candles)? = projectColumn.readings.value(candleField, of: .project(firstProject)) {
        #expect(candles.count == SourceHistory.mostCandles)
      } else {
        Issue.record("Expected projected candles")
      }
      let projectColumnUs = try await Self.measureMicroseconds(iterations: 10) {
        _ = try await host.panelColumn(of: .project(firstProject))
      }
      let projectBarUs = try await Self.measureMicroseconds(iterations: 10) {
        _ = try await host.projectBar()
      }
      let nextUpsUs = try await Self.measureMicroseconds(iterations: 10) {
        let cards = try await host.nextUps(of: .chat)
        #expect(cards.count == 4)
      }

      let watchers =
        projects.prefix(3).map { id in
          Task {
            for await _ in host.subscribe(WatchPanelColumn(of: .project(id))) {}
          }
        } + [
          Task {
            for await _ in host.subscribe(WatchPanelColumn(of: .chat)) {}
          },
          Task {
            for await _ in host.subscribe(WatchProjects()) {}
          },
          Task {
            for await _ in host.subscribe(WatchNextUps(of: .chat)) {}
          },
          Task {
            for await _ in host.subscribe(OneConversation(.project(firstProject))) {}
          },
        ]
      try? await Task.sleep(for: .milliseconds(50))

      var seeProjectSamples: [Double] = []
      for (index, id) in projects.enumerated() {
        world.advance(minutes: 1)
        let session = try host.database.latestSession(of: .conversation(.project(id)))
        if let session {
          try host.database.append(
            [Message(id: world.nextID(), at: world.now, body: .reply("update \(index)"))], to: session.id)
        }
        world.advance(minutes: 1)
        let start = ContinuousClock.now
        _ = try await host.run(SeeProject(id))
        let elapsed = ContinuousClock.now - start
        seeProjectSamples.append(Self.microseconds(elapsed))
      }
      for task in watchers { task.cancel() }
      try? await Task.sleep(for: .milliseconds(30))

      let reattachColumnUs = await Self.measureMicroseconds(iterations: 10) {
        for await _ in host.subscribe(WatchPanelColumn(of: .project(projects[4]))) { break }
      }
      let reattachHistoryUs = await Self.measureMicroseconds(iterations: 10) {
        for await feed in host.subscribe(WatchSourceHistory(sourceKey, field: lineField, range: .month)) {
          if case .value(.points(let pts)?) = feed { #expect(!pts.isEmpty) }
          break
        }
      }

      let seeProjectUs = Self.median(seeProjectSamples)
      let summary =
        "PERF_AFTER "
        + "chatColumn=\(Self.fmt(chatColumnUs))us "
        + "projectColumn=\(Self.fmt(projectColumnUs))us "
        + "projectBar=\(Self.fmt(projectBarUs))us "
        + "nextUps=\(Self.fmt(nextUpsUs))us "
        + "seeProject=\(Self.fmt(seeProjectUs))us "
        + "reattachColumn=\(Self.fmt(reattachColumnUs))us "
        + "reattachHistory=\(Self.fmt(reattachHistoryUs))us"
      Self.log.notice("\(summary, privacy: .public)")
    }
  }

  private static func once<S: Subscription>(
    _ subscription: S, on hub: Hub, handler: any CommandHandler
  ) async -> Feed<S.Value>? {
    let (stream, continuation) = AsyncStream.makeStream(of: Feed<S.Value>.self, bufferingPolicy: .bufferingNewest(1))
    let token = await hub.attach(subscription, handler: handler, continuation: continuation)
    var iterator = stream.makeAsyncIterator()
    let value = await iterator.next()
    await hub.detach(subscription, token: token)
    return value
  }

  private static func waitUntil(
    timeout: Duration = .seconds(3), _ condition: @Sendable () -> Bool
  ) async throws {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
      if ContinuousClock.now >= deadline { break }
      try await Task.sleep(for: .milliseconds(10))
    }
  }

  static func seedWorkload(host: LocalHost, place: Place, world: TestWorld) async throws -> [Project.ID] {
    var projects: [Project.ID] = []
    let baseMs = world.now.millisecondsSince1970
    let points = (0..<200).map { i in
      SourcePoint(
        at: Timestamp(millisecondsSince1970: baseMs - Int64(200 - i) * 3_600_000), value: 100 + Double(i % 40))
    }
    let candles = (0..<90).map { i in
      SourceCandle(
        at: Timestamp(millisecondsSince1970: baseMs - Int64(90 - i) * 86_400_000),
        open: 100, high: 110, low: 95, close: 105)
    }

    for p in 0..<8 {
      let id = world.nextID()
      let pinned = p < 2 ? ["panel-0"] : []
      let project = Project(
        id: id, name: "Project \(p)", icon: "chart.pie", pinned: pinned,
        seen: Timestamp(millisecondsSince1970: baseMs - 600_000), createdAt: world.now)
      try place.store.saveProject(project)
      projects.append(id)

      let session = SessionRecord(
        id: world.nextID(), owner: .conversation(.project(id)), runtime: Runtime(provider: .codex),
        instructions: "", startedAt: world.now)
      try host.database.start(session)
      let messages = (0..<60).map { m in
        Message(
          id: world.nextID(),
          at: Timestamp(millisecondsSince1970: baseMs - Int64(60 - m) * 1000),
          body: m.isMultiple(of: 2) ? .prompt(Prompt(text: "Question \(m)", purpose: .chat)) : .reply("Answer \(m)"))
      }
      try host.database.append(messages, to: session.id)

      for k in 0..<6 {
        let sourceName = "mkt-\(k)"
        let panel = try Self.makePanel(name: "panel-\(k)", source: sourceName)
        try place.store.home(.project(id)).savePanel(panel)
        try host.database.recordFetch(
          SourceKey(.project(id), sourceName),
          records: [
            "rec": [
              "price": .number(123.45),
              "change": .number(0.025),
              "spark": .points(points),
              "series": .points(points),
              "candles": .candles(candles),
              "unused": .points(points),
            ],
            "extra": ["noise": .points(points)],
          ],
          state: .object(["cursor": .string("opaque-state-\(p)-\(k)")]),
          at: world.now)
      }
      try place.store.home(.project(id)).changePanelState { state in
        state.order = (0..<6).map { .panel("panel-\($0)") }
        state.refreshed["panel-0"] = Timestamp(millisecondsSince1970: baseMs - 1_000_000)
      }
    }

    for k in 0..<6 {
      let sourceName = "chat-\(k)"
      let panel = try Self.makePanel(name: "chat-panel-\(k)", source: sourceName)
      try place.store.home(.chat).savePanel(panel)
      try host.database.recordFetch(
        SourceKey(.chat, sourceName),
        records: [
          "rec": [
            "price": .number(456.78),
            "change": .number(-0.012),
            "spark": .points(points),
            "series": .points(points),
            "candles": .candles(candles),
          ]
        ],
        state: .object(["cursor": .string("chat-\(k)")]),
        at: world.now)
    }

    for i in 0..<10 {
      let item = try await host.run(
        AddTextItem(
          fileName: "article-\(i).md", text: String(repeating: "Paragraph about systems performance.\n\n", count: 80)))
      let quote = try TextQuote("Paragraph about systems performance.")
      try host.database.save(
        ReadingState(position: .item(item.id, .quote(quote)), finished: false, updatedAt: world.now),
        for: .item(item.id))
    }

    for n in 0..<200 {
      let home: Home = n.isMultiple(of: 2) ? .chat : .project(projects[n % projects.count])
      let state: NextUp.Place = n < 4 ? .new : (n.isMultiple(of: 3) ? .started : .declined)
      try host.database.saveNextUp(
        NextUp(
          id: world.nextID(), home: home, key: "k-\(n)", kind: .ask(question: "Question \(n)?"),
          what: "Event \(n) happened", place: state, shownAt: world.now))
    }
    return projects
  }

  private static func makePanel(name: String, source: String) throws -> Panel {
    let price = try #require(SourceField("\(source).rec.price"))
    let change = try #require(SourceField("\(source).rec.change"))
    let spark = try #require(SourceField("\(source).rec.spark"))
    let series = try #require(SourceField("\(source).rec.series"))
    let candles = try #require(SourceField("\(source).rec.candles"))
    return Panel(
      name: name, title: "Panel \(name)", sources: ["example.com"], follow: "Track market",
      body: .rows([
        .sentence("Summary for **\(name)**."),
        .quotes([PanelQuote(name: "ETF", code: "513870", price: .field(price), change: .field(change), spark: spark)]),
        .line(
          PanelLineChart(
            value: .field(price), change: .field(change), ranges: [.day: series, .month: series, .year: series])),
        .candles(PanelCandles(series: candles)),
      ]))
  }

  private static func measureMicroseconds(iterations: Int, _ body: () async throws -> Void) async rethrows -> Double {
    try await body()
    var samples: [Double] = []
    samples.reserveCapacity(iterations)
    for _ in 0..<iterations {
      let start = ContinuousClock.now
      try await body()
      samples.append(microseconds(ContinuousClock.now - start))
    }
    return median(samples)
  }

  private static func microseconds(_ duration: Duration) -> Double {
    let (s, a) = duration.components
    return Double(s) * 1_000_000 + Double(a) / 1e12
  }

  private static func median(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    guard !sorted.isEmpty else { return 0 }
    return sorted[sorted.count / 2]
  }

  private static func fmt(_ value: Double) -> String {
    String(format: "%.1f", value)
  }
}

private final class CallCounter: Sendable {
  private let count = Mutex(0)

  var value: Int { count.withLock { $0 } }

  func next() -> Int {
    count.withLock {
      $0 += 1
      return $0
    }
  }
}

private struct CountingPanelSubscription: Subscription {
  static let name = "test.countingPanels"
  let home: Home
  let calls: CallCounter

  static func == (lhs: Self, rhs: Self) -> Bool { lhs.home == rhs.home }
  func hash(into hasher: inout Hasher) { hasher.combine(home) }

  init(home: Home, calls: CallCounter) {
    self.home = home
    self.calls = calls
  }

  private enum CodingKeys: String, CodingKey { case home }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    home = try container.decode(Home.self, forKey: .home)
    calls = CallCounter()
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(home, forKey: .home)
  }

  func value(from handler: any CommandHandler) async throws(HostError) -> Int {
    calls.next()
  }

  func isAffected(by changes: Set<ContentChange>) -> Bool {
    WatchPanelColumn(of: home).isAffected(by: changes)
  }
}

private actor GatedFailingController {
  private(set) var callCount = 0
  private var blocked = false
  private var blockedWaiter: CheckedContinuation<Void, Never>?
  private var releaseWaiter: CheckedContinuation<Void, Never>?

  func nextValue() async throws(HostError) -> String {
    callCount += 1
    switch callCount {
    case 1:
      return "ok-1"
    case 2:
      blocked = true
      blockedWaiter?.resume()
      blockedWaiter = nil
      await withCheckedContinuation { releaseWaiter = $0 }
      throw .storage("transient refresh failure")
    default:
      return "recovered-\(callCount)"
    }
  }

  func waitForBlockedCall() async {
    if blocked { return }
    await withCheckedContinuation { blockedWaiter = $0 }
  }

  func releaseBlockedCallWithFailure() {
    releaseWaiter?.resume()
    releaseWaiter = nil
  }
}

private struct GatedFailingSubscription: Subscription {
  static let name = "test.gatedFailing"
  let id: String
  let controller: GatedFailingController

  static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
  func hash(into hasher: inout Hasher) { hasher.combine(id) }

  init(id: String = "one", controller: GatedFailingController) {
    self.id = id
    self.controller = controller
  }

  private enum CodingKeys: String, CodingKey { case id }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    controller = GatedFailingController()
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
  }

  func value(from handler: any CommandHandler) async throws(HostError) -> String {
    try await controller.nextValue()
  }

  func isAffected(by changes: Set<ContentChange>) -> Bool {
    changes.contains(.panels(.chat)) || changes.contains(.everything)
  }
}
