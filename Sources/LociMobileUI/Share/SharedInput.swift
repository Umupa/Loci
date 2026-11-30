import Foundation

/// The link taken from what another app shared, and a title to show it by.
public struct SharedInput: Hashable, Sendable {
  public let url: URL
  public let title: String?

  public init(url: URL, title: String?) {
    self.url = url
    self.title = title
  }

  /// The first web link shared, otherwise the first one in the shared text. The title is the shared item's own,
  /// otherwise the words before the link in the text; blank is none. `nil` when nothing shared has a web link.
  public static func link(urls: [URL], texts: [String], title: String?) -> SharedInput? {
    let named = title.flatMap(trimmed)
    if let url = urls.first(where: isWeb) { return SharedInput(url: url, title: named) }
    for text in texts {
      guard let (url, range) = firstWebLink(in: text) else { continue }
      return SharedInput(url: url, title: named ?? trimmed(String(text[..<range.lowerBound])))
    }
    return nil
  }

  static func isWeb(_ url: URL) -> Bool {
    ["http", "https"].contains(url.scheme?.lowercased() ?? "")
  }

  private static func firstWebLink(in text: String) -> (URL, Range<String.Index>)? {
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
      return nil
    }
    for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
      guard let url = match.url, isWeb(url), let range = Range(match.range, in: text) else { continue }
      return (url, range)
    }
    return nil
  }

  private static func trimmed(_ text: String) -> String? {
    let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return words.isEmpty ? nil : words
  }
}
