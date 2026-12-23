import Foundation
import LociModel
import Testing

@testable import LociMedia

struct MediaInfoTests {
  @Test func aYouTubeVideoGivesItsTitleChannelChaptersAndSubtitles() throws {
    let info = try MediaInfo(json: try Fixture.data("youtube"))

    #expect(info.title == "Me at the zoo")
    #expect(info.site == "jawed")
    #expect(info.duration == .seconds(19))
    #expect(info.published == Date(timeIntervalSince1970: 1_114_313_512))
    #expect(info.thumbnail?.host() == "i.ytimg.com")
    #expect(info.chapters.map(\.title) == ["Intro", "The cool thing", "End"])
    #expect(info.chapters.map(\.start) == [.zero, .seconds(5), .seconds(17)])
    #expect(info.subtitleLanguage == "en")
    #expect(!info.isAudio)
  }

  @Test func aVideoWithPictureAndSoundInOneMP4PlaysThatWhileDownloading() throws {
    let info = try MediaInfo(json: try Fixture.data("youtube"))

    let stream = try #require(info.stream)
    #expect(!stream.audioOnly)
    #expect(stream.expires == Timestamp(millisecondsSince1970: 1_794_956_995_000))
  }

  @Test func aBilibiliVideoWithSeparateStreamsPlaysItsSoundFirst() throws {
    let info = try MediaInfo(json: try Fixture.data("bilibili"))

    #expect(info.title == "【官方 MV】Never Gonna Give You Up - Rick Astley")
    #expect(info.site == "索尼音乐中国")
    #expect(info.thumbnail?.scheme == "https")
    let stream = try #require(info.stream)
    #expect(stream.audioOnly)
    #expect(stream.headers["Referer"] == "https://www.bilibili.com/video/BV1GJ411x7h7")
    #expect(info.subtitleLanguage == nil)
  }

  @Test func anApplePodcastsEpisodeIsSoundFromItsShow() throws {
    let info = try MediaInfo(json: try Fixture.data("apple-podcasts"))

    #expect(info.title == "Finally, a Vaccine for Cancer")
    #expect(info.site == "The Daily")
    #expect(info.duration == .seconds(1358))
    #expect(info.isAudio)
    #expect(info.stream?.audioOnly == true)
    #expect(info.stream?.url.pathExtension == "mp3")
  }

  @Test func aXiaoyuzhouEpisodeFoundByTheGenericReaderHasNoSiteButPlays() throws {
    let info = try MediaInfo(json: try Fixture.data("xiaoyuzhou"))

    #expect(info.title == "Vol.66 这2023年总算是过完了")
    #expect(info.site == nil)
    #expect(info.duration == nil)
    #expect(info.isAudio)
    #expect(info.stream?.url.pathExtension == "m4a")
  }

  static func sound(_ id: String, ext: String, acodec: String, protocol kind: String, tbr: Double = 128)
    -> MediaInfo.Raw.Format
  {
    MediaInfo.Raw.Format(
      formatId: id, url: "https://cdn.example.com/\(id).\(ext)", ext: ext, vcodec: "none", acodec: acodec,
      protocol: kind, height: nil, tbr: tbr, httpHeaders: nil, filesize: nil, filesizeApprox: nil)
  }

  @Test func anEpisodeOfferedOnlyAsAnHLSPlaylistOfSoundPlaysOnline() throws {
    let stream = try #require(
      MediaInfo.stream(from: [Self.sound("hls-128", ext: "mp4", acodec: "mp4a.40.2", protocol: "m3u8_native")]))

    #expect(stream.audioOnly)
    #expect(stream.url.lastPathComponent == "hls-128.mp4")
  }

  @Test func aSoundFileIsPreferredToAPlaylistOfIt() throws {
    let stream = try #require(
      MediaInfo.stream(from: [
        Self.sound("hls-256", ext: "mp4", acodec: "mp4a.40.2", protocol: "m3u8_native", tbr: 256),
        Self.sound("http-96", ext: "m4a", acodec: "mp4a.40.2", protocol: "https", tbr: 96),
      ]))

    #expect(stream.url.lastPathComponent == "http-96.m4a")
  }

  @Test func soundThePlayerCannotOpenIsNotOfferedOnline() {
    #expect(
      MediaInfo.stream(from: [
        Self.sound("opus", ext: "webm", acodec: "opus", protocol: "https"),
        Self.sound("opus-hls", ext: "webm", acodec: "opus", protocol: "m3u8_native"),
      ]) == nil)
  }

  @Test func subtitlesAreChosenInTheSpokenLanguage() {
    #expect(MediaInfo.subtitleLanguage(["de", "en"], language: "de-DE", title: "x") == "de")
    #expect(MediaInfo.subtitleLanguage(["de", "en"], language: nil, title: "How the scheduler works") == "en")
    #expect(MediaInfo.subtitleLanguage(["zh-Hans", "en"], language: nil, title: "调度器是怎样工作的") == "zh-Hans")
    #expect(MediaInfo.subtitleLanguage(["ja", "danmaku"], language: nil, title: "x") == "ja")
    #expect(MediaInfo.subtitleLanguage(["danmaku"], language: nil, title: "x") == nil)
  }

  @Test func eachQualityIsSizedAsTheDownloadWouldFetchIt() throws {
    let info = try MediaInfo(json: try Fixture.data("youtube"))

    #expect(info.sizes[.audio] == 309_288)
    #expect(info.sizes[.hd720] == 309_288 + Int64(294.965 * 1000 / 8 * 19))
    #expect(info.sizes[.hd1080] == info.sizes[.hd720])
    #expect(info.subtitleLanguages == ["de", "en"])
  }

  @Test func anEpisodeHasOnlyASoundSize() throws {
    let info = try MediaInfo(json: try Fixture.data("apple-podcasts"))

    #expect(info.sizes.keys.allSatisfy { $0 == .audio })
  }

  @Test func somethingThatIsNotYtDlpJSONIsAnError() {
    #expect(throws: MediaError.self) { try MediaInfo(json: Data("not json".utf8)) }
    #expect(throws: MediaError.self) { try MediaInfo(json: Data("{}".utf8)) }
  }

  @Test func directSubtitleSourcesPreferVTTAndNativeAudioIsDetected() throws {
    let json = """
      {
        "title": "Direct Subs Talk",
        "http_headers": {"User-Agent": "LociTest/1.0", "Referer": "https://example.com/v"},
        "formats": [{"format_id": "140", "ext": "m4a", "vcodec": "none", "acodec": "mp4a.40.2", "url": "https://cdn.example.com/a.m4a"}],
        "subtitles": {
          "en": [
            {"ext": "srt", "url": "https://cdn.example.com/en.srt"},
            {"ext": "vtt", "url": "https://cdn.example.com/en.vtt"}
          ],
          "zh": [{"ext": "srt", "url": "https://cdn.example.com/zh.srt"}]
        }
      }
      """
    let info = try MediaInfo(json: Data(json.utf8))

    #expect(info.hasNativeAudio)
    #expect(info.subtitleSources["en"]?.ext == "vtt")
    #expect(info.subtitleSources["en"]?.url.absoluteString == "https://cdn.example.com/en.vtt")
    #expect(info.subtitleSources["en"]?.headers["Referer"] == "https://example.com/v")
    #expect(info.subtitleSources["zh"]?.ext == "srt")
  }
}
