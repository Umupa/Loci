import Foundation
import LociModel

/// Extracts syndication feed URLs from an OPML document.
public enum OPMLFeed {
  /// One subscription outline read from an OPML file.
  public struct Entry: Hashable, Sendable {
    public let feedURL: URL
    public let title: String?
    public let siteURL: URL?

    public init(feedURL: URL, title: String? = nil, siteURL: URL? = nil) {
      self.feedURL = feedURL
      self.title = title
      self.siteURL = siteURL
    }
  }

  /// Every unique web feed URL listed as an `<outline xmlUrl="…">` in `text`, in document order.
  public static func entries(in text: String) -> [Entry] {
    let sanitized = FeedContents.sanitizedXML(Data(text.utf8))
    let delegate = Parser()
    let parser = XMLParser(data: sanitized)
    parser.delegate = delegate
    parser.shouldProcessNamespaces = false
    guard parser.parse() else { return delegate.entries }
    return delegate.entries
  }

  private final class Parser: NSObject, XMLParserDelegate {
    var entries: [Entry] = []
    private var seen: Set<URL> = []

    func parser(
      _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
      attributes: [String: String]
    ) {
      guard name.lowercased() == "outline" else { return }
      let lowered = Dictionary(
        attributes.map { ($0.key.lowercased(), $0.value.trimmingCharacters(in: .whitespacesAndNewlines)) },
        uniquingKeysWith: { first, _ in first })
      guard let rawFeed = lowered["xmlurl"], !rawFeed.isEmpty,
        let feedURL = URL(string: rawFeed), feedURL.isWebLink,
        seen.insert(feedURL).inserted
      else { return }
      let title =
        (lowered["title"].flatMap { $0.isEmpty ? nil : $0 })
        ?? (lowered["text"].flatMap { $0.isEmpty ? nil : $0 })
      let siteURL = lowered["htmlurl"].flatMap(URL.init(string:)).flatMap { $0.isWebLink ? $0 : nil }
      entries.append(Entry(feedURL: feedURL, title: title, siteURL: siteURL))
    }
  }
}
