import Foundation
import LociModel

/// Parses JSON Feed 1.0 and 1.1 documents into `FeedContents`.
enum JSONFeedParser {
  private struct Document: Decodable {
    struct Author: Decodable {
      let name: String?
    }
    struct Attachment: Decodable {
      let url: String
      let mimeType: String?
      let durationInSeconds: Double?
    }
    struct Entry: Decodable {
      let id: String?
      let url: String?
      let externalUrl: String?
      let title: String?
      let contentText: String?
      let contentHtml: String?
      let summary: String?
      let image: String?
      let bannerImage: String?
      let datePublished: String?
      let dateModified: String?
      let attachments: [Attachment]?
    }
    let version: String
    let title: String?
    let homePageUrl: String?
    let icon: String?
    let favicon: String?
    let author: Author?
    let authors: [Author]?
    let items: [Entry]?
  }

  static func parse(_ data: Data, at base: URL?) -> FeedContents? {
    guard let first = data.first(where: { !$0.isJSONWhitespace }), first == 0x7B else { return nil }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    guard let document = try? decoder.decode(Document.self, from: data),
      document.version.lowercased().hasPrefix("https://jsonfeed.org/version/")
    else { return nil }
    let entries = document.items ?? []
    let audioEpisodes = entries.compactMap { podcastEpisode(from: $0, base: base) }
    let articleEpisodes = entries.compactMap { articleEpisode(from: $0, base: base) }
    let isPodcast = !audioEpisodes.isEmpty && audioEpisodes.count * 2 >= max(1, articleEpisodes.count)
    let title = (document.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let author = (document.authors?.first?.name ?? document.author?.name)?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let site = resolve(document.homePageUrl, relativeTo: base)
    let picture = resolve(document.icon, relativeTo: base) ?? resolve(document.favicon, relativeTo: base)
    return FeedContents(
      kind: isPodcast ? .podcast : .article,
      title: title,
      author: author.flatMap { $0.isEmpty ? nil : $0 },
      picture: picture,
      site: site,
      episodes: isPodcast ? audioEpisodes : articleEpisodes)
  }

  private static func podcastEpisode(from entry: Document.Entry, base: URL?) -> Episode? {
    guard let title = cleanedTitle(entry),
      let attachment = entry.attachments?.first(where: isAudioAttachment),
      let enclosure = resolve(attachment.url, relativeTo: base)
    else { return nil }
    let page = resolve(entry.url, relativeTo: base).flatMap { LinkKind($0) == .audio ? $0 : nil }
    let published = (entry.datePublished ?? entry.dateModified).flatMap(FeedContents.date)
    let length: Duration? = attachment.durationInSeconds.flatMap { $0 > 0 ? Duration.seconds($0) : nil }
    let picture = resolve(entry.image, relativeTo: base) ?? resolve(entry.bannerImage, relativeTo: base)
    return Episode(title: title, link: page ?? enclosure, published: published, length: length, picture: picture)
  }

  private static func articleEpisode(from entry: Document.Entry, base: URL?) -> Episode? {
    guard let title = cleanedTitle(entry),
      let link = resolve(entry.url, relativeTo: base) ?? resolve(entry.externalUrl, relativeTo: base)
    else { return nil }
    let published = (entry.datePublished ?? entry.dateModified).flatMap(FeedContents.date)
    let picture =
      resolve(entry.image, relativeTo: base)
      ?? resolve(entry.bannerImage, relativeTo: base)
      ?? entry.contentHtml.flatMap { FeedDiscovery.firstImageURL(in: $0, at: link) }
    let rawSummary = entry.summary ?? entry.contentText ?? entry.contentHtml
    let summary = rawSummary.flatMap { FeedDiscovery.summary(from: $0, title: title) }
    return Episode(title: title, link: link, published: published, picture: picture, summary: summary)
  }

  private static func cleanedTitle(_ entry: Document.Entry) -> String? {
    let title = (entry.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return title.isEmpty ? nil : title
  }

  private static func isAudioAttachment(_ attachment: Document.Attachment) -> Bool {
    if let mime = attachment.mimeType?.lowercased() {
      if mime.hasPrefix("audio/") { return true }
      if mime.hasPrefix("image/") || mime.hasPrefix("video/") { return false }
    }
    return URL(string: attachment.url).map { LinkKind($0) == .audio } ?? false
  }

  private static func resolve(_ raw: String?, relativeTo base: URL?) -> URL? {
    guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
    let resolved = base.flatMap { URL(string: raw, relativeTo: $0)?.absoluteURL } ?? URL(string: raw)
    return resolved?.isWebLink == true ? resolved : nil
  }
}

extension UInt8 {
  fileprivate var isJSONWhitespace: Bool {
    self == 0x20 || self == 0x09 || self == 0x0A || self == 0x0D
  }
}
