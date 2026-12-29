import Foundation
import LociMedia
import LociModel
import LociStore

/// Keeps the follows and what reading them found. The fetching line asks it which follows are due and has it
/// look at each: a look reads only the newest episodes with GETs, and writes only when there is something new
/// or the reason it failed changed. Past episodes are listed when the person opens a follow page. Nothing here
/// takes an episode into the library, wakes the companion or notifies.
actor FollowKeeper {
  let store: Store
  let database: StoreDatabase
  let reader: any FollowReading
  let now: @Sendable () -> Timestamp
  let newID: @Sendable () -> EntityID
  let ytDlp: @Sendable () async -> YtDlp?
  let notify: @Sendable (Set<ContentChange>) async -> Void
  /// How often each follow is looked at.
  static let every: Int64 = 3_600_000

  init(
    store: Store, database: StoreDatabase, reader: any FollowReading, now: @escaping @Sendable () -> Timestamp,
    newID: @escaping @Sendable () -> EntityID, ytDlp: @escaping @Sendable () async -> YtDlp?,
    notify: @escaping @Sendable (Set<ContentChange>) async -> Void
  ) {
    self.store = store
    self.database = database
    self.reader = reader
    self.now = now
    self.newID = newID
    self.ytDlp = ytDlp
    self.notify = notify
  }

  /// The follows not looked at in the last hour, with when each last was; never looked at first.
  nonisolated func due(at now: Timestamp) -> [(follow: Follow, tried: Timestamp?)] {
    let states = (try? database.followStates()) ?? [:]
    return store.follows().compactMap { follow in
      let tried = states[follow.id]?.tried
      guard let tried, now.millisecondsSince1970 - tried.millisecondsSince1970 < Self.every else {
        return (follow, tried)
      }
      return nil
    }
  }

  /// Reads the follow's newest episodes using conditional HTTP validators and keeps any new ones, or why they
  /// could not be read.
  func look(_ follow: Follow) async {
    let saved = store.followValidator(for: follow.id)
    let cache = FollowCache(etag: saved.etag, lastModified: saved.lastModified)
    let outcome: Result<FollowLatest, FollowFailure>
    do throws(FollowFailure) {
      outcome = .success(try await reader.latest(follow.source, ifUnchanged: cache))
    } catch {
      outcome = .failure(error)
    }
    guard let current = store.follows().first(where: { $0.id == follow.id }) else { return }
    switch outcome {
    case .success(.unchanged):
      let time = now()
      let changed =
        (try? database.changeFollowState(current.id) { state in
          state.tried = time
          state.problem = nil
        }) ?? false
      if changed { await notify([.follows]) }
    case .success(.episodes(let episodes, let nextCache)):
      store.saveFollowValidator(
        FollowValidator(etag: nextCache.etag, lastModified: nextCache.lastModified), for: current.id)
      if await keep(.success(episodes), of: current, fresh: true, listed: false) { await notify([.follows]) }
    case .failure(let failure):
      if await keep(.failure(failure), of: current, fresh: true, listed: false) { await notify([.follows]) }
    }
  }

  /// Reads the follow's newest and past episodes; skips redundant `latest` calls for Apple/RSS when `past`
  /// already returns the full feed, and runs YouTube `past` and `latest` concurrently.
  func refresh(_ id: EntityID, again: Bool) async throws(HostError) {
    guard let follow = store.follows().first(where: { $0.id == id }) else { throw .notFound("follow \(id)") }
    let state = (try? database.followState(id)) ?? .init()
    let time = now()
    let listedLately = state.listed.map { time.millisecondsSince1970 - $0.millisecondsSince1970 < Self.every } ?? false
    let needsPast = again || state.problem != nil || !listedLately
    let needsLatest =
      again || state.tried.map { time.millisecondsSince1970 - $0.millisecondsSince1970 >= Self.every } ?? true
    var changed = false
    switch follow.source {
    case .apple, .feed, .articleFeed:
      if needsPast {
        let found = await readPast(follow)
        changed = await keep(found, of: follow, fresh: false, listed: true)
        if case .success = found {
          _ = try? database.changeFollowState(follow.id) { $0.tried = now() }
        }
      } else if needsLatest {
        changed = await readAndKeepLatest(follow)
      }
    case .youtube:
      if needsPast && needsLatest {
        let tool = await ytDlp()
        async let pastResult = readPast(follow, ytDlp: tool)
        async let latestResult = readLatest(follow)
        let (pastFound, latestFound) = await (pastResult, latestResult)
        changed = await keep(pastFound, of: follow, fresh: false, listed: true)
        changed = await applyLatest(latestFound, of: follow) || changed
      } else if needsPast {
        changed = await keep(await readPast(follow), of: follow, fresh: false, listed: true)
      } else if needsLatest {
        changed = await readAndKeepLatest(follow)
      }
    case .xiaoyuzhou:
      if needsPast {
        changed = await keep(await readPast(follow), of: follow, fresh: false, listed: true)
      }
      if needsLatest {
        changed = await readAndKeepLatest(follow) || changed
      }
    }
    if changed { await notify([.follows]) }
  }

  private func readPast(_ follow: Follow) async -> Result<[Episode], FollowFailure> {
    await readPast(follow, ytDlp: await ytDlp())
  }

  private func readPast(_ follow: Follow, ytDlp tool: YtDlp?) async -> Result<[Episode], FollowFailure> {
    do throws(FollowFailure) {
      return .success(try await reader.past(follow, ytDlp: tool))
    } catch {
      return .failure(error)
    }
  }

  private func readLatest(_ follow: Follow) async -> Result<FollowLatest, FollowFailure> {
    let saved = store.followValidator(for: follow.id)
    let cache = FollowCache(etag: saved.etag, lastModified: saved.lastModified)
    do throws(FollowFailure) {
      return .success(try await reader.latest(follow.source, ifUnchanged: cache))
    } catch {
      return .failure(error)
    }
  }

  private func readAndKeepLatest(_ follow: Follow) async -> Bool {
    await applyLatest(await readLatest(follow), of: follow)
  }

  private func applyLatest(_ outcome: Result<FollowLatest, FollowFailure>, of follow: Follow) async -> Bool {
    switch outcome {
    case .success(.unchanged):
      let time = now()
      return
        (try? database.changeFollowState(follow.id) { state in
          state.tried = time
          state.problem = nil
        }) ?? false
    case .success(.episodes(let episodes, let nextCache)):
      store.saveFollowValidator(
        FollowValidator(etag: nextCache.etag, lastModified: nextCache.lastModified), for: follow.id)
      return await keep(.success(episodes), of: follow, fresh: true, listed: false)
    case .failure(let failure):
      return await keep(.failure(failure), of: follow, fresh: true, listed: false)
    }
  }

  /// Whether what the person sees changed.
  private func keep(_ found: Result<[Episode], FollowFailure>, of follow: Follow, fresh: Bool, listed: Bool) async
    -> Bool
  {
    let time = now()
    guard store.follows().contains(where: { $0.id == follow.id }) else { return false }
    switch found {
    case .success(let episodes):
      let kept = (try? database.keepEpisodes(episodes, of: follow, at: time, fresh: fresh))?.changed ?? false
      let problem =
        (try? database.changeFollowState(follow.id) { state in
          if listed { state.listed = time } else { state.tried = time }
          state.problem = nil
        }) ?? false
      return kept || problem
    case .failure(let failure):
      return
        (try? database.changeFollowState(follow.id) { state in
          if listed { state.listed = time } else { state.tried = time }
          state.problem = failure.problem
        }) ?? false
    }
  }

  /// Who the link leads to, and the follow it already is.
  func preview(_ link: URL) async throws(HostError) -> FollowPreview {
    let preview = try await read(link)
    return preview.following(store.follows().first { $0.source.identity == preview.source.identity }?.id)
  }

  /// Follows what the link leads to; the follow it already is when it is one. What is out by now is not new.
  func start(_ link: URL) async throws(HostError) -> Follow {
    let preview = try await read(link)
    if let known = store.follows().first(where: { $0.source.identity == preview.source.identity }) { return known }
    let time = now()
    let follow = Follow(
      id: newID(), source: preview.source, name: preview.name, handle: preview.handle, picture: preview.picture,
      page: preview.page, followed: time)
    _ = try attempt { try store.changeFollows { $0.append(follow) } }
    _ = try? database.keepEpisodes(preview.episodes, of: follow, at: time, fresh: false)
    _ = try? database.changeFollowState(follow.id) { $0.tried = time }
    await notify([.follows])
    return follow
  }

  /// Stops following; the episodes kept and how reading them went are forgotten.
  func stop(_ id: EntityID) async throws(HostError) -> Follow {
    var stopped: Follow?
    _ = try attempt {
      try store.changeFollows { follows in
        stopped = follows.first { $0.id == id }
        follows.removeAll { $0.id == id }
      }
    }
    guard let stopped else { throw .notFound("follow \(id)") }
    try? database.forgetFollow(id)
    store.forgetFollowValidator(id)
    await notify([.follows])
    return stopped
  }

  /// Follows again what was stopped, as it was, and reads it at once.
  func restore(_ follow: Follow) async throws(HostError) {
    _ = try attempt {
      try store.changeFollows { follows in
        guard !follows.contains(where: { $0.id == follow.id || $0.source.identity == follow.source.identity }) else {
          return
        }
        follows.append(follow)
      }
    }
    await notify([.follows])
    await look(follow)
  }

  /// What came out until now is no longer new.
  func saw(_ id: EntityID) async throws(HostError) {
    let time = now()
    var found = false
    _ = try attempt {
      try store.changeFollows { follows in
        guard let index = follows.firstIndex(where: { $0.id == id }) else { return }
        found = true
        follows[index] = follows[index].opening(at: time)
      }
    }
    guard found else { throw .notFound("follow \(id)") }
    await notify([.follows])
  }

  /// Follows every web feed listed in `text` that is not already followed, skipping duplicates and unreadable
  /// feeds while keeping every valid one.
  func importOPML(_ text: String) async throws(HostError) -> OPMLImportReport {
    let entries = OPMLFeed.entries(in: text)
    guard !entries.isEmpty else {
      throw .invalidRequest("The OPML file contains no feed links.")
    }
    let current = store.follows()
    var knownIdentities = Set(current.map(\.source.identity))
    var existing = 0
    var pending: [OPMLFeed.Entry] = []
    for entry in entries {
      let candidate = FollowLink.feed(entry.feedURL)
      if current.contains(where: { candidate.leads(to: $0.source) }) {
        existing += 1
      } else {
        pending.append(entry)
      }
    }
    guard !pending.isEmpty else {
      return OPMLImportReport(added: [], existing: existing, failed: 0)
    }
    let previews = await previewBatch(pending)
    let time = now()
    var added: [(follow: Follow, episodes: [Episode])] = []
    var failed = 0
    for outcome in previews {
      switch outcome {
      case .failure:
        failed += 1
      case .success(let preview):
        guard knownIdentities.insert(preview.source.identity).inserted else {
          existing += 1
          continue
        }
        let follow = Follow(
          id: newID(), source: preview.source, name: preview.name, handle: preview.handle, picture: preview.picture,
          page: preview.page, followed: time)
        added.append((follow, preview.episodes))
      }
    }
    if !added.isEmpty {
      let newFollows = added.map(\.follow)
      _ = try attempt {
        try store.changeFollows { follows in
          for follow in newFollows where !follows.contains(where: { $0.source.identity == follow.source.identity }) {
            follows.append(follow)
          }
        }
      }
      for entry in added {
        _ = try? database.keepEpisodes(entry.episodes, of: entry.follow, at: time, fresh: false)
        _ = try? database.changeFollowState(entry.follow.id) { $0.tried = time }
      }
      await notify([.follows])
    }
    return OPMLImportReport(added: added.map(\.follow), existing: existing, failed: failed)
  }

  private func previewBatch(_ entries: [OPMLFeed.Entry]) async -> [Result<FollowPreview, FollowFailure>] {
    let width = min(FollowReader.defaultRefreshConcurrency, entries.count)
    let reader = reader
    return await withTaskGroup(of: (Int, Result<FollowPreview, FollowFailure>).self) { group in
      var nextIndex = 0
      func startNext() {
        guard nextIndex < entries.count else { return }
        let index = nextIndex
        let url = entries[index].feedURL
        nextIndex += 1
        group.addTask {
          do throws(FollowFailure) {
            return (index, .success(try await reader.preview(.feed(url))))
          } catch {
            return (index, .failure(error))
          }
        }
      }
      for _ in 0..<width { startNext() }
      var results = [Result<FollowPreview, FollowFailure>?](repeating: nil, count: entries.count)
      for await (index, outcome) in group {
        results[index] = outcome
        startNext()
      }
      return results.map { $0 ?? .failure(FollowFailure(.offline, "cancelled")) }
    }
  }

  private func read(_ link: URL) async throws(HostError) -> FollowPreview {
    let followable: FollowLink
    if let known = FollowLink(link) {
      followable = known
    } else if link.isWebLink {
      followable = .feed(link)
    } else {
      throw .invalidRequest("\(link.absoluteString) is not a YouTube channel, a podcast show or a feed")
    }
    do throws(FollowFailure) {
      return try await reader.preview(followable)
    } catch {
      throw .invalidRequest(Self.words(error))
    }
  }

  /// What went wrong, as `loci follow` says it.
  static func words(_ failure: FollowFailure) -> String {
    let what =
      switch failure.problem {
      case .signIn: "the site wants you signed in"
      case .gone: "the address no longer leads to a channel or show"
      case .refused: "the site refused this Mac"
      case .offline: "the site could not be reached"
      }
    return "Could not read it: \(what) (\(failure.reason))."
  }
}
