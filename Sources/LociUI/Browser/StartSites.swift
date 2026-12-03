import Foundation

/// A site on the browser's start page: where it goes, and the name the reader gave it, if any.
struct StartSite: Hashable, Codable, Sendable {
  let address: URL
  var name: String?

  /// Whether the two lead to the same page, with or without `www.` and a trailing slash.
  func leads(to other: URL) -> Bool {
    Self.key(of: address) == Self.key(of: other)
  }

  static func key(of url: URL) -> String {
    let host = (url.host() ?? "").lowercased().replacing(/^www\./, with: "")
    var path = url.path()
    while path.hasSuffix("/") { path.removeLast() }
    return host + path + (url.query().map { "?" + $0 } ?? "")
  }
}

/// The sites the start page offers, in the reader's order: YouTube, Bilibili, Xiaoyuzhou and arXiv until the
/// reader changes them. Kept in this Mac's preferences, as the browser belongs to this Mac.
@MainActor
@Observable
final class StartSites {
  private(set) var all: [StartSite]
  @ObservationIgnored private let defaults: UserDefaults?

  static let key = "browser.startSites"
  static let given = [
    "https://www.youtube.com", "https://www.bilibili.com", "https://www.xiaoyuzhoufm.com", "https://arxiv.org",
  ]
  .compactMap { URL(string: $0).map { StartSite(address: $0) } }

  /// `defaults` keeps the sites between launches; without it they last as long as the window.
  init(defaults: UserDefaults? = nil) {
    self.defaults = defaults
    all =
      defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([StartSite].self, from: $0) } ?? Self.given
  }

  func has(_ url: URL) -> Bool {
    all.contains { $0.leads(to: url) }
  }

  /// Puts `url` last, named `name` when given; a site already there stays where it is.
  func add(_ url: URL, named name: String? = nil) {
    guard url.scheme == "https" || url.scheme == "http", !has(url) else { return }
    all.append(StartSite(address: url, name: Self.trimmed(name)))
    save()
  }

  func remove(_ url: URL) {
    all.removeAll { $0.leads(to: url) }
    save()
  }

  /// Names the site; an empty name gives it back the one it was born with.
  func rename(_ url: URL, to name: String) {
    guard let index = all.firstIndex(where: { $0.leads(to: url) }) else { return }
    all[index].name = Self.trimmed(name)
    save()
  }

  /// Puts `url` where `target` is, moving `target` and the sites after it along. A link that is not on the start
  /// page yet joins it there.
  func place(_ url: URL, at target: URL) {
    guard let to = all.firstIndex(where: { $0.leads(to: target) }) else { return }
    if let from = all.firstIndex(where: { $0.leads(to: url) }) {
      guard from != to else { return }
      all.insert(all.remove(at: from), at: to)
    } else if url.scheme == "https" || url.scheme == "http" {
      all.insert(StartSite(address: url), at: to)
    } else {
      return
    }
    save()
  }

  private func save() {
    guard let defaults, let data = try? JSONEncoder().encode(all) else { return }
    defaults.set(data, forKey: Self.key)
  }

  private static func trimmed(_ name: String?) -> String? {
    let text = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return text.isEmpty ? nil : text
  }
}
