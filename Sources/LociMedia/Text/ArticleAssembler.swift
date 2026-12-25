import Foundation
import LociModel

/// Turns what defuddle found on a page into an article that reads offline: the images it shows are fetched
/// and the text points at them as `images/<name>`.
public struct ArticleAssembler: Sendable {
  let network: any Network
  private let retryDelay: Duration

  public static let imageFolder = "images"
  public static let maxConcurrentImages = 16
  public static let imageTimeout: TimeInterval = 5

  public init(network: any Network, retryDelay: Duration = .milliseconds(500)) {
    self.network = network
    self.retryDelay = retryDelay
  }

  func article(from extraction: Extraction, at page: URL) async throws(FetchError) -> FetchedArticle {
    let draft = try articleTextOnly(from: extraction, at: page)
    let (markdown, fetched) = await localizingImages(in: draft.markdown, from: page)
    let images = draft.images + fetched.filter { file in !draft.images.contains { $0.name == file.name } }
    return FetchedArticle(
      title: draft.title, authors: draft.authors, site: draft.site, published: draft.published,
      language: draft.language, markdown: markdown, images: images)
  }

  /// Assembles the article text and inline SVG drawings immediately without blocking on remote images.
  func articleTextOnly(from extraction: Extraction, at page: URL) throws(FetchError) -> FetchedArticle {
    let body = extraction.markdown.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !body.isEmpty else { throw FetchError(reason: "The page has no text to read.", cause: .noArticleText) }
    let (drawnText, drawn) = Self.keepingDrawings(in: body)
    return FetchedArticle(
      title: Self.title(of: extraction, at: page), authors: Self.authors(extraction.author),
      site: Self.nonEmpty(extraction.site), published: Self.date(extraction.published),
      language: Self.language(extraction.language), markdown: drawnText, images: drawn)
  }

  /// Fetches each remote image once with bounded concurrency, per-image timeout and size cap. An image that
  /// cannot be fetched keeps its remote address, so one missing picture does not cost the whole article.
  public func localizingImages(in markdown: String, from page: URL) async -> (String, [FetchedFile]) {
    var addresses: [String: URL] = [:]
    var order: [String] = []
    for address in Self.imageAddresses(in: markdown) where !address.hasPrefix("\(Self.imageFolder)/") {
      if addresses[address] == nil, let url = URL(string: address, relativeTo: page)?.absoluteURL, url.isWebLink {
        addresses[address] = url
        order.append(address)
      }
    }
    guard !order.isEmpty else { return (markdown, []) }
    let fetched = await withTaskGroup(of: (String, FetchedFile?).self) { group in
      var iterator = order.makeIterator()
      for _ in 0..<min(Self.maxConcurrentImages, order.count) {
        if let address = iterator.next(), let url = addresses[address] {
          group.addTask { (address, await image(at: url, referer: page)) }
        }
      }
      var fetched: [String: FetchedFile] = [:]
      for await (address, file) in group {
        if let file { fetched[address] = file }
        if let nextAddress = iterator.next(), let nextURL = addresses[nextAddress] {
          group.addTask { (nextAddress, await image(at: nextURL, referer: page)) }
        }
      }
      return fetched
    }
    var files: [FetchedFile] = []
    for file in fetched.values.sorted(by: { $0.name < $1.name }) where !files.contains(where: { $0.name == file.name })
    {
      files.append(file)
    }
    let local = fetched.mapValues(\.name)
    func rewritten(_ address: Substring) -> String? { local[String(address)].map { "\(Self.imageFolder)/\($0)" } }
    let result = markdown.replacing(Self.markdownImage) { match in
      guard let name = rewritten(match.output.1) else { return String(match.output.0) }
      return String(match.output.0).replacing(String(match.output.1), with: name, maxReplacements: 1)
    }.replacing(Self.imageTag) { match in
      let quote = String(match.output.1)
      let address = match.output.2
      guard let name = rewritten(address) else { return String(match.output.0) }
      return String(match.output.0).replacing(
        "src=\(quote)\(address)\(quote)", with: "src=\(quote)\(name)\(quote)")
    }
    return (result, files)
  }

  /// Diagrams the page drew itself arrive as SVG in the text; each is stored as a picture of its own.
  static func keepingDrawings(in markdown: String) -> (String, [FetchedFile]) {
    var files: [FetchedFile] = []
    let text = markdown.replacing(drawing) { match in
      guard let data = Data(base64Encoded: String(match.output.2)) else { return String(match.output.0) }
      let name = digest(of: String(match.output.2)) + ".svg"
      if !files.contains(where: { $0.name == name }) { files.append(FetchedFile(name: name, data: data)) }
      return "![\(match.output.1)](\(imageFolder)/\(name))"
    }
    return (text, files)
  }

  private static var drawing: Regex<(Substring, Substring, Substring)> {
    /!\[([^\]]*)\]\(\s*<?data:image\/svg\+xml;base64,([A-Za-z0-9+\/=]+)>?\s*\)/
  }

  private func image(at url: URL, referer: URL) async -> FetchedFile? {
    var request = URLRequest(url: url, timeoutInterval: Self.imageTimeout)
    request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
    request.setValue("image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
    for attempt in 0..<2 {
      if Task.isCancelled { return nil }
      guard let (data, response) = try? await network.rawData(for: request) else { return nil }
      if (response.statusCode == 429 || response.statusCode == 503) && attempt == 0 {
        try? await Task.sleep(for: retryDelay)
        continue
      }
      guard (200..<300).contains(response.statusCode),
        !data.isEmpty, data.count <= WebPictureReader.largestPicture,
        let type = response.mimeType, type.hasPrefix("image/")
      else { return nil }
      return FetchedFile(name: Self.fileName(for: url, type: type), data: data)
    }
    return nil
  }

  private static var markdownImage: Regex<(Substring, Substring)> {
    /!\[[^\]]*\]\(\s*<?([^)\s>]+)>?(?:\s+"[^"]*")?\s*\)/
  }
  private static var imageTag: Regex<(Substring, Substring, Substring)> { /<img[^>]*?\ssrc=(["'])([^"']+)\1/ }

  /// The addresses of the images in Markdown image syntax and in `<img>` tags, in order of appearance.
  public static func imageAddresses(in markdown: String) -> [String] {
    let markdownImages = markdown.matches(of: markdownImage)
      .map { (String($0.output.1), $0.range.lowerBound) }
    let tags = markdown.matches(of: imageTag).map { (String($0.output.2), $0.range.lowerBound) }
    return (markdownImages + tags).sorted { $0.1 < $1.1 }.map(\.0).filter { !$0.hasPrefix("data:") }
  }

  /// A name that is the same for the same address, so an image linked twice is stored once.
  static func fileName(for url: URL, type: String) -> String {
    digest(of: url.absoluteString) + "." + fileExtension(for: url, type: type)
  }

  private static func digest(of text: String) -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in text.utf8 {
      hash ^= UInt64(byte)
      hash = hash &* 0x0100_0000_01b3
    }
    let digits = String(hash, radix: 16)
    return String(repeating: "0", count: 16 - digits.count) + digits
  }

  private static func fileExtension(for url: URL, type: String) -> String {
    let subtype = type.dropFirst("image/".count).split(separator: ";").first.map(String.init) ?? ""
    switch subtype.lowercased() {
    case "jpeg", "jpg", "pjpeg": return "jpg"
    case "png", "gif", "webp", "avif", "bmp", "tiff", "heic": return subtype.lowercased()
    case "svg+xml": return "svg"
    case "x-icon", "vnd.microsoft.icon": return "ico"
    default:
      let fromPath = url.pathExtension.lowercased()
      return fromPath.isEmpty || fromPath.count > 5 ? "img" : fromPath
    }
  }

  static func title(of extraction: Extraction, at page: URL) -> String {
    nonEmpty(extraction.title) ?? nonEmpty(extraction.domain) ?? page.host() ?? page.absoluteString
  }

  /// Bylines name several people with commas, `and` or `、`.
  static func authors(_ byline: String) -> [String] {
    byline.split(separator: /\s*(?:,|;|、|，|\band\b|&)\s*/).map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
  }

  /// A full ISO 8601 moment, or a day alone; anything else is not a date to trust.
  static func date(_ text: String) -> Date? {
    let text = text.trimmingCharacters(in: .whitespaces)
    if let moment = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text) { return moment }
    if let moment = try? Date.ISO8601FormatStyle().parse(text) { return moment }
    guard let day = text.prefixMatch(of: /(\d{4})-(\d\d)-(\d\d)/) else { return nil }
    return try? Date.ISO8601FormatStyle().parse("\(day.1)-\(day.2)-\(day.3)T00:00:00Z")
  }

  /// A BCP 47 tag as an item takes it; a page's `en_US` is read as `en-US`.
  static func language(_ text: String) -> String? {
    let tag = text.trimmingCharacters(in: .whitespaces).replacing("_", with: "-")
    return tag.wholeMatch(of: /[A-Za-z]{2,3}(-[A-Za-z0-9]{1,8})*/) == nil ? nil : tag
  }

  private static func nonEmpty(_ text: String) -> String? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
