import Foundation
import LociModel

/// What a web page says about itself in its `<head>`: Open Graph, Twitter tags, or plain title and description.
public struct PagePreview: Hashable, Sendable {
  public let url: URL
  /// `nil` when the page names nothing.
  public let title: String?
  /// The site as it names itself, else its domain.
  public let site: String
  public let summary: String?
  public let image: URL?
  /// Whether `<head>` advertises an embedded video or player (`og:video` / `twitter:player`).
  public let hasEmbeddedMedia: Bool
  /// The site's primary RSS, Atom, RDF, or JSON Feed linked from `<head>`, when present.
  public let feedURL: URL?

  public init(
    url: URL, title: String?, site: String, summary: String?, image: URL?, hasEmbeddedMedia: Bool = false,
    feedURL: URL? = nil
  ) {
    self.url = url
    self.title = title
    self.site = site
    self.summary = summary
    self.image = image
    self.hasEmbeddedMedia = hasEmbeddedMedia
    self.feedURL = feedURL
  }
}

/// What a page's `<head>` says about it: Open Graph first, then Twitter's tags, then the plain title and
/// description.
public enum PageMeta {
  public static func preview(html: String, at url: URL) -> PagePreview {
    let head = head(in: html)
    let tags = metaTags(in: head)
    func first(_ names: String...) -> String? {
      names.lazy.compactMap { tags[$0] }.first { !$0.isEmpty }
    }
    let site = first("og:site_name") ?? domain(of: url)
    let hasMedia = first("og:video", "og:video:url", "og:video:secure_url", "twitter:player") != nil
    return PagePreview(
      url: url,
      title: (first("og:title", "twitter:title") ?? title(in: head)).map { trimmed($0, site: site, url: url) },
      site: site,
      summary: first("og:description", "twitter:description", "description"),
      image: coverImages(in: tags, at: url).first,
      hasEmbeddedMedia: hasMedia,
      feedURL: FeedDiscovery.feedURL(in: head, at: url))
  }

  public static func coverImages(html: String, at url: URL) -> [URL] {
    coverImages(in: metaTags(in: head(in: html)), at: url)
  }

  private static func coverImages(in tags: [String: String], at url: URL) -> [URL] {
    var found: [URL] = []
    for name in ["og:image", "og:image:url", "og:image:secure_url", "twitter:image", "twitter:image:src"] {
      guard let value = tags[name], !value.isEmpty,
        let image = URL(string: value, relativeTo: url)?.absoluteURL, image.isWebLink, !found.contains(image)
      else { continue }
      found.append(image)
    }
    return found
  }

  static func head(in html: String) -> String {
    html.range(of: "</head>", options: .caseInsensitive).map { String(html[..<$0.lowerBound]) } ?? html
  }

  /// A title without the site's name before or after it, which the card says on its own line; and for a
  /// page that names its address first, `owner/repo: what it is`, only the address.
  static func trimmed(_ title: String, site: String, url: URL) -> String {
    var title = title
    let separators = [" - ", " | ", " · ", " — ", " – ", ": "]
    for separator in separators {
      if title.lowercased().hasPrefix((site + separator).lowercased()) {
        title = String(title.dropFirst(site.count + separator.count))
      } else if title.lowercased().hasSuffix((separator + site).lowercased()) {
        title = String(title.dropLast(site.count + separator.count))
      }
    }
    let path = url.path(percentEncoded: false).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    if !path.isEmpty, title.lowercased().hasPrefix(path.lowercased() + ":") {
      title = String(title.prefix(path.count))
    }
    let clean = title.trimmingCharacters(in: .whitespaces)
    return clean.isEmpty ? site : clean
  }

  /// The address's host without `www.`: `github.com`.
  public static func domain(of url: URL) -> String {
    let host = url.host() ?? url.absoluteString
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
  }

  /// Each `<meta>`'s `property` or `name`, lowercased, with its `content`; the first of a name wins.
  private static func metaTags(in head: String) -> [String: String] {
    var tags: [String: String] = [:]
    for tag in head.matches(of: /(?i)<meta\b[^>]*>/) {
      let attributes = attributes(of: String(tag.output))
      guard let name = attributes["property"] ?? attributes["name"], let content = attributes["content"] else {
        continue
      }
      let key = name.lowercased()
      if tags[key] == nil { tags[key] = decoded(content).trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    return tags
  }

  static func attributes(of tag: String) -> [String: String] {
    var attributes: [String: String] = [:]
    for match in tag.matches(of: /([A-Za-z:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/) {
      let value = match.output.2 ?? match.output.3 ?? match.output.4 ?? ""
      attributes[match.output.1.lowercased()] = String(value)
    }
    return attributes
  }

  private static func title(in head: String) -> String? {
    guard let match = head.firstMatch(of: /(?is)<title[^>]*>(.*?)<\/title>/) else { return nil }
    let title = decoded(String(match.output.1)).trimmingCharacters(in: .whitespacesAndNewlines)
    return title.isEmpty ? nil : title
  }

  /// Character references, named and numeric, as the characters they stand for.
  static func decoded(_ text: String) -> String {
    guard text.contains("&") else { return text }
    let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}"]
    return text.replacing(/&(#[xX][0-9A-Fa-f]+|#[0-9]+|[A-Za-z]+);/) { match in
      let name = String(match.output.1)
      if name.hasPrefix("#") {
        let digits = name.dropFirst()
        let value =
          digits.first.map { "xX".contains($0) } == true
          ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? String(match.output.0)
      }
      return named[name.lowercased()] ?? String(match.output.0)
    }
  }
}

/// Reads web pictures by address through the network, once per address while the app runs.
public actor WebPictureReader {
  private let network: any Network
  private var pictures: [URL: Task<Data?, Never>] = [:]

  public init(network: any Network) {
    self.network = network
  }

  /// The most a picture read by its address may weigh.
  public static let largestPicture = 8 * 1024 * 1024

  /// A picture read by its address: only an `http` or `https` image no heavier than `largestPicture`. One that
  /// was read is kept while the app runs; one that could not be is asked for again next time.
  public func picture(at url: URL) async -> Data? {
    guard url.isWebLink else { return nil }
    if let known = pictures[url] { return await known.value }
    let network = network
    let task = Task { () -> Data? in
      guard let (data, response) = try? await network.data(for: Self.request(url)),
        (200..<300).contains(response.statusCode),
        response.mimeType?.hasPrefix("image/") == true,
        data.count <= Self.largestPicture
      else { return nil }
      return data
    }
    pictures[url] = task
    let picture = await task.value
    if picture == nil { pictures[url] = nil }
    return picture
  }

  private static func request(_ url: URL) -> URLRequest {
    var request = URLRequest(url: url, timeoutInterval: 15)
    request.setValue("image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
    return request
  }
}
