import Foundation
import LociMedia
import LociModel
import Synchronization
import Testing

@testable import LociHost

struct FastFetchStagesTests {
  @Test func directSubtitleTrackDownloadsConcurrentlyOverHTTPWithoutSpawningYtDlpWriteSubs() async throws {
    let directSubtitlesURL = "https://subs.example.com/zoo.en.vtt"
    let siteJSON = """
      {
        "title": "Fast Track Talk",
        "channel": "Systems Lab",
        "duration": 42,
        "thumbnail": "https://img.example.com/cover.png",
        "subtitles": {
          "en": [{"ext": "webvtt", "url": "\(directSubtitlesURL)"}]
        },
        "formats": [{
          "format_id": "18",
          "url": "https://media.example.com/play.mp4?expire=4102444800",
          "ext": "mp4",
          "vcodec": "avc1.42001E",
          "acodec": "mp4a.40.2",
          "protocol": "https",
          "height": 720
        }]
      }
      """
    let network = DirectAssetNetwork(subtitlesAt: [directSubtitlesURL: zooSubtitles])
    let runner = ScriptedMediaPrograms(jsonByURL: [Links.youtube: siteJSON])
    let world = MediaWorld()
    defer { world.place.remove() }
    try world.install([Component.ytDlp, Component.ffmpeg])
    world.configureModels()
    let writer = world.agent
    let media = MediaEnvironment(
      support: world.support, runner: runner, network: network, transcriber: FakeTranscriber([]),
      searchPaths: [world.bin], readerLanguage: "en")
    let hostEnv = HostEnvironment(
      newID: { [ids = world.world] in ids.nextID() }, now: { TestWorld.instant }, discard: .permanently, media: media,
      modelKeys: world.keys, modelParallelism: 1, modelWriter: { _ in writer })
    let host = try await LocalHost.start(root: world.place.root, database: world.place.database, environment: hostEnv)

    let onlineChoice = ImportChoice(
      keeping: .online, quality: .hd720, siteSubtitles: true, recognition: nil, translation: nil)
    let item = try await host.run(AddLink(url: Links.url(Links.youtube), choice: onlineChoice))

    #expect(await job(host, item.id, where: isDone) != nil)
    let page = try await host.run(ReadMediaPage(item: item.id))
    #expect(page.transcript?.origin == Transcript.Origin.platform)
    #expect(page.transcript?.segments.count == 2)
    #expect(try await host.run(ReadCover(item: item.id)) == FakeNetwork.cover)
    #expect(runner.calls(with: "--write-subs").isEmpty)
    #expect(runner.calls(with: "-J").count == 1)
    await host.close()
  }

  @Test func probesCacheDecodedMediaInfoAndReuseProbedCoverWithoutReProbing() async throws {
    try await withMediaHost(transcriber: FakeTranscriber(spoken)) { host, world in
      try world.installModel()
      world.programs.site(
        Links.youtube,
        FakeSite(title: "Zero Re-Probe Video", site: "FastChannel", duration: 60, subtitles: zooSubtitles))

      let preview = try await host.run(ProbeLink(url: Links.url(Links.youtube)))
      guard case .media(let probed) = preview else {
        Issue.record("expected media preview")
        return
      }
      #expect(probed.title == "Zero Re-Probe Video")
      let coverRequestsDuringProbe = world.network.requests.count

      let choice = ImportChoice(
        keeping: .local, quality: .hd720, siteSubtitles: true, recognition: nil, translation: nil)
      let item = try await host.run(AddLink(url: Links.url(Links.youtube), choice: choice))

      #expect(await job(host, item.id, where: isDone) != nil)
      #expect(world.programs.calls(with: "-J").count == 1)
      #expect(world.network.requests.count == coverRequestsDuringProbe)
      let downloadCall = try #require(world.programs.calls(with: "--print").first)
      #expect(downloadCall.arguments.contains("--load-info-json"))
      #expect(downloadCall.arguments.contains("16"))
      #expect(downloadCall.arguments.contains("16M"))
    }
  }
}

private final class DirectAssetNetwork: Network {
  private let subtitlesAt: [String: String]

  init(subtitlesAt: [String: String]) {
    self.subtitlesAt = subtitlesAt
  }

  func data(for request: URLRequest) async throws(FetchError) -> (Data, HTTPURLResponse) {
    let url = request.url ?? URL(filePath: "/")
    if let vtt = subtitlesAt[url.absoluteString] {
      let response =
        HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/vtt"])
        ?? HTTPURLResponse()
      return (Data(vtt.utf8), response)
    }
    let response =
      HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "image/png"])
      ?? HTTPURLResponse()
    return (FakeNetwork.cover, response)
  }

  func download(_ request: URLRequest, progress: @escaping @Sendable (Fraction?) -> Void) async throws(FetchError)
    -> URL
  {
    throw FetchError(reason: "unexpected bulk download")
  }
}

private final class ScriptedMediaPrograms: ProgramRunner {
  private let jsonByURL: [String: String]
  private let recorded = Mutex<[ProgramCall]>([])

  init(jsonByURL: [String: String]) {
    self.jsonByURL = jsonByURL
  }

  func calls(with flag: String) -> [ProgramCall] {
    recorded.withLock { $0.filter { $0.arguments.contains(flag) } }
  }

  func run(_ call: ProgramCall, line: @escaping @Sendable (String) -> Void) async throws(ProgramError) -> ProgramResult
  {
    recorded.withLock { $0.append(call) }
    if call.arguments.contains("--version") {
      return ProgramResult(status: 0, output: "2026.10.26\n")
    }
    if call.arguments.contains("-J"), let url = call.arguments.last, let json = jsonByURL[url] {
      return ProgramResult(status: 0, output: json)
    }
    return ProgramResult(status: 1, output: "", diagnostics: "ERROR: unexpected call \(call.arguments)")
  }
}
