import Foundation
import LociModel
import WebKit

/// Shows one book in a web view a chapter at a time: set in columns a page wide and turned a page at a time, or
/// set as one column that scrolls. Where the reader is is kept as a `BookSpot`, so it survives any change of size or setting.
@MainActor
@Observable
public final class BookReader: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
  public let item: EntityID
  public let contents: BookContents
  public let webView: WKWebView
  public private(set) var chapter = 0
  public private(set) var page = 0
  public private(set) var pages = 1
  /// Where a link inside the book was followed from, for going back to it.
  public private(set) var back: BookSpot?
  /// The place the page shows now; it is what is restored after the layout changes.
  public private(set) var spot: BookSpot?
  public private(set) var style: BookPageStyle
  @ObservationIgnored public let files: BookFiles
  @ObservationIgnored public var moved: (BookSpot) -> Void = { _ in }
  @ObservationIgnored public var finished: () -> Void = {}
  @ObservationIgnored public var openLink: (URL) -> Void = { _ in }
  @ObservationIgnored private var loading: CheckedContinuation<Bool, Never>?
  @ObservationIgnored private var busy = false

  private enum Placement {
    case page(Int)
    case end
    case share(Double)
    case spot(BookSpot, fallbackPage: Int)
    case anchor(String)

    var script: String {
      switch self {
      case .page(let target):
        "loci.go(Math.min(\(target), pages - 1))"
      case .end:
        "loci.go(pages - 1)"
      case .share(let within):
        "loci.go(Math.round(\(within) * (pages - 1)))"
      case .spot(let spot, let fallback):
        "loci.reveal(\(BookReader.json(spot.node)), \(spot.character)) ?? loci.go(Math.min(\(fallback), pages - 1))"
      case .anchor(let id):
        "loci.revealAnchor(\(BookReader.json(id))) ?? loci.go(0)"
      }
    }
  }

  private struct LayoutResult {
    let broken: Bool
    let pages: Int
    let page: Int
    let spot: [String: Any]?
  }

  public init(item: EntityID, contents: BookContents, files: BookFiles, style: BookPageStyle) {
    self.item = item
    self.contents = contents
    self.files = files
    self.style = style
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.setURLSchemeHandler(files, forURLScheme: BookFiles.scheme)
    if let source = BookFiles.pagerScript {
      configuration.userContentController.addUserScript(
        WKUserScript(source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    }
    webView = WKWebView(
      frame: CGRect(x: 0, y: 0, width: style.width, height: 600), configuration: configuration)
    super.init()
    configuration.userContentController.add(WeakHandler(self), name: "book")
    webView.navigationDelegate = self
  }

  /// How far into the whole book the page is.
  public var share: Fraction {
    contents.share(chapter: chapter, within: pages > 1 ? Double(page) / Double(pages - 1) : 0)
  }

  public var atEnd: Bool { chapter == contents.chapters.count - 1 && page == pages - 1 }

  public func open(at spot: BookSpot?) async {
    guard let spot, contents.chapters.indices.contains(spot.chapter) else {
      await show(chapter: 0, page: 0)
      return
    }
    await show(spot)
  }

  /// Moves on by a page, or by a screen when the book scrolls; past a chapter's edge into the next or the last.
  public func turn(_ step: Int) async {
    guard !busy else { return }
    if style.scrolls {
      if (try? await webView.evaluateJavaScript("loci.glide(\(step))")) as? Bool == true { return }
      await leaveChapter(step)
    } else if step > 0, page + 1 < pages {
      await go(page + 1)
    } else if step < 0, page > 0 {
      await go(page - 1)
    } else {
      await leaveChapter(step)
    }
    if step > 0, atEnd { finished() }
  }

  private func leaveChapter(_ step: Int) async {
    if step > 0, chapter + 1 < contents.chapters.count {
      await show(chapter: chapter + 1, at: .page(0))
    } else if step < 0, chapter > 0 {
      await show(chapter: chapter - 1, at: .end)
    }
  }

  private func settled() async {
    guard style.scrolls, !busy, loading == nil else { return }
    let raw =
      (try? await webView.callAsyncJavaScript(
        "return { page: loci.at(), spot: loci.spot() };", contentWorld: .page)) as? [String: Any]
    if let at = (raw?["page"] as? NSNumber)?.intValue {
      page = max(0, min(at, pages - 1))
    }
    record(found: raw?["spot"] as? [String: Any])
    if atEnd { finished() }
  }

  /// Opens the table of contents' entry: its chapter, at its anchor when it has one.
  public func show(_ entry: BookContents.Entry) async {
    back = nil
    await show(chapter: entry.chapter, anchor: entry.anchor)
  }

  /// Jumps to a share of the whole book, as the progress bar is let go.
  public func show(share: Fraction) async {
    guard let place = contents.place(of: share) else { return }
    back = nil
    await show(chapter: place.chapter, at: .share(place.within.value))
  }

  public func goBack() async {
    guard let back else { return }
    self.back = nil
    await show(back)
  }

  public func relayout(_ style: BookPageStyle) async {
    guard style != self.style else { return }
    self.style = style
    guard !busy, loading == nil else { return }
    busy = true
    defer { busy = false }
    while true {
      let applied = self.style
      let placement: Placement =
        if let spot, spot.chapter == chapter {
          .spot(spot, fallbackPage: page)
        } else {
          .page(page)
        }
      let result = await arrangeAndPlace(placement, checkBroken: false, remember: false)
      pages = result.pages
      page = result.page
      guard self.style != applied else { return }
    }
  }

  public func follow(_ url: URL) async {
    guard let place = BookFiles.place(of: url) else {
      if url.scheme == "http" || url.scheme == "https" || url.scheme == "mailto" { openLink(url) }
      return
    }
    guard let target = contents.chapters.firstIndex(where: { $0.path == place.path }) else { return }
    back = spot
    await show(chapter: target, anchor: place.anchor)
  }

  private func show(_ spot: BookSpot) async {
    await show(chapter: spot.chapter, at: .spot(spot, fallbackPage: 0))
  }

  private func show(chapter: Int, anchor: String?) async {
    await show(chapter: chapter, at: anchor.map { .anchor($0) } ?? .page(0))
  }

  private func show(chapter target: Int, page wanted: Int) async {
    await show(chapter: target, at: wanted == .max ? .end : .page(wanted))
  }

  /// Opens a chapter, lays it out, moves to `placement`, and captures the resulting `BookSpot` in a single JS IPC.
  private func show(chapter target: Int, at placement: Placement) async {
    guard contents.chapters.indices.contains(target), !busy else { return }
    busy = true
    defer { busy = false }
    let needsLoad = target != chapter || webView.url == nil
    if needsLoad {
      let path = contents.chapters[target].path
      guard let url = BookFiles.url(of: path), await navigate(to: url) else { return }
      chapter = target
    }
    var result = await arrangeAndPlace(placement, checkBroken: needsLoad, remember: true)
    if result.broken,
      let html = BookFiles.url(of: contents.chapters[target].path, asHTML: true),
      await navigate(to: html)
    {
      result = await arrangeAndPlace(placement, checkBroken: false, remember: true)
    }
    pages = result.pages
    page = result.page
    record(found: result.spot)
    if contents.chapters.indices.contains(target + 1) { files.prefetch(contents.chapters[target + 1].path) }
  }

  private func navigate(to url: URL) async -> Bool {
    loading?.resume(returning: false)
    return await withCheckedContinuation { continuation in
      loading = continuation
      webView.load(URLRequest(url: url))
    }
  }

  private func arrangeAndPlace(
    _ placement: Placement, checkBroken: Bool, remember: Bool
  ) async -> LayoutResult {
    let script = """
      if (checkBroken && loci.broken()) return { broken: true };
      loci.layout(css, margin, language, scrolls);
      const pages = Math.max(1, await loci.ready());
      const rawPage = \(placement.script);
      const page = Math.max(0, Math.min(typeof rawPage === 'number' ? rawPage : 0, pages - 1));
      const spot = remember ? loci.spot() : null;
      return { broken: false, pages, page, spot };
      """
    let arguments: [String: Any] = [
      "checkBroken": checkBroken,
      "css": style.css,
      "margin": style.margin,
      "language": contents.language ?? "",
      "scrolls": style.scrolls,
      "remember": remember,
    ]
    let raw =
      (try? await webView.callAsyncJavaScript(script, arguments: arguments, contentWorld: .page))
      as? [String: Any]
    let broken = raw?["broken"] as? Bool ?? false
    let pages = max(1, (raw?["pages"] as? NSNumber)?.intValue ?? 1)
    let page = max(0, min((raw?["page"] as? NSNumber)?.intValue ?? 0, pages - 1))
    return LayoutResult(broken: broken, pages: pages, page: page, spot: raw?["spot"] as? [String: Any])
  }

  private func go(_ target: Int) async {
    let script = """
      const rawPage = loci.go(target);
      const page = Math.max(0, Math.min(typeof rawPage === 'number' ? rawPage : 0, pages - 1));
      return { page, spot: loci.spot() };
      """
    let raw =
      (try? await webView.callAsyncJavaScript(
        script, arguments: ["target": target, "pages": pages], contentWorld: .page)) as? [String: Any]
    page = max(0, min((raw?["page"] as? NSNumber)?.intValue ?? target, pages - 1))
    record(found: raw?["spot"] as? [String: Any])
  }

  private func record(found: [String: Any]?) {
    let node = (found?["node"] as? [NSNumber]).map { $0.map(\.intValue) }.flatMap { $0.isEmpty ? nil : $0 } ?? [0]
    let character = (found?["character"] as? NSNumber)?.intValue ?? 0
    guard let spot = try? BookSpot(chapter: chapter, node: node, character: character, share: share) else { return }
    self.spot = spot
    moved(spot)
  }

  nonisolated static func json(_ value: some Encodable) -> String {
    (try? JSONEncoder().encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
  }

  public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(true) }

  public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
    finish(false)
  }

  public func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error
  ) {
    finish(false)
  }

  public func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async
    -> WKNavigationActionPolicy
  {
    guard let url = action.request.url else { return .cancel }
    if action.navigationType == .linkActivated {
      await follow(url)
      return .cancel
    }
    return url.scheme == BookFiles.scheme ? .allow : .cancel
  }

  private func finish(_ result: Bool) {
    let waiting = loading
    loading = nil
    waiting?.resume(returning: result)
  }

  public func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    let body = message.body as? [String: Any]
    let turn = body?["turn"] as? Int
    let link = (body?["link"] as? String).flatMap(URL.init(string:))
    let scrolled = body?["scrolled"] != nil
    Task {
      if let turn { await self.turn(turn) }
      if let link { await self.follow(link) }
      if scrolled { await self.settled() }
    }
  }
}

/// Holds the reader weakly, so the web view's script handler does not keep it alive.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
  weak var target: (any WKScriptMessageHandler)?

  init(_ target: any WKScriptMessageHandler) {
    self.target = target
  }

  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    target?.userContentController(controller, didReceive: message)
  }
}
