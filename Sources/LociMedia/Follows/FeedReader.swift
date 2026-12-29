import Foundation
import LociModel

/// What an RSS 2.0, Atom 1.0, RDF 1.0, or JSON Feed says about a channel, show, or blog and its items.
/// YouTube's channel feed carries `yt:videoId`; a podcast feed carries audio enclosures; an article feed carries
/// web links and optional summaries.
struct FeedContents: Hashable, Sendable {
  enum Kind: Hashable, Sendable {
    case video, podcast, article
  }

  let kind: Kind
  let title: String
  let author: String?
  let picture: URL?
  /// The site's home page when the feed names one.
  let site: URL?
  /// In the feed's order, usually newest first.
  let episodes: [Episode]

  init(kind: Kind, title: String, author: String?, picture: URL?, site: URL?, episodes: [Episode]) {
    self.kind = kind
    self.title = title
    self.author = author
    self.picture = picture
    self.site = site
    self.episodes = episodes
  }

  /// `nil` when the data is not a recognized syndication feed.
  init?(_ data: Data, at base: URL? = nil) {
    if let json = JSONFeedParser.parse(data, at: base) {
      self = json
      return
    }
    let reader = FeedParser(base: base)
    let parser = XMLParser(data: Self.sanitizedXML(data))
    parser.delegate = reader
    parser.shouldProcessNamespaces = false
    guard parser.parse(), reader.isFeed else { return nil }
    title = reader.title.trimmingCharacters(in: .whitespacesAndNewlines)
    author = reader.author.flatMap { $0.isEmpty ? nil : $0 }
    picture = reader.picture
    site = reader.site
    let videoEpisodes = reader.entries.compactMap { $0.videoEpisode() }
    if !videoEpisodes.isEmpty {
      kind = .video
      episodes = videoEpisodes
      return
    }
    let podcastEpisodes = reader.entries.compactMap { $0.podcastEpisode(base: base) }
    let articleEpisodes = reader.entries.compactMap { $0.articleEpisode(base: base) }
    let isPodcast =
      !podcastEpisodes.isEmpty
      && (reader.hasItunesMetadata || podcastEpisodes.count * 2 >= max(1, articleEpisodes.count))
    kind = isPodcast ? .podcast : .article
    episodes = isPodcast ? podcastEpisodes : articleEpisodes
  }

  /// Transcodes declared non-UTF-8 encodings (such as GBK/GB18030) to UTF-8 and strips invalid XML 1.0 control
  /// characters so `XMLParser` does not abort on legacy feeds.
  static func sanitizedXML(_ data: Data) -> Data {
    let utf8Data = transcodedToUTF8IfNeeded(data)
    var cleaned = Data()
    cleaned.reserveCapacity(utf8Data.count)
    for byte in utf8Data {
      if byte < 0x20, byte != 0x09, byte != 0x0A, byte != 0x0D { continue }
      cleaned.append(byte)
    }
    return cleaned
  }

  private static func transcodedToUTF8IfNeeded(_ data: Data) -> Data {
    let headBytes = data.prefix(256)
    let header = String(decoding: headBytes, as: UTF8.self)
    guard let match = header.firstMatch(of: /(?i)<\?xml[^>]*encoding\s*=\s*["']([^"']+)["'][^>]*\?>/) else {
      return data
    }
    let declared = String(match.1).trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = declared.lowercased()
    guard lower != "utf-8", lower != "utf8", lower != "us-ascii", lower != "ascii" else { return data }
    let cfEncoding = CFStringConvertIANACharSetNameToEncoding(declared as CFString)
    guard cfEncoding != kCFStringEncodingInvalidId else { return data }
    let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
    guard let decoded = String(data: data, encoding: encoding) else { return data }
    let rewritten = decoded.replacing(
      /(?i)(<\?xml[^>]*encoding\s*=\s*["'])[^"']+(["'][^>]*\?>)/,
      with: { "\($0.1)UTF-8\($0.2)" })
    return Data(rewritten.utf8)
  }

  /// RFC 822 dates as RSS writes them, and ISO 8601 as Atom/RDF/JSON Feed do, parsed without per-call
  /// `DateFormatter` allocation.
  static func date(_ text: String) -> Timestamp? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    if let moment = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text) {
      return Timestamp(moment)
    }
    if let moment = try? Date.ISO8601FormatStyle().parse(text) { return Timestamp(moment) }
    if let moment = parseShortISODate(text) { return Timestamp(moment) }
    return parseRFC822(text).map(Timestamp.init)
  }

  private static func parseShortISODate(_ text: String) -> Date? {
    guard let match = text.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})/),
      let year = Int(match.1), let month = Int(match.2), let day = Int(match.3)
    else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar.date(from: DateComponents(year: year, month: month, day: day))
  }

  private static let months: [String: Int] = [
    "jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6,
    "jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12,
  ]

  private static let zones: [String: Int] = [
    "gmt": 0, "utc": 0, "ut": 0, "z": 0,
    "est": -5 * 3600, "edt": -4 * 3600,
    "cst": -6 * 3600, "cdt": -5 * 3600,
    "mst": -7 * 3600, "mdt": -6 * 3600,
    "pst": -8 * 3600, "pdt": -7 * 3600,
  ]

  private static func parseRFC822(_ text: String) -> Date? {
    var remainder = Substring(text)
    if let comma = remainder.firstIndex(of: ",") {
      remainder = remainder[remainder.index(after: comma)...]
    }
    let parts = remainder.split(whereSeparator: \.isWhitespace)
    guard parts.count >= 4,
      let day = Int(parts[0]), (1...31).contains(day),
      let month = months[parts[1].lowercased()],
      let rawYear = Int(parts[2])
    else { return nil }
    let year = rawYear < 100 ? (rawYear >= 70 ? 1900 + rawYear : 2000 + rawYear) : rawYear
    let clock = parts[3].split(separator: ":")
    guard (2...3).contains(clock.count),
      let hour = Int(clock[0]), (0...23).contains(hour),
      let minute = Int(clock[1]), (0...59).contains(minute)
    else { return nil }
    let second: Int
    if clock.count == 3 {
      guard let parsed = Int(clock[2]), (0...60).contains(parsed) else { return nil }
      second = parsed
    } else {
      second = 0
    }
    let offsetSeconds: Int
    if parts.count >= 5 {
      let zone = String(parts[4])
      if let parsedOffset = parseTimezoneOffset(zone) {
        offsetSeconds = parsedOffset
      } else if let named = zones[zone.lowercased()] {
        offsetSeconds = named
      } else {
        return nil
      }
    } else {
      offsetSeconds = 0
    }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
    guard let utc = calendar.date(from: components) else { return nil }
    return utc.addingTimeInterval(TimeInterval(-offsetSeconds))
  }

  private static func parseTimezoneOffset(_ token: String) -> Int? {
    guard token.count == 5, let signChar = token.first, signChar == "+" || signChar == "-" else { return nil }
    let digits = token.dropFirst()
    guard let hours = Int(digits.prefix(2)), let minutes = Int(digits.suffix(2)),
      (0...23).contains(hours), (0...59).contains(minutes)
    else { return nil }
    let total = (hours * 60 + minutes) * 60
    return signChar == "-" ? -total : total
  }

  /// `1:13:30`, `45:02` or plain seconds.
  static func length(_ text: String) -> Duration? {
    let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":").map { Double($0) }
    guard !parts.isEmpty, parts.count <= 3, parts.allSatisfy({ $0 != nil }) else { return nil }
    let seconds = parts.compactMap(\.self).reduce(0) { $0 * 60 + $1 }
    return seconds > 0 ? .seconds(seconds) : nil
  }
}

/// One `<item>` or `<entry>` as read.
private struct FeedEntry {
  var title = ""
  var link: URL?
  var guidLink: URL?
  var video: String?
  var audioEnclosure: URL?
  var published: String?
  var length: String?
  var picture: URL?
  var rawSummary: String?
  var rawContent: String?

  func videoEpisode() -> Episode? {
    let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleanTitle.isEmpty, let video, let watch = URL(string: "https://www.youtube.com/watch?v=\(video)") else {
      return nil
    }
    return Episode(
      title: cleanTitle, link: watch, published: published.flatMap(FeedContents.date),
      length: length.flatMap(FeedContents.length), picture: picture)
  }

  func podcastEpisode(base: URL?) -> Episode? {
    let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleanTitle.isEmpty, let audioEnclosure else { return nil }
    let page = link.flatMap { LinkKind($0) == .audio ? $0 : nil }
    return Episode(
      title: cleanTitle, link: page ?? audioEnclosure, published: published.flatMap(FeedContents.date),
      length: length.flatMap(FeedContents.length), picture: picture)
  }

  func articleEpisode(base: URL?) -> Episode? {
    let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleanTitle.isEmpty, let resolved = link ?? guidLink, resolved.isWebLink else { return nil }
    let bodyHTML = rawSummary ?? rawContent
    let summary = bodyHTML.flatMap { FeedDiscovery.summary(from: $0, title: cleanTitle) }
    let thumbnail =
      picture
      ?? rawSummary.flatMap { FeedDiscovery.firstImageURL(in: $0, at: resolved) }
      ?? rawContent.flatMap { FeedDiscovery.firstImageURL(in: $0, at: resolved) }
    return Episode(
      title: cleanTitle, link: resolved, published: published.flatMap(FeedContents.date), picture: thumbnail,
      summary: summary)
  }
}

private final class FeedParser: NSObject, XMLParserDelegate {
  let base: URL?
  var isFeed = false
  var hasItunesMetadata = false
  var title = ""
  var author: String?
  var picture: URL?
  var site: URL?
  var entries: [FeedEntry] = []
  private var entry: FeedEntry?
  private var guidIsPermaLink = true
  private var path: [String] = []
  private var text = ""

  init(base: URL?) {
    self.base = base
  }

  func parser(
    _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
    attributes: [String: String]
  ) {
    path.append(name)
    text = ""
    switch name {
    case "rss", "feed", "rdf:RDF", "RDF": isFeed = true
    case "item", "entry":
      entry = FeedEntry()
      guidIsPermaLink = true
    case "guid":
      guidIsPermaLink = attributes["isPermaLink"]?.lowercased() != "false"
    case "enclosure":
      guard entry != nil, let url = resolve(attributes["url"]) else { break }
      let mime = attributes["type"]?.lowercased() ?? ""
      if mime.hasPrefix("image/") {
        if entry?.picture == nil { entry?.picture = url }
      } else if !mime.hasPrefix("video/") || entry?.audioEnclosure == nil {
        entry?.audioEnclosure = url
      }
    case "itunes:image", "media:thumbnail":
      if name == "itunes:image", entry == nil { hasItunesMetadata = true }
      let url = resolve(attributes["href"] ?? attributes["url"])
      if let current = entry {
        entry?.picture = current.picture ?? url
      } else {
        picture = picture ?? url
      }
    case "media:content":
      guard entry != nil, let url = resolve(attributes["url"]) else { break }
      let medium = attributes["medium"]?.lowercased() ?? ""
      let mime = attributes["type"]?.lowercased() ?? ""
      if medium == "image" || mime.hasPrefix("image/") {
        if entry?.picture == nil { entry?.picture = url }
      } else if medium == "audio" || mime.hasPrefix("audio/") {
        if entry?.audioEnclosure == nil { entry?.audioEnclosure = url }
      }
    case "itunes:category":
      hasItunesMetadata = true
    case "link" where attributes["href"] != nil:
      let url = resolve(attributes["href"])
      let rel = attributes["rel"]?.lowercased() ?? "alternate"
      if entry != nil {
        if rel == "alternate", entry?.link == nil { entry?.link = url }
      } else if rel == "alternate", site == nil {
        site = url
      }
    default: break
    }
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) {
    text += string
  }

  func parser(_ parser: XMLParser, foundCDATA block: Data) {
    text += String(decoding: block, as: UTF8.self)
  }

  func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
    defer { path.removeLast() }
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let parent = path.dropLast().last
    if entry != nil {
      switch name {
      case "item", "entry":
        if let entry { entries.append(entry) }
        entry = nil
      case "title" where parent == "item" || parent == "entry":
        entry?.title = PageMeta.decoded(value)
      case "link" where !value.isEmpty && (parent == "item" || parent == "entry"):
        if entry?.link == nil { entry?.link = resolve(value) }
      case "guid" where guidIsPermaLink && !value.isEmpty:
        entry?.guidLink = resolve(value)
      case "yt:videoId": entry?.video = value
      case "pubDate", "published", "dc:date": entry?.published = value
      case "updated": if entry?.published == nil { entry?.published = value }
      case "itunes:duration":
        hasItunesMetadata = true
        entry?.length = value
      case "description", "summary":
        if entry?.rawSummary == nil, !value.isEmpty { entry?.rawSummary = value }
      case "content", "content:encoded":
        if entry?.rawContent == nil, !value.isEmpty { entry?.rawContent = value }
      default: break
      }
      return
    }
    switch name {
    case "title" where parent == "channel" || parent == "feed":
      title = PageMeta.decoded(value)
    case "link" where !value.isEmpty && (parent == "channel" || parent == "feed"):
      site = site ?? resolve(value)
    case "itunes:author":
      hasItunesMetadata = true
      author = value
    case "name" where parent == "author" && path.dropLast(2).last == "feed":
      author = author ?? value
    case "url" where parent == "image":
      picture = picture ?? resolve(value)
    case "icon" where parent == "feed", "logo" where parent == "feed":
      picture = picture ?? resolve(value)
    default: break
    }
  }

  private func resolve(_ raw: String?) -> URL? {
    guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
    let resolved = base.flatMap { URL(string: raw, relativeTo: $0)?.absoluteURL } ?? URL(string: raw)
    return resolved?.isWebLink == true ? resolved : nil
  }
}
