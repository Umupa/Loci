import Foundation
import LociModel

/// L1 static HTTP GET fast path for ordinary articles: fetches HTML directly and checks whether it already
/// carries full readable body text, letting `WebTextFetcher` skip live WebView navigation and subresource loads.
struct FastArticleFetcher: Sendable {
  let network: any Network
  private let timeout: TimeInterval

  init(network: any Network, timeout: TimeInterval = 10) {
    self.network = network
    self.timeout = timeout
  }

  struct Result: Sendable, Equatable {
    let html: String
    let url: URL
  }

  /// Domains that rely on client-side rendering or browser login cookies, so they go straight to `WKWebView`.
  private static let liveOnlyDomains: Set<String> = [
    "x.com", "twitter.com", "notion.so", "notion.site", "feishu.cn", "larksuite.com", "yuque.com",
    "zhihu.com", "zhuanlan.zhihu.com", "medium.com", "mp.weixin.qq.com",
  ]

  func fetch(at url: URL) async -> Result? {
    guard url.isWebLink, !Self.requiresLiveView(url), !Task.isCancelled else { return nil }
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.setValue(
      "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
      forHTTPHeaderField: "User-Agent")
    request.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
    guard let (data, response) = try? await network.rawData(for: request),
      (200..<300).contains(response.statusCode),
      let mime = response.mimeType?.lowercased(), mime.contains("html"),
      !data.isEmpty, data.count <= 4 * 1024 * 1024
    else { return nil }
    let landed = response.url ?? url
    guard !PageReader.isSignInPage(landed, requested: url) else { return nil }
    let html = Self.decodeHTML(data, response: response)
    guard Self.hasStaticArticleBody(html) else { return nil }
    return Result(html: html, url: landed)
  }

  static func requiresLiveView(_ url: URL) -> Bool {
    guard let host = url.host()?.lowercased() else { return true }
    return liveOnlyDomains.contains { host == $0 || host.hasSuffix(".\($0)") }
  }

  /// Rejects anti-bot challenges, JS-only shells, and pages with too little stripped text.
  static func hasStaticArticleBody(_ html: String) -> Bool {
    let lower = html.lowercased()
    let challenges = [
      "cf-browser-verification", "challenge-platform", "<title>just a moment",
      "checking your browser", "enable javascript", "please turn javascript on",
      "you need to enable javascript", "attention required! | cloudflare",
    ]
    if challenges.contains(where: lower.contains) { return false }
    let bodyHTML: String
    if let start = html.range(of: "<body", options: .caseInsensitive) {
      bodyHTML = String(html[start.lowerBound...])
    } else {
      bodyHTML = html
    }
    let stripped =
      bodyHTML
      .replacing(/(?is)<(script|style|noscript|template|svg|nav|header|footer)\b[^>]*>.*?<\/\1>/, with: " ")
      .replacing(/<[^>]+>/, with: " ")
      .replacing(/\s+/, with: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return stripped.count >= 400
  }

  private static func decodeHTML(_ data: Data, response: HTTPURLResponse) -> String {
    if let name = response.textEncodingName {
      let cfEncoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
      if cfEncoding != kCFStringEncodingInvalidId {
        let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
        if let text = String(data: data, encoding: encoding) { return text }
      }
    }
    return String(decoding: data, as: UTF8.self)
  }
}
