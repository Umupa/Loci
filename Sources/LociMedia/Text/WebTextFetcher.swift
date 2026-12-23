import Foundation
import LociModel

/// The app's `TextFetching`: tries a static HTTP GET fast path for ordinary articles first, falling back to a
/// hidden web view with defuddle when JavaScript rendering or sign-in cookies are needed; papers are fetched as PDFs.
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
    let source: PageReader.Source
    let visitor: PageReader.Visitor
    let usedStaticPath: Bool
    if let html {
      source = .html(html, base: url)
      visitor = .anonymous
      usedStaticPath = true
    } else if let fast = await FastArticleFetcher(network: network).fetch(at: url) {
      source = .html(fast.html, base: fast.url)
      visitor = .anonymous
      usedStaticPath = true
    } else {
      source = .url(url)
      visitor = .signedIn
      usedStaticPath = false
    }
    let reader = try await PageReader.open(source, timeout: timeout, as: visitor)
    let address = await reader.address
    let head = await reader.head()
    let timeout = timeout
    return ArticlePage(
      preview: PageMeta.preview(html: head, at: address), coverImages: PageMeta.coverImages(html: head, at: address)
    ) { () async throws(FetchError) in
      do throws(FetchError) {
        return try assembler.articleTextOnly(from: await reader.extract(), at: address)
      } catch {
        guard usedStaticPath, !Task.isCancelled else { throw error }
        let liveReader = try await PageReader.open(.url(url), timeout: timeout, as: .signedIn)
        let liveAddress = await liveReader.address
        return try assembler.articleTextOnly(from: await liveReader.extract(), at: liveAddress)
      }
    }
  }

  public func paper(at url: URL) async throws(FetchError) -> FetchedPaper {
    try await PaperFetcher(network: network).paper(at: url)
  }
}
