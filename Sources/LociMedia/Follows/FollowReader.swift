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
}

/// Keeps `itunes.apple.com` lookups under Apple's per-IP rate ceiling.
actor AppleLookupLimiter {
  static let shared = AppleLookupLimiter()
  private var recent: [ContinuousClock.Instant] = []
  private let window: Duration = .seconds(60)
  private let maxRequests = 15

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

/// Reads follows over `network` as no one: no cookies, a browser's User-Agent, the size and time limits of
/// data sources.
public struct FollowReader: FollowReading {
  let network: any Network
  private let appleRetryDelay: Duration
  /// The most videos of a channel listed at once.
  static let mostVideos = 60

  public init(network: any Network, appleRetryDelay: Duration = .seconds(2)) {
    self.network = network
    self.appleRetryDelay = appleRetryDelay
  }

  public func preview(_ link: FollowLink) async throws(FollowFailure) -> FollowPreview {
    switch link {
    case .youtube(let page):
      let channel = try YouTubeChannel(html: try await text(page), at: page)
      let episodes = try await latest(.youtube(channel: channel.id))
      return FollowPreview(
        source: .youtube(channel: channel.id), name: channel.name, handle: channel.handle, picture: channel.picture,
        page: channel.page, episodes: episodes)
    case .xiaoyuzhou(let podcast):
      let page = XiaoyuzhouShow.page(podcast)
      let show = try XiaoyuzhouShow(html: try await text(page), at: page)
      let apple = await appleShow(named: show.name)
      return FollowPreview(
        source: .xiaoyuzhou(podcast: podcast, apple: apple), name: show.name, picture: show.picture, page: page,
        episodes: show.episodes)
    case .apple(let id):
      let url = AppleShow.lookup(id, most: 20)
      let show = try AppleShow(json: try await get(url), at: url)
      return FollowPreview(
        source: .apple(id), name: show.name, picture: show.picture, page: show.page, episodes: show.episodes)
    case .feed(let url):
      guard let feed = FeedContents(try await get(url)) else { throw FollowFailure(.gone, "\(url): not a feed") }
      return FollowPreview(
        source: .feed(url), name: feed.title.isEmpty ? PageMeta.domain(of: url) : feed.title, picture: feed.picture,
        page: url, episodes: feed.episodes)
    }
  }

  public func latest(_ source: FollowSource) async throws(FollowFailure) -> [Episode] {
    switch try await latest(source, ifUnchanged: FollowCache()) {
    case .episodes(let episodes, _): return episodes
    case .unchanged: return []
    }
  }

  public func latest(_ source: FollowSource, ifUnchanged cache: FollowCache) async throws(FollowFailure) -> FollowLatest
  {
    switch source {
    case .youtube(let channel):
      guard let url = URL(string: "https://www.youtube.com/feeds/videos.xml?channel_id=\(channel)") else {
        throw FollowFailure(.gone, "not a channel: \(channel)")
      }
      guard case .body(let data, let nextCache) = try await conditionalGet(url, cache: cache) else {
        return .unchanged(cache)
      }
      guard let feed = FeedContents(data) else { throw FollowFailure(.gone, "\(url): not a feed") }
      return .episodes(feed.episodes, nextCache)
    case .xiaoyuzhou(let podcast, _):
      let page = XiaoyuzhouShow.page(podcast)
      guard case .body(let data, let nextCache) = try await conditionalGet(page, cache: cache) else {
        return .unchanged(cache)
      }
      let episodes = try XiaoyuzhouShow(html: String(decoding: data, as: UTF8.self), at: page).episodes
      return .episodes(episodes, nextCache)
    case .apple(let id):
      let url = AppleShow.lookup(id, most: 20)
      guard case .body(let data, let nextCache) = try await conditionalGet(url, cache: cache) else {
        return .unchanged(cache)
      }
      return .episodes(try AppleShow(json: data, at: url).episodes, nextCache)
    case .feed(let url):
      guard case .body(let data, let nextCache) = try await conditionalGet(url, cache: cache) else {
        return .unchanged(cache)
      }
      guard let feed = FeedContents(data) else { throw FollowFailure(.gone, "\(url): not a feed") }
      return .episodes(feed.episodes, nextCache)
    }
  }

  public func past(_ follow: Follow, ytDlp: YtDlp?) async throws(FollowFailure) -> [Episode] {
    switch follow.source {
    case .youtube:
      guard let ytDlp else { return try await latest(follow.source) }
      let listing: Data
      do throws(MediaError) {
        listing = try await ytDlp.channelVideos(follow.page, most: Self.mostVideos)
      } catch {
        throw FollowFailure(error.kind == .needsLogin ? .signIn : .offline, error.reason)
      }
      return try YouTubeChannel.videos(json: listing)
    case .xiaoyuzhou(_, let apple?):
      let url = AppleShow.lookup(apple, most: 200)
      return try AppleShow(json: try await get(url), at: url).entries.map(XiaoyuzhouShow.episode)
    case .apple(let id):
      let url = AppleShow.lookup(id, most: 200)
      return try AppleShow(json: try await get(url), at: url).episodes
    case .xiaoyuzhou, .feed:
      return try await latest(follow.source)
    }
  }

  public func show(ofEpisode link: URL) async throws(FollowFailure) -> FollowLink? {
    let host = link.host()?.lowercased() ?? ""
    switch EpisodeKey(link).description.split(separator: "/").first {
    case "apple":
      guard let id = link.pathComponents.last.flatMap({ $0.hasPrefix("id") ? Int($0.dropFirst(2)) : nil }) else {
        return nil
      }
      return .apple(id)
    case "youtube":
      if let channel = await youtubeOEmbedChannel(for: link) { return .youtube(channel) }
      guard let channel = try await text(link).firstMatch(of: /"channelId":"(UC[A-Za-z0-9_-]{22})"/),
        let page = URL(string: "https://www.youtube.com/channel/\(channel.1)")
      else { return nil }
      return .youtube(page)
    case "xiaoyuzhou" where host.hasSuffix("xiaoyuzhoufm.com"):
      return try await text(link).firstMatch(of: /"pid":\s*"([0-9a-f]{24})"/).map { .xiaoyuzhou(String($0.1)) }
    default:
      return nil
    }
  }

  private func youtubeOEmbedChannel(for episode: URL) async -> URL? {
    struct OEmbed: Decodable { let authorUrl: String? }
    var components = URLComponents(string: "https://www.youtube.com/oembed")
    components?.queryItems = [
      URLQueryItem(name: "url", value: episode.absoluteString),
      URLQueryItem(name: "format", value: "json"),
    ]
    guard let url = components?.url, let data = try? await get(url) else { return nil }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    guard let decoded = try? decoder.decode(OEmbed.self, from: data),
      let author = decoded.authorUrl, let channelURL = URL(string: author),
      channelURL.host()?.lowercased().hasSuffix("youtube.com") == true
    else { return nil }
    return channelURL
  }

  /// The same show on Apple Podcasts, for its past episodes; `nil` when Apple has none or cannot be asked.
  private func appleShow(named name: String) async -> Int? {
    do throws(FollowFailure) {
      return AppleShow.find(name, in: try await get(AppleShow.search(name)))
    } catch {
      return nil
    }
  }

  private enum ResponseBody {
    case unchanged
    case body(Data, FollowCache)
  }

  private static let mostBytes = 2_000_000
  private static let timeout: TimeInterval = 10
  private static let userAgent =
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

  private func get(_ url: URL) async throws(FollowFailure) -> Data {
    switch try await conditionalGet(url, cache: FollowCache()) {
    case .body(let data, _): return data
    case .unchanged: throw FollowFailure(.offline, "\(url): unexpected 304")
    }
  }

  private func conditionalGet(_ url: URL, cache: FollowCache) async throws(FollowFailure) -> ResponseBody {
    let isApple = url.host()?.lowercased() == "itunes.apple.com"
    var request = URLRequest(url: url, timeoutInterval: Self.timeout)
    request.httpMethod = "GET"
    request.httpShouldHandleCookies = false
    request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
    if let etag = cache.etag, !etag.isEmpty { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
    if let lastModified = cache.lastModified, !lastModified.isEmpty {
      request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since")
    }
    let maxAttempts = isApple ? 2 : 1
    for attempt in 0..<maxAttempts {
      if isApple { await AppleLookupLimiter.shared.waitTurn() }
      let data: Data
      let response: HTTPURLResponse
      do {
        (data, response) = try await network.rawData(for: request)
      } catch {
        if isApple, attempt + 1 < maxAttempts, error.reason.contains("HTTP 429") {
          try? await Task.sleep(for: appleRetryDelay)
          continue
        }
        throw FollowFailure(error, at: url)
      }
      if response.statusCode == 304 { return .unchanged }
      if isApple, response.statusCode == 429, attempt + 1 < maxAttempts {
        try? await Task.sleep(for: appleRetryDelay)
        continue
      }
      guard (200..<300).contains(response.statusCode) else {
        throw FollowFailure(
          FetchError(
            reason: "HTTP \(response.statusCode)", needsLogin: response.statusCode == 401 || response.statusCode == 403),
          at: url)
      }
      guard data.count <= Self.mostBytes else { throw FollowFailure(.gone, "\(url): the page is too large") }
      let nextCache = FollowCache(
        etag: response.value(forHTTPHeaderField: "ETag") ?? cache.etag,
        lastModified: response.value(forHTTPHeaderField: "Last-Modified") ?? cache.lastModified)
      return .body(data, nextCache)
    }
    throw FollowFailure(.refused, "\(url): HTTP 429")
  }

  private func text(_ url: URL) async throws(FollowFailure) -> String {
    String(decoding: try await get(url), as: UTF8.self)
  }
}
