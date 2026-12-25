import Foundation
import LociModel

/// Why a follow could not be read, and what the site said.
public struct FollowFailure: Error, Hashable, Sendable {
  public let problem: FollowProblem
  public let reason: String

  public init(_ problem: FollowProblem, _ reason: String) {
    self.problem = problem
    self.reason = reason
  }

  /// What a failed GET means for a follow: who must sign in, what is gone, what refused this Mac.
  init(_ error: FetchError, at url: URL) {
    let status = error.reason.firstMatch(of: /HTTP (\d{3})/).flatMap { Int($0.1) }
    let problem: FollowProblem =
      switch status {
      case 401: .signIn
      case 403, 429: .refused
      case 404, 410: .gone
      case .some(let code) where code < 500: .gone
      default: error.needsLogin ? .signIn : .offline
      }
    self.init(problem, "\(url.absoluteString): \(error.reason)")
  }
}

/// Validators sent on conditional follow polls (`If-None-Match` / `If-Modified-Since`).
public struct FollowCache: Hashable, Sendable {
  public var etag: String?
  public var lastModified: String?

  public init(etag: String? = nil, lastModified: String? = nil) {
    self.etag = etag
    self.lastModified = lastModified
  }
}

/// What a conditional read of a follow's latest episodes returned.
public enum FollowLatest: Hashable, Sendable {
  case unchanged(FollowCache)
  case episodes([Episode], FollowCache)
}

/// Reads who a follow is and its episodes. The newest are read with plain GETs only; a YouTube channel's past
/// videos are listed by yt-dlp, which runs only when the person asks for them.
public protocol FollowReading: Sendable {
  /// Who a followable link leads to and its newest episodes.
  func preview(_ link: FollowLink) async throws(FollowFailure) -> FollowPreview
  /// The newest episodes, newest first.
  func latest(_ source: FollowSource) async throws(FollowFailure) -> [Episode]
  /// The newest episodes, skipping download and parsing when the server answers `304 Not Modified`.
  func latest(_ source: FollowSource, ifUnchanged cache: FollowCache) async throws(FollowFailure) -> FollowLatest
  /// Refreshes many follows concurrently with bounded parallelism, preserving input order and isolating failures.
  func latestAll(
    _ feeds: [(source: FollowSource, cache: FollowCache)], maxConcurrency: Int
  ) async -> [Result<FollowLatest, FollowFailure>]
  /// As many past episodes as the source gives, newest first; a channel's are listed by `ytDlp`, and are
  /// only the newest without it.
  func past(_ follow: Follow, ytDlp: YtDlp?) async throws(FollowFailure) -> [Episode]
  /// The channel or show an episode's link belongs to, when it can be followed.
  func show(ofEpisode link: URL) async throws(FollowFailure) -> FollowLink?
}

extension FollowReading {
  public func latest(_ source: FollowSource, ifUnchanged cache: FollowCache) async throws(FollowFailure) -> FollowLatest
  {
    .episodes(try await latest(source), cache)
  }

  public func latestAll(
    _ feeds: [(source: FollowSource, cache: FollowCache)],
    maxConcurrency: Int = FollowReader.defaultRefreshConcurrency
  ) async -> [Result<FollowLatest, FollowFailure>] {
    guard !feeds.isEmpty else { return [] }
    let width = min(max(1, maxConcurrency), feeds.count)
    return await withTaskGroup(of: (Int, Result<FollowLatest, FollowFailure>).self) { group in
      var nextIndex = 0
      for _ in 0..<width {
        let index = nextIndex
        let item = feeds[index]
        nextIndex += 1
        group.addTask {
          (index, await Self.readOne(item.source, cache: item.cache, using: self))
        }
      }
      var results = [Result<FollowLatest, FollowFailure>?](repeating: nil, count: feeds.count)
      for await (index, outcome) in group {
        results[index] = outcome
        if nextIndex < feeds.count {
          let current = nextIndex
          let item = feeds[current]
          nextIndex += 1
          group.addTask {
            (current, await Self.readOne(item.source, cache: item.cache, using: self))
          }
        }
      }
      return results.map { $0 ?? .failure(FollowFailure(.offline, "cancelled")) }
    }
  }

  public func latestAll(
    _ sources: [FollowSource], maxConcurrency: Int = FollowReader.defaultRefreshConcurrency
  ) async -> [Result<[Episode], FollowFailure>] {
    let outcomes = await latestAll(sources.map { ($0, FollowCache()) }, maxConcurrency: maxConcurrency)
    return outcomes.map { outcome in
      outcome.map { latest in
        switch latest {
        case .episodes(let episodes, _): episodes
        case .unchanged: []
        }
      }
    }
  }

  private static func readOne(
    _ source: FollowSource, cache: FollowCache, using reader: any FollowReading
  ) async -> Result<FollowLatest, FollowFailure> {
    do throws(FollowFailure) {
      return .success(try await reader.latest(source, ifUnchanged: cache))
    } catch {
      return .failure(error)
    }
  }
}

/// Keeps `itunes.apple.com` lookups under Apple's per-IP rate ceiling.
public actor AppleLookupLimiter {
  public static let shared = AppleLookupLimiter()
  private var recent: [ContinuousClock.Instant] = []
  private let window: Duration
  private let maxRequests: Int

  public init(maxRequests: Int = 20, window: Duration = .seconds(60)) {
    self.maxRequests = max(1, maxRequests)
    self.window = window
  }

  func waitTurn() async {
    let now = ContinuousClock.now
    recent.removeAll { now - $0 >= window }
    if recent.count >= maxRequests, let oldest = recent.first {
      let wait = window - (now - oldest)
      if wait > .zero { try? await Task.sleep(for: min(wait, .seconds(4))) }
    }
    recent.append(ContinuousClock.now)
  }
}
