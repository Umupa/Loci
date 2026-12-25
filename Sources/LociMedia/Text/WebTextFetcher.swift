import Foundation
import LociModel
import WebKit

/// The app's `TextFetching`: tries a static HTTP GET fast path for ordinary articles first, returning metadata
/// immediately without booting a WebView and extracting text through a warm reusable `DOMParser` context, falling
/// back to a live signed-in web view when JavaScript rendering or sign-in cookies are needed.
public struct WebTextFetcher: TextFetching {
  private let network: any Network
  private let timeout: Duration

  /// `timeout` bounds loading and reading a page; images are fetched after it.
  public init(network: any Network, timeout: Duration = .seconds(15)) {
    self.network = network
    self.timeout = timeout
  }

  public func article(at url: URL, html: String? = nil) async throws(FetchError) -> FetchedArticle {
    let draft = try await articlePage(at: url, html: html).article()
    let assembler = ArticleAssembler(network: network)
    let (markdown, fetched) = await assembler.localizingImages(in: draft.markdown, from: url)
    let images = draft.images + fetched.filter { file in !draft.images.contains { $0.name == file.name } }
    return FetchedArticle(
      title: draft.title, authors: draft.authors, site: draft.site, published: draft.published,
      language: draft.language, markdown: markdown, images: images)
  }

  public func articlePage(at url: URL, html: String?) async throws(FetchError) -> ArticlePage {
    let assembler = ArticleAssembler(network: network)
    let timeout = timeout
    if let html {
      return staticArticlePage(html: html, at: url, originalURL: url, assembler: assembler, timeout: timeout)
    }
    if let fast = await FastArticleFetcher(network: network).fetch(at: url) {
      return staticArticlePage(html: fast.html, at: fast.url, originalURL: url, assembler: assembler, timeout: timeout)
    }
    let reader = try await PageReader.open(.url(url), timeout: timeout, as: .signedIn)
    let address = await reader.address
    let head = await reader.head()
    return ArticlePage(
      preview: PageMeta.preview(html: head, at: address), coverImages: PageMeta.coverImages(html: head, at: address)
    ) { () async throws(FetchError) in
      try assembler.articleTextOnly(from: await reader.extract(), at: address)
    }
  }

  public func paper(at url: URL) async throws(FetchError) -> FetchedPaper {
    try await PaperFetcher(network: network).paper(at: url)
  }

  private func staticArticlePage(
    html: String, at address: URL, originalURL: URL, assembler: ArticleAssembler, timeout: Duration
  ) -> ArticlePage {
    ArticlePage(
      preview: PageMeta.preview(html: html, at: address),
      coverImages: PageMeta.coverImages(html: html, at: address)
    ) { () async throws(FetchError) in
      do throws(FetchError) {
        let extraction = try await InertHTMLReader.extract(
          html: html, base: address, preferCompleteText: false, keepsDrawings: true, timeout: timeout)
        return try assembler.articleTextOnly(from: extraction, at: address)
      } catch {
        guard !Task.isCancelled else { throw error }
        let liveReader = try await PageReader.open(.url(originalURL), timeout: timeout, as: .signedIn)
        let liveAddress = await liveReader.address
        return try assembler.articleTextOnly(from: await liveReader.extract(), at: liveAddress)
      }
    }
  }
}

/// Pre-warmed, non-persistent `WKWebView` host that runs `DOMParser` + `lociTidy` + `Defuddle` on static HTML
/// strings without spawning a new `WebContent` process or re-compiling `defuddle.js` per article.
@MainActor
final class InertHTMLReader: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
  private static let readyName = "lociInertReady"
  private static var shared: InertHTMLReader?
  private static var warming: Task<InertHTMLReader, any Error>?

  private let webView: WKWebView
  private var readyContinuation: CheckedContinuation<Result<Void, FetchError>, Never>?

  private override init() {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.mediaTypesRequiringUserActionForPlayback = .all
    webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1280, height: 900), configuration: configuration)
    super.init()
    webView.navigationDelegate = self
  }

  static func extract(
    html: String, base: URL, preferCompleteText: Bool, keepsDrawings: Bool, timeout: Duration
  ) async throws(FetchError) -> Extraction {
    for attempt in 0..<2 {
      let host = try await instance(timeout: timeout)
      do {
        return try await host.runExtraction(
          html: html, base: base, preferCompleteText: preferCompleteText, keepsDrawings: keepsDrawings)
      } catch {
        if shared === host { shared = nil }
        if attempt == 1 || Task.isCancelled { throw error }
      }
    }
    throw FetchError(reason: "The page's text could not be read.")
  }

  private static func instance(timeout: Duration) async throws(FetchError) -> InertHTMLReader {
    if let shared { return shared }
    if let warming {
      do {
        return try await warming.value
      } catch let fetchError as FetchError {
        throw fetchError
      } catch {
        throw FetchError(reason: error.localizedDescription)
      }
    }
    let defuddleScript = try PageReader.defuddle()
    let task = Task { @MainActor () throws -> InertHTMLReader in
      let reader = InertHTMLReader()
      try await reader.prepare(defuddleScript: defuddleScript, timeout: timeout)
      shared = reader
      warming = nil
      return reader
    }
    warming = task
    do {
      return try await task.value
    } catch let fetchError as FetchError {
      warming = nil
      throw fetchError
    } catch {
      warming = nil
      throw FetchError(reason: error.localizedDescription)
    }
  }

  private func prepare(defuddleScript: String, timeout: Duration) async throws(FetchError) {
    let controller = webView.configuration.userContentController
    controller.addUserScript(
      WKUserScript(
        source: defuddleScript + "\n" + PageTidying.script
          + "\nwebkit.messageHandlers.\(Self.readyName).postMessage(null);",
        injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: PageReader.world))
    controller.add(self, contentWorld: PageReader.world, name: Self.readyName)
    defer { controller.removeAllScriptMessageHandlers() }
    let timer = Task { @MainActor [weak self] in
      try await Task.sleep(for: timeout)
      self?.finishPrepare(.failure(FetchError(reason: "The page took too long to load.", cause: .network)))
    }
    defer { timer.cancel() }
    let loaded = await withCheckedContinuation { (continuation: CheckedContinuation<Result<Void, FetchError>, Never>) in
      readyContinuation = continuation
      webView.loadHTMLString("<!doctype html><html><head></head><body></body></html>", baseURL: nil)
    }
    try loaded.get()
  }

  private func runExtraction(
    html: String, base: URL, preferCompleteText: Bool, keepsDrawings: Bool
  ) async throws(FetchError) -> Extraction {
    let arguments: [String: Any] = [
      "html": html,
      "base": base.absoluteString,
      "preferCompleteText": preferCompleteText,
      "keepsDrawings": keepsDrawings,
    ]
    let reply: Any?
    do {
      reply = try await webView.callAsyncJavaScript(
        PageReader.extraction, arguments: arguments, contentWorld: PageReader.world)
    } catch {
      throw FetchError(reason: "The page's text could not be read: \(error.localizedDescription)")
    }
    guard let json = reply as? String,
      let extraction = try? JSONDecoder().decode(Extraction.self, from: Data(json.utf8))
    else {
      throw FetchError(reason: "The page's text could not be read.")
    }
    return extraction
  }

  private func finishPrepare(_ result: Result<Void, FetchError>) {
    readyContinuation?.resume(returning: result)
    readyContinuation = nil
  }

  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    finishPrepare(.success(()))
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    if Self.shared === self { Self.shared = nil }
    finishPrepare(.failure(FetchError(reason: "WebContent terminated.")))
  }
}
