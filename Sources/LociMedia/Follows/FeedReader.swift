import Foundation
import LociModel

/// What an RSS 2.0 or Atom feed says about a show and its episodes. YouTube's channel feed is Atom with each
/// video's id and thumbnail; a podcast's is RSS with an enclosure for each episode. An entry with neither a
/// video nor audio is left out.
struct FeedContents: Hashable, Sendable {
  let title: String
  let author: String?
  let picture: URL?
  /// In the feed's order, usually newest first.
  let episodes: [Episode]

  /// `nil` when the data is not a feed.
  init?(_ data: Data) {
    let reader = FeedParser()
    let parser = XMLParser(data: data)
    parser.delegate = reader
    parser.shouldProcessNamespaces = false
    guard parser.parse(), reader.isFeed else { return nil }
    title = reader.title.trimmingCharacters(in: .whitespacesAndNewlines)
    author = reader.author.flatMap { $0.isEmpty ? nil : $0 }
    picture = reader.picture
    episodes = reader.entries.compactMap(\.episode)
  }

  /// RFC 822 dates as RSS writes them, and ISO 8601 as Atom does, parsed without per-call `DateFormatter`
  /// allocation.
  static func date(_ text: String) -> Timestamp? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return nil }
    if let moment = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text) {
      return Timestamp(moment)
    }
    if let moment = try? Date.ISO8601FormatStyle().parse(text) { return Timestamp(moment) }
    return parseRFC822(text).map(Timestamp.init)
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
  var video: String?
  var enclosure: URL?
  var published: String?
  var length: String?
  var picture: URL?

  var episode: Episode? {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty else { return nil }
    let when = published.flatMap(FeedContents.date)
    let length = length.flatMap(FeedContents.length)
    if let video, let watch = URL(string: "https://www.youtube.com/watch?v=\(video)") {
      return Episode(title: title, link: watch, published: when, length: length, picture: picture)
    }
    guard let enclosure else { return nil }
    let page = link.flatMap { LinkKind($0) == .audio ? $0 : nil }
    return Episode(title: title, link: page ?? enclosure, published: when, length: length, picture: picture)
  }
}

private final class FeedParser: NSObject, XMLParserDelegate {
  var isFeed = false
  var title = ""
  var author: String?
  var picture: URL?
  var entries: [FeedEntry] = []
  private var entry: FeedEntry?
  private var path: [String] = []
  private var text = ""

  func parser(
    _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
    attributes: [String: String]
  ) {
    path.append(name)
    text = ""
    switch name {
    case "rss", "feed": isFeed = true
    case "item", "entry": entry = FeedEntry()
    case "enclosure":
      if entry != nil, attributes["type"]?.hasPrefix("video/") != true || entry?.enclosure == nil {
        entry?.enclosure = attributes["url"].flatMap(URL.init(string:))
      }
    case "itunes:image", "media:thumbnail":
      let url = (attributes["href"] ?? attributes["url"]).flatMap(URL.init(string:))
      if let current = entry {
        entry?.picture = current.picture ?? url
      } else {
        picture = picture ?? url
      }
    case "link" where attributes["href"] != nil:
      let url = attributes["href"].flatMap(URL.init(string:))
      if entry != nil, attributes["rel"] ?? "alternate" == "alternate" { entry?.link = url }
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
      case "title" where parent == "item" || parent == "entry": entry?.title = value
      case "link" where !value.isEmpty: entry?.link = URL(string: value)
      case "yt:videoId": entry?.video = value
      case "pubDate", "published": entry?.published = value
      case "updated": if entry?.published == nil { entry?.published = value }
      case "itunes:duration": entry?.length = value
      default: break
      }
      return
    }
    switch name {
    case "title" where parent == "channel" || parent == "feed": title = value
    case "itunes:author": author = value
    case "name" where parent == "author" && path.dropLast(2).last == "feed": author = author ?? value
    case "url" where parent == "image": picture = picture ?? URL(string: value)
    default: break
    }
  }
}
