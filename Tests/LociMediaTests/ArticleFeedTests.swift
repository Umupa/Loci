import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociMedia

/// FO-S1, FO-S2, FO-S4, FO-S8: article RSS, Atom, RDF, and JSON feeds are distinguished from podcast feeds,
/// carry clean summaries and thumbnails, can be discovered from HTML pages, and can be listed from OPML.
struct ArticleFeedTests {
  @Test func anRSSArticleFeedIsClassifiedAsArticleWithSummariesAndImageEnclosures() async throws {
    let xml = """
      <?xml version="1.0" encoding="UTF-8"?>
      <rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/">
        <channel>
          <title>Simon Willison&apos;s Weblog</title>
          <link>https://simonwillison.net/</link>
          <image><url>https://simonwillison.net/static/icon.png</url></image>
          <item>
            <title>Designing Local-First Apps</title>
            <link>https://simonwillison.net/2026/Nov/20/local-first/?utm_source=rss</link>
            <pubDate>Fri, 20 Nov 2026 12:00:00 GMT</pubDate>
            <description><![CDATA[<p>Why <strong>files</strong> plus SQLite make native apps fast &amp; resilient.</p>]]></description>
            <enclosure url="https://simonwillison.net/img/local.jpg" type="image/jpeg" length="4096"/>
          </item>
          <item>
            <title>Notes on RSS</title>
            <guid isPermaLink="true">https://simonwillison.net/2026/Nov/18/rss/</guid>
            <pubDate>Wed, 18 Nov 2026 08:30:00 +0000</pubDate>
            <content:encoded><![CDATA[<p><img src="/img/rss.png" />Plain XML still wins after twenty years.</p>]]></content:encoded>
          </item>
        </channel>
      </rss>
      """
    let url = try #require(URL(string: "https://simonwillison.net/feed.xml"))
    let network = InlinePages([url.absoluteString: Data(xml.utf8)])

    let preview = try await FollowReader(network: network).preview(.feed(url))

    #expect(preview.source == .articleFeed(url))
    #expect(preview.name == "Simon Willison's Weblog")
    #expect(preview.handle == "simonwillison.net")
    #expect(preview.page.absoluteString == "https://simonwillison.net/")
    #expect(preview.picture?.absoluteString == "https://simonwillison.net/static/icon.png")
    #expect(preview.episodes.count == 2)
    #expect(preview.episodes[0].title == "Designing Local-First Apps")
    #expect(preview.episodes[0].summary == "Why files plus SQLite make native apps fast & resilient.")
    #expect(preview.episodes[0].picture?.absoluteString == "https://simonwillison.net/img/local.jpg")
    #expect(preview.episodes[0].key == EpisodeKey("link/simonwillison.net/2026/Nov/20/local-first"))
    #expect(preview.episodes[1].link.absoluteString == "https://simonwillison.net/2026/Nov/18/rss/")
    #expect(preview.episodes[1].picture?.absoluteString == "https://simonwillison.net/img/rss.png")
    #expect(preview.episodes[1].summary == "Plain XML still wins after twenty years.")
  }

  @Test func anAtomAndRDFFeedReadArticleEntriesAndRelativeLinks() throws {
    let atom = """
      <?xml version="1.0" encoding="utf-8"?>
      <feed xmlns="http://www.w3.org/2005/Atom">
        <title>Oxide Blog</title>
        <link rel="self" href="https://oxide.computer/atom.xml"/>
        <link rel="alternate" href="https://oxide.computer/blog"/>
        <icon>/icon.png</icon>
        <entry>
          <title>Rack-Scale Systems</title>
          <link rel="alternate" href="/blog/rack-scale"/>
          <published>2026-11-24T09:00:00Z</published>
          <summary>Hardware and firmware designed together.</summary>
        </entry>
      </feed>
      """
    let base = try #require(URL(string: "https://oxide.computer/atom.xml"))
    let parsedAtom = try #require(FeedContents(Data(atom.utf8), at: base))
    #expect(parsedAtom.kind == .article)
    #expect(parsedAtom.site?.absoluteString == "https://oxide.computer/blog")
    #expect(parsedAtom.picture?.absoluteString == "https://oxide.computer/icon.png")
    #expect(parsedAtom.episodes.first?.link.absoluteString == "https://oxide.computer/blog/rack-scale")
    #expect(parsedAtom.episodes.first?.summary == "Hardware and firmware designed together.")

    let rdf = """
      <?xml version="1.0" encoding="UTF-8"?>
      <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns:dc="http://purl.org/dc/elements/1.1/">
        <channel>
          <title>arXiv cs.AI</title>
          <link>https://arxiv.org/list/cs.AI/recent</link>
        </channel>
        <item>
          <title>Attention Revisited</title>
          <link>https://arxiv.org/abs/2611.00001</link>
          <dc:date>2026-11-25</dc:date>
          <description>A concise study of sparse attention.</description>
        </item>
      </rdf:RDF>
      """
    let parsedRDF = try #require(FeedContents(Data(rdf.utf8), at: URL(string: "https://rss.arxiv.org/rss/cs.AI")))
    #expect(parsedRDF.kind == .article)
    #expect(parsedRDF.episodes.count == 1)
    #expect(parsedRDF.episodes[0].published != nil)
    #expect(parsedRDF.episodes[0].summary == "A concise study of sparse attention.")
  }

  @Test func aJSONFeedParsesArticlesAndPodcastAttachments() throws {
    let articleJSON = """
      {
        "version": "https://jsonfeed.org/version/1.1",
        "title": "Daring Fireball",
        "home_page_url": "https://daringfireball.net/",
        "icon": "https://daringfireball.net/graphics/apple-touch-icon.png",
        "items": [
          {
            "id": "1",
            "url": "https://daringfireball.net/2026/11/native_craft",
            "title": "Native Craft",
            "summary": "Why platform conventions matter.",
            "date_published": "2026-11-26T18:00:00Z"
          }
        ]
      }
      """
    let articleFeed = try #require(FeedContents(Data(articleJSON.utf8)))
    #expect(articleFeed.kind == .article)
    #expect(articleFeed.title == "Daring Fireball")
    #expect(articleFeed.site?.absoluteString == "https://daringfireball.net/")
    #expect(articleFeed.episodes.count == 1)
    #expect(articleFeed.episodes[0].summary == "Why platform conventions matter.")

    let podcastJSON = """
      {
        "version": "https://jsonfeed.org/version/1.1",
        "title": "The Talk Show",
        "items": [
          {
            "id": "ep1",
            "title": "Episode 420",
            "url": "https://daringfireball.net/thetalkshow/420",
            "attachments": [
              { "url": "https://cdn.example.com/420.mp3", "mime_type": "audio/mpeg", "duration_in_seconds": 5400 }
            ]
          }
        ]
      }
      """
    let podcastFeed = try #require(FeedContents(Data(podcastJSON.utf8)))
    #expect(podcastFeed.kind == .podcast)
    #expect(podcastFeed.episodes.first?.link.absoluteString == "https://cdn.example.com/420.mp3")
    #expect(podcastFeed.episodes.first?.length == .seconds(5400))
  }

  @Test func gbkAndControlCharactersInXMLFeedsStillParse() throws {
    let xml =
      "<?xml version=\"1.0\" encoding=\"GB18030\"?><rss version=\"2.0\"><channel><title>中文博客</title><item><title>第一篇\u{0007}</title><link>https://blog.example.cn/1</link></item></channel></rss>"
    let encoding = String.Encoding(
      rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
    let data = try #require(xml.data(using: encoding))

    let parsed = try #require(FeedContents(data))
    #expect(parsed.kind == .article)
    #expect(parsed.title == "中文博客")
    #expect(parsed.episodes.first?.title == "第一篇")
  }

  @Test func htmlAutoDiscoverySkipsCommentFeedsAndFindsMainFeedAndIcon() async throws {
    let html = """
      <html>
        <head>
          <title>Blog</title>
          <link rel="alternate" type="application/rss+xml" title="Comments Feed" href="/comments/feed/" />
          <link rel="alternate" type="application/atom+xml" title="Blog Atom" href="/atom.xml" />
          <link rel="apple-touch-icon" href="/touch-icon.png" />
        </head>
        <body>Hello</body>
      </html>
      """
    let atom = """
      <?xml version="1.0" encoding="utf-8"?>
      <feed xmlns="http://www.w3.org/2005/Atom">
        <title>My Blog</title>
        <link rel="alternate" href="https://blog.example.com/"/>
        <entry>
          <title>Hello World</title>
          <link href="https://blog.example.com/hello"/>
          <published>2026-11-26T10:00:00Z</published>
        </entry>
      </feed>
      """
    let postURL = try #require(URL(string: "https://blog.example.com/hello"))
    let feedURL = try #require(URL(string: "https://blog.example.com/atom.xml"))
    let network = InlinePages([
      postURL.absoluteString: Data(html.utf8),
      "https://blog.example.com/feed": Data(html.utf8),
      feedURL.absoluteString: Data(atom.utf8),
    ])

    let pagePreview = PageMeta.preview(html: html, at: postURL)
    #expect(pagePreview.feedURL == feedURL)

    let discoveredLink = try await FollowReader(network: network).show(ofEpisode: postURL)
    #expect(discoveredLink == .feed(feedURL))

    let preview = try await FollowReader(network: network).preview(
      .feed(try #require(URL(string: "https://blog.example.com/feed"))))
    #expect(preview.source == .articleFeed(feedURL))
    #expect(preview.picture?.absoluteString == "https://blog.example.com/touch-icon.png")
    #expect(preview.episodes.map(\.title) == ["Hello World"])
  }

  @Test func opmlExtractsUniqueWebFeedEntriesInOrder() {
    let opml = """
      <?xml version="1.0" encoding="UTF-8"?>
      <opml version="2.0">
        <body>
          <outline text="Tech">
            <outline text="Simon" title="Simon Willison" type="rss" xmlUrl="https://simonwillison.net/atom/everything/" htmlUrl="https://simonwillison.net/" />
            <outline text="Duplicate" xmlUrl="https://simonwillison.net/atom/everything/" />
            <outline text="Oxide" xmlUrl="https://oxide.computer/atom.xml" />
            <outline text="Local" xmlUrl="file:///tmp/bad.xml" />
          </outline>
        </body>
      </opml>
      """
    let entries = OPMLFeed.entries(in: opml)
    #expect(
      entries.map(\.feedURL.absoluteString) == [
        "https://simonwillison.net/atom/everything/",
        "https://oxide.computer/atom.xml",
      ])
    #expect(entries[0].title == "Simon Willison")
    #expect(entries[0].siteURL?.absoluteString == "https://simonwillison.net/")
  }
}

private final class InlinePages: Network {
  private let answers: [String: Data]

  init(_ answers: [String: Data]) {
    self.answers = answers
  }

  func data(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse) {
    guard let url = request.url, let data = answers[url.absoluteString],
      let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
    else { throw FetchError(reason: "HTTP 404") }
    return (data, response)
  }

  func download(_ request: URLRequest, progress: @escaping @Sendable (Fraction?) -> Void) async throws(FetchError)
    -> URL
  {
    throw FetchError(reason: "unused")
  }
}
