import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociMedia

struct ParallelDownloadTests {
  private static func deterministicPayload(bytes count: Int) -> Data {
    var buffer = [UInt8](repeating: 0, count: count)
    for index in 0..<count {
      buffer[index] = UInt8((index &* 131 &+ (index >> 9)) & 0xFF)
    }
    return Data(buffer)
  }

  @Test func bulkSessionRaisesConnectionsPerHostAndDisablesCacheAndCookies() {
    let config = SystemNetwork.bulkConfiguration()
    #expect(config.httpMaximumConnectionsPerHost == 32)
    #expect(config.urlCache == nil)
    #expect(config.httpCookieStorage == nil)
    #expect(config.httpShouldSetCookies == false)
    #expect(config.urlCredentialStorage == nil)
    #expect(config.requestCachePolicy == .reloadIgnoringLocalCacheData)
    #expect(config.timeoutIntervalForResource >= 7 * 24 * 60 * 60)
  }

  @Test func largeRangeCapableDownloadSplitsAcrossConcurrentByteRangesWithoutHeadProbe() async throws {
    let payload = Self.deterministicPayload(bytes: 512 * 1024)
    let endpoint = RangeServer.register(
      RangeServer.Resource(
        body: payload, etag: "\"parallel-v1\"", acceptsRanges: true, honorsRanges: true, chunkSize: 32 * 1024))
    let parallel = SystemNetwork.ParallelConfiguration(
      maxConnections: 8, minimumParallelBytes: 128 * 1024, minimumSegmentBytes: 64 * 1024,
      maximumSegmentBytes: 128 * 1024)
    let network = SystemNetwork(session: RangeServer.session(), parallel: parallel)
    let shares = Mutex<[Double]>([])

    let file = try await network.download(URLRequest(url: endpoint)) { fraction in
      if let value = fraction?.value { shares.withLock { $0.append(value) } }
    }

    let downloaded = try Data(contentsOf: file)
    #expect(downloaded == payload)
    let log = RangeServer.recorded(for: endpoint)
    #expect(log.allSatisfy { $0.method == "GET" })
    let ranged = log.compactMap(\.range)
    #expect(ranged.count >= 3)
    let recordedShares = shares.withLock { $0 }
    #expect(recordedShares.last == 1.0)
    #expect(zip(recordedShares, recordedShares.dropFirst()).allSatisfy { $0 <= $1 })
  }

  @Test func interruptedParallelDownloadPersistsCompletedSegmentsAndResumesMissingBytes() async throws {
    let payload = Self.deterministicPayload(bytes: 256 * 1024)
    let endpoint = RangeServer.register(
      RangeServer.Resource(
        body: payload, etag: "\"resume-etag\"", acceptsRanges: true, honorsRanges: true, chunkSize: 16 * 1024,
        dropFirstRangeStartingAt: 128 * 1024, dropAfterBytes: 32 * 1024))
    let parallel = SystemNetwork.ParallelConfiguration(
      maxConnections: 4, minimumParallelBytes: 64 * 1024, minimumSegmentBytes: 64 * 1024,
      maximumSegmentBytes: 64 * 1024)
    let part = URL.temporaryDirectory.appending(path: "parallel-resume-\(UUID().uuidString)")
    let noRetryNetwork = SystemNetwork(session: RangeServer.session(), maxRetries: 0, parallel: parallel)

    await #expect(throws: FetchError.self) {
      _ = try await noRetryNetwork.download(URLRequest(url: endpoint), keepingPartAt: part) { _ in }
    }

    let saved = try #require(PartFile.ranges(for: part))
    #expect(saved.total == Int64(payload.count))
    #expect(saved.validator == "\"resume-etag\"")
    #expect(saved.segments.count == 4)
    #expect(saved.segments[2].written == 32 * 1024)
    #expect(saved.segments[0].isComplete)
    #expect(saved.segments[1].isComplete)
    #expect(saved.segments[3].isComplete)

    RangeServer.clearRecorded(for: endpoint)
    let resumedFile = try await noRetryNetwork.download(URLRequest(url: endpoint), keepingPartAt: part) { _ in }

    #expect(try Data(contentsOf: resumedFile) == payload)
    #expect(PartFile.ranges(for: part) == nil)
    #expect(PartFile.validator(for: part) == "\"resume-etag\"")
    let resumeRequests = RangeServer.recorded(for: endpoint)
    #expect(resumeRequests.count == 1)
    #expect(resumeRequests.first?.range == "bytes=\(128 * 1024 + 32 * 1024)-\(192 * 1024 - 1)")
    #expect(resumeRequests.first?.ifRange == "\"resume-etag\"")
  }

  @Test func serverLyingAboutAcceptRangesFallsBackCleanlyToSingleStream() async throws {
    let payload = Self.deterministicPayload(bytes: 256 * 1024)
    let endpoint = RangeServer.register(
      RangeServer.Resource(
        body: payload, etag: "\"fallback\"", acceptsRanges: true, honorsRanges: false, chunkSize: 64 * 1024))
    let parallel = SystemNetwork.ParallelConfiguration(
      maxConnections: 4, minimumParallelBytes: 64 * 1024, minimumSegmentBytes: 64 * 1024,
      maximumSegmentBytes: 64 * 1024)
    let network = SystemNetwork(session: RangeServer.session(), parallel: parallel)

    let file = try await network.download(URLRequest(url: endpoint)) { _ in }

    #expect(try Data(contentsOf: file) == payload)
  }

  @Test func serverWithoutAcceptRangesDownloadsInASingleRequest() async throws {
    let payload = Self.deterministicPayload(bytes: 256 * 1024)
    let endpoint = RangeServer.register(
      RangeServer.Resource(
        body: payload, etag: nil, acceptsRanges: false, honorsRanges: false, chunkSize: 64 * 1024))
    let parallel = SystemNetwork.ParallelConfiguration(
      maxConnections: 8, minimumParallelBytes: 64 * 1024, minimumSegmentBytes: 32 * 1024,
      maximumSegmentBytes: 64 * 1024)
    let network = SystemNetwork(session: RangeServer.session(), parallel: parallel)

    let file = try await network.download(URLRequest(url: endpoint)) { _ in }

    #expect(try Data(contentsOf: file) == payload)
    #expect(RangeServer.recorded(for: endpoint).count == 1)
  }

  @Test func parallelRangeDownloadOutpacesPerConnectionBandwidthThrottle() async throws {
    let payload = Self.deterministicPayload(bytes: 512 * 1024)
    let throttled = RangeServer.Resource(
      body: payload, etag: "\"bench\"", acceptsRanges: true, honorsRanges: true, chunkSize: 16 * 1024,
      perChunkDelaySeconds: 0.012)
    let singleEndpoint = RangeServer.register(throttled)
    let parallelEndpoint = RangeServer.register(throttled)

    let singleNet = SystemNetwork(
      session: RangeServer.session(),
      parallel: .init(maxConnections: 1, minimumParallelBytes: 64 * 1024, minimumSegmentBytes: 64 * 1024))
    let parallelNet = SystemNetwork(
      session: RangeServer.session(),
      parallel: .init(
        maxConnections: 8, minimumParallelBytes: 64 * 1024, minimumSegmentBytes: 64 * 1024,
        maximumSegmentBytes: 64 * 1024))

    let clock = ContinuousClock()
    let t0 = clock.now
    let singleFile = try await singleNet.download(URLRequest(url: singleEndpoint)) { _ in }
    let singleDuration = t0.duration(to: clock.now)

    let t1 = clock.now
    let parallelFile = try await parallelNet.download(URLRequest(url: parallelEndpoint)) { _ in }
    let parallelDuration = t1.duration(to: clock.now)

    #expect(try Data(contentsOf: singleFile) == payload)
    #expect(try Data(contentsOf: parallelFile) == payload)
    let speedup = singleDuration.timeInterval / max(parallelDuration.timeInterval, 0.001)
    #expect(speedup >= 3.0)
  }

  @Test func ytDlpPassesSixteenConcurrentFragmentsBufferSizeAndSubtitleFallback() async throws {
    let link = try #require(URL(string: "https://www.youtube.com/watch?v=jNQXAC9IVRw"))
    let folder = URL(filePath: "/tmp/loci-ytdlp-fast")
    let videoArgs = YtDlp.downloadArguments(.info(folder.appending(path: "info.json")), audio: false, folder: folder)
    #expect(videoArgs.contains("--concurrent-fragments"))
    let fragIndex = try #require(videoArgs.firstIndex(of: "--concurrent-fragments"))
    #expect(videoArgs[fragIndex + 1] == "16")
    let bufIndex = try #require(videoArgs.firstIndex(of: "--buffer-size"))
    #expect(videoArgs[bufIndex + 1] == "16M")

    let runner = ScriptedRunner { call in
      if call.arguments.contains("--load-info-json") {
        return ([], ProgramResult(status: 1, output: "", diagnostics: "ERROR: HTTP Error 403: Forbidden"))
      }
      return ([], ProgramResult(status: 0, output: ""))
    }
    let tool = YtDlp(
      executable: URL(filePath: "/opt/homebrew/bin/yt-dlp"), ffmpeg: nil, quickJS: nil,
      signIn: .init(browser: .none, cookies: nil), proxy: nil, runner: runner)
    let subs = try await tool.subtitles(
      info: folder.appending(path: "info.json"), fallback: link, language: "en", into: folder)
    #expect(subs == folder.appending(path: "subs.en.vtt"))
    #expect(runner.calls.count == 2)
    #expect(runner.calls.first?.arguments.contains("--load-info-json") == true)
    #expect(runner.calls.last?.arguments.last == link.absoluteString)
  }

  @Test func fastArticleFetcherLinearScannerHandlesStaticSSRAndRejectsShells() async throws {
    let prose = String(repeating: "Distributed consensus protocols trade latency against quorum size. ", count: 10)
    let staticHTML = """
      <!doctype html><html lang="en"><head><title>Consensus Notes</title>
      <meta property="og:image" content="https://blog.example.com/cover.png"></head>
      <body><nav>Menu</nav><script>window.__DATA__ = "\(String(repeating: "x", count: 2000))";</script>
      <article><h1>Consensus Notes</h1><p>\(prose)</p></article><footer>Copyright</footer></body></html>
      """
    let cjkProse = String(repeating: "分布式系统在广域网高延迟环境下需要通过多连接并发与流水线消除队头阻塞。", count: 8)
    let cjkHTML = "<!doctype html><html><body><article><p>\(cjkProse)</p></article></body></html>"
    let spaShell = """
      <!doctype html><html><body><div id="__next"></div>
      <script>window.__NEXT_DATA__ = {"props":"\(String(repeating: "a", count: 5000))"}</script></body></html>
      """
    let challenge = "<!doctype html><html><head><title>Just a moment...</title></head><body>\(prose)</body></html>"

    #expect(FastArticleFetcher.hasStaticArticleBody(staticHTML))
    #expect(FastArticleFetcher.hasStaticArticleBody(cjkHTML))
    #expect(!FastArticleFetcher.hasStaticArticleBody(spaShell))
    #expect(!FastArticleFetcher.hasStaticArticleBody(challenge))
    #expect(FastArticleFetcher.requiresLiveView(try #require(URL(string: "https://x.com/user/status/1"))))
    #expect(!FastArticleFetcher.requiresLiveView(try #require(URL(string: "https://martinfowler.com/articles/x.html"))))

    let pageURL = try #require(URL(string: "https://blog.example.com/consensus"))
    let network = FakeNetwork([pageURL.absoluteString: .page(staticHTML)])
    let fetcher = WebTextFetcher(network: network)
    let articlePage = try await fetcher.articlePage(at: pageURL, html: nil)
    #expect(articlePage.preview.title == "Consensus Notes")
    #expect(articlePage.coverImages.map(\.absoluteString) == ["https://blog.example.com/cover.png"])
    let extracted = try await articlePage.article()
    #expect(extracted.markdown.contains("Distributed consensus protocols"))
  }

  @Test func articleAssemblerAndFollowReaderScaleConcurrencyCleanly() async throws {
    #expect(ArticleAssembler.maxConcurrentImages == 16)
    #expect(ArticleAssembler.imageTimeout == 5)

    var answers: [String: Pages.Answer] = [:]
    var feeds: [(source: FollowSource, cache: FollowCache)] = []
    for index in 0..<20 {
      let address = "https://feeds.example.com/show-\(index).xml"
      answers[address] = index == 7 ? .status(404) : .file("follow-podcast-feed", "xml")
      feeds.append((.feed(try #require(URL(string: address))), FollowCache()))
    }
    let reader = FollowReader(network: Pages(answers), appleLimiter: AppleLookupLimiter(maxRequests: 100))
    let outcomes = await reader.latestAll(feeds, maxConcurrency: 16)
    #expect(outcomes.count == 20)
    var succeeded = 0
    var failed404 = 0
    for (index, outcome) in outcomes.enumerated() {
      switch outcome {
      case .success(.episodes(let episodes, _)):
        #expect(episodes.count == 2)
        succeeded += 1
      case .success(.unchanged):
        Issue.record("unexpected 304 at \(index)")
      case .failure(let error):
        #expect(index == 7)
        #expect(error.problem == .gone)
        failed404 += 1
      }
    }
    #expect(succeeded == 19)
    #expect(failed404 == 1)
  }

  @Test func unalignedMultiMegabyteDownloadPreservesEveryByteAcrossSixteenConnections() async throws {
    let payload = Self.deterministicPayload(bytes: 3_145_739)
    let endpoint = RangeServer.register(
      RangeServer.Resource(
        body: payload, etag: "\"unaligned-16\"", acceptsRanges: true, honorsRanges: true, chunkSize: 65_536))
    let parallel = SystemNetwork.ParallelConfiguration(
      maxConnections: 16, minimumParallelBytes: 512 * 1024, minimumSegmentBytes: 196_608,
      maximumSegmentBytes: 262_144)
    let network = SystemNetwork(session: RangeServer.session(), parallel: parallel)

    let file = try await network.download(URLRequest(url: endpoint)) { _ in }

    let result = try Data(contentsOf: file)
    #expect(result.count == payload.count)
    #expect(result == payload)
    #expect(RangeServer.recorded(for: endpoint).compactMap(\.range).count >= 11)
  }

  @Test func warmStaticArticleExtractionAndParallelImageFetchAchieveHighThroughput() async throws {
    let bigScript = String(repeating: "const state = { value: 42 };\n", count: 8_000)
    let paragraphs = (0..<12).map {
      "<p>Section \($0): High-throughput byte-range multiplexing saturates modern links without head-of-line stalls.</p>"
    }.joined()
    let doc = """
      <!doctype html><html lang="en"><head><title>Throughput Study</title></head>
      <body><script>\(bigScript)</script><article><h1>Throughput Study</h1>\(paragraphs)</article></body></html>
      """
    let clock = ContinuousClock()
    let scanStart = clock.now
    for _ in 0..<20 {
      #expect(FastArticleFetcher.hasStaticArticleBody(doc))
    }
    let scanElapsed = scanStart.duration(to: clock.now)
    #expect(scanElapsed < .milliseconds(500))

    let baseURL = try #require(URL(string: "https://research.example.com/throughput"))
    _ = try await PageReader.read(.html(doc, base: baseURL), timeout: .seconds(10), as: .anonymous)
    let extractStart = clock.now
    for _ in 0..<8 {
      let extracted = try await PageReader.read(.html(doc, base: baseURL), timeout: .seconds(10), as: .anonymous)
      #expect(extracted.markdown.contains("Section 11"))
    }
    let extractElapsed = extractStart.duration(to: clock.now)
    #expect(extractElapsed < .seconds(2))

    let delayedNetwork = DelayedImageNetwork(delay: .milliseconds(40))
    let markdown = (0..<16).map { "![fig-\($0)](https://img.example.com/pic-\($0).png)" }.joined(separator: "\n")
    let imgStart = clock.now
    let (localized, images) = await ArticleAssembler(network: delayedNetwork).localizingImages(
      in: markdown, from: baseURL)
    let imgElapsed = imgStart.duration(to: clock.now)
    #expect(images.count == 16)
    #expect(!localized.contains("https://img.example.com/"))
    #expect(imgElapsed < .milliseconds(350))
  }
}

private struct DelayedImageNetwork: Network {
  let delay: Duration

  func data(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse) {
    try await rawData(for: request)
  }

  func rawData(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse) {
    try? await Task.sleep(for: delay)
    let url = request.url ?? URL(filePath: "/")
    let response =
      HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "image/png"])
      ?? HTTPURLResponse()
    return (Data("PNGDATA".utf8), response)
  }

  func download(_ request: URLRequest, progress: @escaping @Sendable (Fraction?) -> Void) async throws(FetchError)
    -> URL
  {
    throw FetchError(reason: "unused")
  }
}
