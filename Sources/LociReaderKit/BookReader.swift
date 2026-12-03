import Foundation
import LociModel
import WebKit

/// Turns the pages of one book in a web view: a chapter at a time, set in columns a page wide, moved a page at a
/// time. Where the reader is is kept as a `BookSpot`, so it survives any change of size or setting.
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

  public func turn(_ step: Int) async {
    guard !busy else { return }
    if step > 0, page + 1 < pages {
      await go(page + 1)
    } else if step > 0, chapter + 1 < contents.chapters.count {
      await show(chapter: chapter + 1, page: 0)
    } else if step < 0, page > 0 {
      await go(page - 1)
    } else if step < 0, chapter > 0 {
      await show(chapter: chapter - 1, page: .max)
    }
    if step > 0, atEnd { finished() }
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
    await show(chapter: place.chapter) { pages in Int((place.within.value * Double(pages - 1)).rounded()) }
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
    pages = await arrange()
    let target = await page(of: spot) ?? min(page, pages - 1)
    await go(target, remember: false)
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
    await show(chapter: spot.chapter) { [weak self] _ in await self?.page(of: spot) ?? 0 }
  }

  private func show(chapter: Int, anchor: String?) async {
    await show(chapter: chapter) { [weak self] _ in
      guard let anchor else { return 0 }
      return await self?.number("loci.pageOfAnchor(\(Self.json(anchor)))") ?? 0
    }
  }

  private func show(chapter target: Int, page wanted: Int) async {
    await show(chapter: target) { pages in min(wanted, pages - 1) }
  }

  private func show(chapter target: Int, at pick: @MainActor (Int) async -> Int) async {
    guard contents.chapters.indices.contains(target), !busy else { return }
    busy = true
    defer { busy = false }
    if target != chapter || webView.url == nil {
      guard await load(target) else { return }
      chapter = target
    }
    pages = await arrange()
    await go(max(0, min(await pick(pages), pages - 1)))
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
    let call = "loci.layout(\(Self.json(style.css)), \(style.margin), \(Self.json(contents.language ?? "")))"
    _ = try? await webView.evaluateJavaScript(call)
    let pages = (try? await webView.callAsyncJavaScript("return await loci.ready()", contentWorld: .page)) as? Int
    return max(1, pages ?? 1)
  }

  private func go(_ target: Int, remember: Bool = true) async {
    page = target
    _ = try? await webView.evaluateJavaScript("loci.go(\(target))")
    if remember { await note() }
  }

  private func note() async {
    let found = (try? await webView.evaluateJavaScript("loci.spot()")) as? [String: Any]
    let node = (found?["node"] as? [Int]).flatMap { $0.isEmpty ? nil : $0 } ?? [0]
    let character = found?["character"] as? Int ?? 0
    guard let spot = try? BookSpot(chapter: chapter, node: node, character: character, share: share) else { return }
    self.spot = spot
    moved(spot)
  }

  private func page(of spot: BookSpot?) async -> Int? {
    guard let spot, spot.chapter == chapter else { return nil }
    return await number("loci.pageOf(\(Self.json(spot.node)), \(spot.character))")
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
    Task {
      if let turn { await self.turn(turn) }
      if let link { await self.follow(link) }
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

/// How a book's pages are set: the style sheet laid over its chapters, the margin beside the text, and how wide
/// the page is. Each reader makes its own from its settings and its colors.
public struct BookPageStyle: Hashable, Sendable {
  public let css: String
  public let margin: Double
  public let width: Double
  public let columns: Int

  /// Two pages side by side once a page is wide enough for two comfortable columns.
  public static let twoPagesFrom = 960.0
  /// The room above and below the text.
  public static let top = 56.0

  /// The colors of a page, as `#RRGGBB`, for light or dark.
  public struct Paint: Hashable, Sendable {
    public let paper: String
    public let ink: String
    public let muted: String
    public let well: String
    public let dark: Bool

    public init(paper: String, ink: String, muted: String, well: String, dark: Bool) {
      self.paper = paper
      self.ink = ink
      self.muted = muted
      self.well = well
      self.dark = dark
    }
  }

  /// A page `width` wide, in `face` at `size` with `lineHeight`, in a reader's own paint; one column of it keeps
  /// `margin` beside its text.
  public init(paint: Paint, face: String, size: Int, lineHeight: Double, width: Double, margin single: Double = 48) {
    let columns = width >= Self.twoPagesFrom ? 2 : 1
    let margin: Double = columns == 2 ? 72 : single
    self.columns = columns
    self.margin = margin
    self.width = width
    css = """
        :root { color-scheme: \(paint.dark ? "dark" : "light"); }
        html { height: 100vh; overflow: hidden; background: \(paint.paper) !important; }
        body { background: \(paint.paper) !important; color: \(paint.ink) !important; margin: 0 !important;
          height: calc(100vh - \(Self.top * 2)px) !important; padding: \(Self.top)px \(margin)px !important;
          box-sizing: content-box !important; column-count: \(columns) !important; column-gap: \(margin * 2)px !important;
          column-fill: auto !important; font-size: \(size)px !important;
          line-height: \(lineHeight) !important; -webkit-font-smoothing: antialiased;
          hanging-punctuation: allow-end; overflow-wrap: break-word; }
        body * { background: transparent !important; color: inherit !important; border-color: \(paint.muted)55 !important;
          max-width: 100%; }
        body, body * { font-family: \(face) !important; }
        p { margin: 0 0 0.6em 0 !important; }
        :lang(zh) p, :lang(ja) p { text-align: justify !important; text-indent: 2em; }
        h1, h2, h3, h4, h5, h6 { font-weight: 600 !important; line-height: 1.35 !important; margin: 1.2em 0 0.8em !important;
          text-indent: 0 !important; break-after: avoid; }
        h1 { font-size: 1.6em !important; } h2 { font-size: 1.35em !important; } h3 { font-size: 1.15em !important; }
        img, svg { max-width: 100% !important; max-height: calc(100vh - \(Self.top * 2 + 8)px) !important;
          height: auto !important; object-fit: contain; break-inside: avoid; }
        img { background: #FCFBF8 !important; border-radius: 3px; }
        pre, code, kbd, tt, pre * { font-family: ui-monospace, "SF Mono", Menlo, monospace !important; }
        pre, code, kbd, tt { font-size: 0.82em !important; }
        pre { background: \(paint.well) !important; padding: 12px 14px !important; border-radius: 8px; white-space: pre-wrap;
          text-indent: 0 !important; line-height: 1.5 !important; }
        table { border-collapse: collapse; break-inside: avoid; }
        th, td { padding: 4px 8px; text-indent: 0 !important; }
        blockquote { margin: 1em 0 !important; padding-left: 1em !important; border-left: 2px solid \(paint.muted)88 !important; }
        a { color: inherit !important; text-decoration-color: \(paint.muted) !important; }
        sup, sub { line-height: 0 !important; }
        hr { border: 0 !important; border-top: 1px solid \(paint.muted)66 !important; }
      """
  }
}
