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
  @ObservationIgnored private var loadedAsHTML = false
  @ObservationIgnored private var busy = false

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
      await show(chapter: chapter + 1, page: 0)
    } else if step < 0, chapter > 0 {
      await show(chapter: chapter - 1, page: .max)
    }
  }

  private func settled() async {
    guard style.scrolls, !busy, loading == nil else { return }
    page = await number("loci.at()") ?? page
    await note()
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
    await show(chapter: place.chapter) { pages in "loci.go(\(Int((place.within.value * Double(pages - 1)).rounded())))"
    }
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
      pages = await arrange()
      let start = "loci.go(\(min(page, pages - 1)))"
      await place(spot.map { $0.chapter == chapter ? Self.reveal($0, or: start) : start } ?? start, remember: false)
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
    await show(chapter: spot.chapter) { _ in Self.reveal(spot, or: "loci.go(0)") }
  }

  private func show(chapter: Int, anchor: String?) async {
    await show(chapter: chapter) { _ in
      anchor.map { "loci.revealAnchor(\(Self.json($0))) ?? loci.go(0)" } ?? "loci.go(0)"
    }
  }

  private func show(chapter target: Int, page wanted: Int) async {
    await show(chapter: target) { pages in "loci.go(\(min(wanted, pages - 1)))" }
  }

  /// Opens a chapter, lays it out and runs `place`, the script that puts the reader where they go and answers
  /// with the page that is.
  private func show(chapter target: Int, at place: (Int) -> String) async {
    guard contents.chapters.indices.contains(target), !busy else { return }
    busy = true
    defer { busy = false }
    if target != chapter || webView.url == nil {
      guard await load(target) else { return }
      chapter = target
    }
    pages = await arrange()
    await self.place(place(pages))
    if contents.chapters.indices.contains(target + 1) { files.prefetch(contents.chapters[target + 1].path) }
  }

  private func load(_ target: Int) async -> Bool {
    let path = contents.chapters[target].path
    guard let url = BookFiles.url(of: path), await navigate(to: url) else { return false }
    if await (try? webView.evaluateJavaScript("loci.broken()")) as? Bool == true,
      let html = BookFiles.url(of: path, asHTML: true)
    {
      return await navigate(to: html)
    }
    return true
  }

  private func navigate(to url: URL) async -> Bool {
    loading?.resume(returning: false)
    return await withCheckedContinuation { continuation in
      loading = continuation
      webView.load(URLRequest(url: url))
    }
  }

  private func arrange() async -> Int {
    let call =
      "loci.layout(\(Self.json(style.css)), \(style.margin), \(Self.json(contents.language ?? "")), \(style.scrolls))"
    _ = try? await webView.evaluateJavaScript(call)
    let pages = (try? await webView.callAsyncJavaScript("return await loci.ready()", contentWorld: .page)) as? Int
    return max(1, pages ?? 1)
  }

  private func go(_ target: Int) async {
    await place("loci.go(\(target))")
  }

  private func place(_ script: String, remember: Bool = true) async {
    page = max(0, min(await number(script) ?? 0, pages - 1))
    if remember { await note() }
  }

  static func reveal(_ spot: BookSpot, or fallback: String) -> String {
    "loci.reveal(\(json(spot.node)), \(spot.character)) ?? \(fallback)"
  }

  private func note() async {
    let found = (try? await webView.evaluateJavaScript("loci.spot()")) as? [String: Any]
    let node = (found?["node"] as? [Int]).flatMap { $0.isEmpty ? nil : $0 } ?? [0]
    let character = found?["character"] as? Int ?? 0
    guard let spot = try? BookSpot(chapter: chapter, node: node, character: character, share: share) else { return }
    self.spot = spot
    moved(spot)
  }

  private func number(_ script: String) async -> Int? {
    (try? await webView.evaluateJavaScript(script)) as? Int
  }

  static func json(_ value: some Encodable) -> String {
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
