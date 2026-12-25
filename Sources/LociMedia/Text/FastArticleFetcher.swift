import Foundation
import LociModel

/// L1 static HTTP GET fast path for ordinary articles: fetches HTML directly and checks in single-pass O(N) time
/// whether it already carries readable body text, letting `WebTextFetcher` skip live WebView navigation.
struct FastArticleFetcher: Sendable {
  let network: any Network
  private let timeout: TimeInterval

  init(network: any Network, timeout: TimeInterval = 8) {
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

  private static let challenges: [String] = [
    "cf-browser-verification", "challenge-platform", "<title>just a moment",
    "checking your browser", "enable javascript", "please turn javascript on",
    "you need to enable javascript", "attention required! | cloudflare",
  ]

  private static let skippedContainers: Set<String> = [
    "script", "style", "noscript", "template", "svg", "nav", "header", "footer",
  ]

  func fetch(at url: URL) async -> Result? {
    guard url.isWebLink, !Self.requiresLiveView(url), !Task.isCancelled else { return nil }
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.setValue(
      "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
      forHTTPHeaderField: "User-Agent")
    request.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
    request.setValue("en-US,en;q=0.9,zh-CN;q=0.8,zh;q=0.7", forHTTPHeaderField: "Accept-Language")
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

  /// Rejects anti-bot challenges, JS-only shells, and pages with too little visible body text using a zero-regex
  /// linear UTF-8 scanner that exits as soon as 400 content units are confirmed.
  static func hasStaticArticleBody(_ html: String) -> Bool {
    let headWindow = String(html.prefix(65_536)).lowercased()
    if challenges.contains(where: headWindow.contains) { return false }
    let bodySlice: Substring =
      if let start = html.range(of: "<body", options: .caseInsensitive) {
        html[start.lowerBound...]
      } else {
        html[...]
      }
    return visibleTextWeight(in: bodySlice, minimum: 400) >= 400
  }

  private static func visibleTextWeight(in html: Substring, minimum: Int) -> Int {
    let bytes = Array(html.utf8)
    let count = bytes.count
    var index = 0
    var weight = 0

    func lower(_ byte: UInt8) -> UInt8 {
      (byte >= 0x41 && byte <= 0x5A) ? (byte + 32) : byte
    }

    func isTagNameByte(_ byte: UInt8) -> Bool {
      let c = lower(byte)
      return (c >= 0x61 && c <= 0x7A) || (c >= 0x30 && c <= 0x39) || c == 0x2D
    }

    while index < count {
      let byte = bytes[index]
      if byte == 0x3C {
        if index + 3 < count, bytes[index + 1] == 0x21, bytes[index + 2] == 0x2D, bytes[index + 3] == 0x2D {
          index += 4
          while index + 2 < count {
            if bytes[index] == 0x2D, bytes[index + 1] == 0x2D, bytes[index + 2] == 0x3E {
              index += 3
              break
            }
            index += 1
          }
          continue
        }
        var cursor = index + 1
        let isClosing = cursor < count && bytes[cursor] == 0x2F
        if isClosing { cursor += 1 }
        let nameStart = cursor
        while cursor < count, isTagNameByte(bytes[cursor]) { cursor += 1 }
        let nameLength = cursor - nameStart
        var tagEnd = cursor
        while tagEnd < count, bytes[tagEnd] != 0x3E { tagEnd += 1 }
        let selfClosing = tagEnd > index && bytes[tagEnd - 1] == 0x2F
        index = min(count, tagEnd + 1)
        if !isClosing, !selfClosing, nameLength >= 3, nameLength <= 8 {
          let tagName = String(decoding: bytes[nameStart..<cursor].map(lower), as: UTF8.self)
          if skippedContainers.contains(tagName) {
            let needle = Array(("</" + tagName).utf8)
            while index + needle.count < count {
              if bytes[index] == 0x3C, bytes[index + 1] == 0x2F {
                var matched = true
                for offset in 2..<needle.count where lower(bytes[index + offset]) != needle[offset] {
                  matched = false
                  break
                }
                if matched, !isTagNameByte(bytes[index + needle.count]) {
                  index += needle.count
                  while index < count, bytes[index] != 0x3E { index += 1 }
                  index = min(count, index + 1)
                  break
                }
              }
              index += 1
            }
          }
        }
        continue
      }
      if byte == 0x26 {
        var semi = index + 1
        while semi < min(count, index + 12), bytes[semi] != 0x3B, bytes[semi] > 0x20 { semi += 1 }
        if semi < count, bytes[semi] == 0x3B {
          weight += 1
          if weight >= minimum { return weight }
          index = semi + 1
          continue
        }
      }
      if byte <= 0x20 {
        index += 1
        continue
      }
      if byte < 0x80 {
        weight += 1
        index += 1
      } else if (byte & 0xC0) == 0xC0 {
        weight += (byte >= 0xE3 && byte <= 0xEF) ? 2 : 1
        index += 1
      } else {
        index += 1
      }
      if weight >= minimum { return weight }
    }
    return weight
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
