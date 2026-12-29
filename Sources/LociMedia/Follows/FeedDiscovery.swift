import Foundation
import LociModel

/// Discovers syndication feeds, site icons, summaries, and inline images from HTML documents and feed markup.
public enum FeedDiscovery {
  /// The primary RSS, Atom, RDF, or JSON Feed linked from an HTML page's `<head>`, preferring main feeds over
  /// comment feeds.
  public static func feedURL(in html: String, at base: URL) -> URL? {
    let head = PageMeta.head(in: html)
    var candidates: [(url: URL, title: String, isComment: Bool)] = []
    var seen: Set<URL> = []
    for tag in head.matches(of: /(?i)<link\b[^>]*>/) {
      let attrs = PageMeta.attributes(of: String(tag.output))
      guard let rel = attrs["rel"], let href = attrs["href"], !href.isEmpty else { continue }
      let relTokens = rel.lowercased().split(whereSeparator: \.isWhitespace)
      guard relTokens.contains("alternate") else { continue }
      let type =
        (attrs["type"] ?? "").lowercased().split(separator: ";").first.map(String.init)?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let title = PageMeta.decoded(attrs["title"] ?? "")
      guard isFeedMediaType(type, href: href, title: title),
        let resolved = URL(string: PageMeta.decoded(href), relativeTo: base)?.absoluteURL,
        resolved.isWebLink,
        seen.insert(resolved).inserted
      else { continue }
      let isComment =
        title.localizedCaseInsensitiveContains("comment")
        || title.contains("评论")
        || resolved.path().localizedCaseInsensitiveContains("comment")
      candidates.append((resolved, title, isComment))
    }
    return candidates.first(where: { !$0.isComment })?.url ?? candidates.first?.url
  }

  /// A site's raster touch icon or favicon from its HTML `<head>`, skipping SVG icons that raster image loaders
  /// do not decode uniformly.
  public static func iconURL(in html: String, at base: URL) -> URL? {
    let head = PageMeta.head(in: html)
    var best: (priority: Int, url: URL)?
    for tag in head.matches(of: /(?i)<link\b[^>]*>/) {
      let attrs = PageMeta.attributes(of: String(tag.output))
      guard let rel = attrs["rel"]?.lowercased(), let href = attrs["href"], !href.isEmpty else { continue }
      let type = (attrs["type"] ?? "").lowercased()
      if type.contains("svg") { continue }
      let priority: Int
      if rel.contains("apple-touch-icon") {
        priority = 3
      } else if rel.split(whereSeparator: \.isWhitespace).contains("icon") {
        priority = 1
      } else {
        continue
      }
      guard let resolved = URL(string: PageMeta.decoded(href), relativeTo: base)?.absoluteURL,
        resolved.isWebLink,
        resolved.pathExtension.lowercased() != "svg"
      else { continue }
      if best.map({ priority > $0.priority }) ?? true {
        best = (priority, resolved)
      }
    }
    return best?.url
  }

  /// Plain-text excerpt of an HTML or text snippet, omitting text that merely repeats `title`.
  public static func summary(from raw: String, title: String, maxLength: Int = 220) -> String? {
    let withoutScripts =
      raw
      .replacing(/(?is)<script\b[^>]*>.*?<\/script>/, with: " ")
      .replacing(/(?is)<style\b[^>]*>.*?<\/style>/, with: " ")
    let stripped = withoutScripts.replacing(/<[^>]+>/, with: " ")
    let decoded = PageMeta.decoded(stripped)
    let collapsed =
      decoded
      .replacing(/\s+/, with: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !collapsed.isEmpty else { return nil }
    let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    if collapsed.caseInsensitiveCompare(cleanTitle) == .orderedSame { return nil }
    guard collapsed.count > maxLength else { return collapsed }
    let limit = collapsed.index(collapsed.startIndex, offsetBy: maxLength)
    var prefix = collapsed[..<limit]
    if let space = prefix.lastIndex(of: " "), collapsed.distance(from: space, to: limit) <= 24 {
      prefix = prefix[..<space]
    }
    let trimmed = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed + "…"
  }

  /// First content image referenced inside an HTML fragment, ignoring obvious 1x1 tracking pixels.
  public static func firstImageURL(in html: String, at base: URL?) -> URL? {
    for tag in html.matches(of: /(?i)<img\b[^>]*>/) {
      let attrs = PageMeta.attributes(of: String(tag.output))
      if attrs["width"] == "1" || attrs["height"] == "1" { continue }
      guard let src = attrs["src"], !src.isEmpty else { continue }
      let cleaned = PageMeta.decoded(src).trimmingCharacters(in: .whitespacesAndNewlines)
      guard !cleaned.lowercased().hasPrefix("data:"),
        let resolved = (base.flatMap { URL(string: cleaned, relativeTo: $0)?.absoluteURL } ?? URL(string: cleaned)),
        resolved.isWebLink,
        !isTrackingPixel(resolved)
      else { continue }
      return resolved
    }
    return nil
  }

  private static func isFeedMediaType(_ type: String, href: String, title: String) -> Bool {
    if ["application/rss+xml", "application/atom+xml", "application/feed+json", "application/rdf+xml", "text/rss+xml"]
      .contains(type)
    {
      return true
    }
    if type == "application/xml" || type == "text/xml" {
      let combined = (href + " " + title).lowercased()
      return combined.contains("rss") || combined.contains("atom") || combined.contains("feed")
    }
    return false
  }

  private static func isTrackingPixel(_ url: URL) -> Bool {
    let lower = url.absoluteString.lowercased()
    return lower.contains("feedburner.com/~r/") || lower.contains("/pixel.") || lower.contains("doubleclick.net")
  }
}
