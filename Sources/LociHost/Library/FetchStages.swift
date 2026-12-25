import Foundation
import LociMedia
import LociModel
import LociStore

/// Resolving a link and downloading what is behind it.
extension JobRun {
  /// Reads the title, cover, chapters and the site's own subtitles, and remembers where to play from. What
  /// the import panel read a moment ago is used rather than reading the page again.
  func resolve(_ item: Item) async throws(StageStop) {
    guard let source = item.source else { return }
    let tool = try await context.ytDlp(needing: [.ytDlp])
    if let cachedInfo = await context.probes.info(for: item.id),
      try stored({ try context.store.workFile(named: Self.info, of: item.id) }) != nil
    {
      try await adopt(cachedInfo, jsonToSave: nil, cover: nil, of: item, using: tool)
      return
    }
    let probed = try stored { try context.store.workFile(named: Self.info, of: item.id) }
      .flatMap { try? Data(contentsOf: $0) }
    if let probed, let info = try? MediaInfo(json: probed) {
      await context.probes.rememberInfo(info, for: item.id)
      try await adopt(info, jsonToSave: nil, cover: nil, of: item, using: tool)
      return
    }
    if let recent = await context.probes.take(source) {
      await context.probes.rememberInfo(recent.info, for: item.id)
      try await adopt(recent.info, jsonToSave: recent.json, cover: recent.cover, of: item, using: tool)
      return
    }
    let (info, json): (MediaInfo, Data)
    do {
      (info, json) = try await tool.resolve(source)
    } catch {
      throw await context.stop(error, at: source)
    }
    await context.probes.rememberInfo(info, for: item.id)
    try await adopt(info, jsonToSave: json, cover: nil, of: item, using: tool)
  }

  /// Asks yt-dlp about a link read as an article, and makes it a video or episode when a site it knows has
  /// one there. Whether it did. Without yt-dlp, or when no site it knows has media there, the item is left be.
  func recognize(_ item: Item) async throws(StageStop) -> Bool {
    guard case .article = item.kind, let source = item.source,
      let tool = try? await context.ytDlp(needing: [.ytDlp])
    else { return false }
    if let recent = await context.probes.take(source) {
      if context.choice(of: item.id) == nil {
        try stored { try context.store.saveImportChoice(context.lastChoice, of: item.id) }
      }
      await context.probes.rememberInfo(recent.info, for: item.id)
      try await adopt(recent.info, jsonToSave: recent.json, cover: recent.cover, of: item, using: tool)
      return true
    }
    let recognized: (info: MediaInfo, json: Data)?
    do {
      recognized = try await tool.recognize(source)
    } catch  where error.kind == .needsLogin {
      throw await context.stop(error, at: source)
    } catch {
      return false
    }
    guard let recognized else { return false }
    if context.choice(of: item.id) == nil {
      try stored { try context.store.saveImportChoice(context.lastChoice, of: item.id) }
    }
    await context.probes.rememberInfo(recognized.info, for: item.id)
    try await adopt(recognized.info, jsonToSave: recognized.json, cover: nil, of: item, using: tool)
    return true
  }

  /// Keeps what yt-dlp read behind the link: where to play from, the title, chapters, cover and subtitles.
  /// Publishes title and stream immediately, then fetches cover and subtitles concurrently.
  private func adopt(
    _ info: MediaInfo, jsonToSave: Data?, cover: FetchedFile?, of item: Item, using tool: YtDlp
  ) async throws(StageStop) {
    guard let source = item.source else { return }
    await context.streams.keep(info.stream, for: item.id)
    if let jsonToSave {
      _ = try? context.store.saveWork(jsonToSave, named: Self.info, of: item.id)
    }
    let resolved = try stored {
      try Item(
        id: item.id, kind: info.isAudio ? .audio(duration: info.duration) : kind(of: item, duration: info.duration),
        title: info.title, authors: item.authors, source: source, language: item.language,
        contentHash: item.contentHash, site: info.site ?? item.site, published: info.published.map(Timestamp.init),
        why: item.why)
    }
    guard !Task.isCancelled else { return }
    try stored { try context.store.retitle(resolved, from: item.title) }
    if !info.chapters.isEmpty, try stored({ try context.store.outline(of: item.id) }) == nil {
      try stored { try context.store.save(try Outline(chapters: info.chapters), of: item.id) }
    }
    await context.notify([.item(item.id)])

    var needsCover = try stored({ try context.store.coverFile(of: item.id) }) == nil
    if needsCover, let cover, (try? await context.covers.keep(cover, of: item.id)) == true {
      needsCover = false
      await context.notify([.itemMedia(item.id)])
    }
    let subtitleLanguage = wantedSubtitleLanguage(from: info, of: item.id)
    async let coverFetched: Void = fetchCoverIfNeeded(
      needsCover, source: source, thumbnail: info.thumbnail, podcast: info.isAudio, itemID: item.id)
    async let subtitlesFetched: Void = fetchSubtitlesIfNeeded(
      subtitleLanguage, direct: subtitleLanguage.flatMap { info.subtitleSources[$0] }, source: source, using: tool)
    _ = await (coverFetched, subtitlesFetched)
  }

  private func wantedSubtitleLanguage(from info: MediaInfo, of itemID: EntityID) -> String? {
    let choice = context.choice(of: itemID)
    guard choice?.siteSubtitles ?? true,
      let picked = choice?.subtitleLanguage.flatMap({ info.subtitleLanguages.contains($0) ? $0 : nil })
        ?? info.subtitleLanguage,
      (try? context.store.transcript(of: itemID)) == nil
    else { return nil }
    return picked
  }

  private func fetchCoverIfNeeded(
    _ needed: Bool, source: URL, thumbnail: URL?, podcast: Bool, itemID: EntityID
  ) async {
    guard needed, !Task.isCancelled else { return }
    guard let cover = await context.artwork(at: source, thumbnail: thumbnail, podcast: podcast) else { return }
    if (try? await context.covers.keep(cover, of: itemID)) == true {
      await context.notify([.itemMedia(itemID)])
    }
  }

  private func fetchSubtitlesIfNeeded(
    _ language: String?, direct: MediaInfo.SubtitleSource?, source: URL?, using tool: YtDlp
  ) async {
    guard let language, !Task.isCancelled else { return }
    await saveSubtitles(language, direct: direct, source: source, using: tool)
  }

  /// Downloads the media at the chosen quality in the background while it plays online, picking up a part
  /// already downloaded and recovering missing cover art or site subtitles in parallel.
  func download(_ item: Item) async throws(StageStop) {
    guard try stored({ try context.store.mediaFile(of: item.id) }) == nil, let source = item.source else { return }
    let quality = context.choice(of: item.id)?.quality ?? .hd1080
    let audio: Bool = if case .audio = item.kind { true } else { quality == .audio }
    let heard = try stored { try workSound(of: item.id) }
    let cachedInfo = await loadedInfo(of: item.id)
    let needsCover = (try? context.store.coverFile(of: item.id)) == nil
    let missingSubs = cachedInfo.flatMap { wantedSubtitleLanguage(from: $0, of: item.id) }
    let file: URL
    if audio, let heard {
      if needsCover {
        await fetchCoverIfNeeded(
          true, source: source, thumbnail: cachedInfo?.thumbnail, podcast: item.isPodcast, itemID: item.id)
      }
      file = heard
    } else {
      let tool = try await context.ytDlp(needing: [.ytDlp, .ffmpeg])
      async let coverWork: Void = fetchCoverIfNeeded(
        needsCover, source: source, thumbnail: cachedInfo?.thumbnail,
        podcast: cachedInfo?.isAudio ?? item.isPodcast, itemID: item.id)
      async let subtitleWork: Void = fetchSubtitlesIfNeeded(
        missingSubs, direct: missingSubs.flatMap { cachedInfo?.subtitleSources[$0] }, source: source, using: tool)
      let downloaded = try await fetch(
        source, audio: audio, height: quality.height ?? 1080, info: cachedInfo, using: tool, at: .download,
        report: downloadProgress())
      _ = await (coverWork, subtitleWork)
      file = downloaded
    }
    let media = try stored { try context.store.adoptMedia(file, of: item.id) }
    try stored { try context.store.clearWork(of: item.id) }
    await context.probes.forgetInfo(for: item.id)
    await context.notify([.itemMedia(item.id), .media])
    guard item.duration == nil, let probe = await MediaProbe.of(media), let duration = probe.duration else { return }
    let timed = try stored {
      try Item(
        id: item.id, kind: kind(of: item, duration: duration), title: item.title, authors: item.authors,
        source: item.source, language: item.language, contentHash: item.contentHash, site: item.site,
        published: item.published, why: item.why)
    }
    try stored { try context.store.save(timed) }
    await context.notify([.item(item.id)])
  }

  /// Downloads into the work folder in turn with other downloads, from what was read behind the link.
  func fetch(
    _ source: URL, audio: Bool, height: Int = 1080, info: MediaInfo? = nil, using tool: YtDlp, at stage: Job.Stage,
    report: @escaping @Sendable (Fraction?, Job.Amount?) -> Void
  ) async throws(StageStop) -> URL {
    let folder = try stored { try context.store.workFolder(of: item) }
    let read = try stored { try context.store.workFile(named: Self.info, of: item) }
    let resolvedInfo: MediaInfo?
    if let info {
      resolvedInfo = info
    } else {
      resolvedInfo = await loadedInfo(of: item)
    }
    let nativeAudio = audio && (resolvedInfo?.hasNativeAudio ?? false)
    let context = context
    return try await inTurn(queue.gates.downloads, at: stage) { () async throws(StageStop) -> URL in
      do throws(MediaError) {
        return try await tool.download(
          source, info: read, audio: audio, nativeAudio: nativeAudio, height: height, into: folder, progress: report)
      } catch {
        throw await context.stop(error, at: source)
      }
    }
  }

  private func loadedInfo(of itemID: EntityID) async -> MediaInfo? {
    if let cached = await context.probes.info(for: itemID) { return cached }
    guard let file = try? context.store.workFile(named: Self.info, of: itemID),
      let data = try? Data(contentsOf: file),
      let parsed = try? MediaInfo(json: data)
    else { return nil }
    await context.probes.rememberInfo(parsed, for: itemID)
    return parsed
  }

  func workSound(of itemID: EntityID) throws -> URL? {
    for name in Self.soundNames {
      if let file = try context.store.workFile(named: name, of: itemID) { return file }
    }
    return nil
  }

  private func kind(of item: Item, duration: Duration?) -> Item.Kind {
    if case .audio = item.kind { return .audio(duration: duration) }
    return .video(duration: duration)
  }

  /// Downloads subtitles directly via HTTP when `info.json` gave a direct track URL, falling back to yt-dlp
  /// with `--load-info-json` (and then the original link) when auth or conversion is needed.
  private func saveSubtitles(
    _ language: String, direct: MediaInfo.SubtitleSource?, source: URL?, using tool: YtDlp
  ) async {
    var text: String?
    if let direct {
      var request = URLRequest(url: direct.url)
      request.timeoutInterval = 10
      for (header, value) in direct.headers { request.setValue(value, forHTTPHeaderField: header) }
      if let (data, response) = try? await context.media.network.rawData(for: request),
        (200..<300).contains(response.statusCode)
      {
        let fetched = String(decoding: data, as: UTF8.self)
        if !Subtitles.segments(fromWebVTT: fetched).isEmpty { text = fetched }
      }
    }
    if text == nil, let folder = try? context.store.workFolder(of: item) {
      let infoFile = try? context.store.workFile(named: Self.info, of: item)
      let subtitleFile: URL? =
        if let infoFile {
          try? await tool.subtitles(info: infoFile, fallback: source, language: language, into: folder)
        } else if let source {
          try? await tool.subtitles(at: source, language: language, into: folder)
        } else {
          nil
        }
      if let subtitleFile, let fetched = try? context.store.workText(named: subtitleFile.lastPathComponent, of: item) {
        text = fetched
      }
    }
    guard let text else { return }
    let segments = Subtitles.segments(fromWebVTT: text)
    guard !segments.isEmpty,
      let transcript = try? Transcript(
        language: Self.tag(language), origin: .platform, segments: segments)
    else { return }
    try? context.store.save(transcript, of: item)
    await context.notify([.itemMedia(item)])
  }

  /// What yt-dlp read behind the link, kept in the work folder until the download is done.
  static let info = "info.json"
  /// The sound fetched to recognize speech in, before or instead of the media.
  static let sound = "media.m4a"
  static let soundNames = ["media.m4a", "media.mp3", "media.aac"]

  /// A BCP 47 tag from a site's language code, which may carry extras such as `en-orig`.
  static func tag(_ code: String) -> String? {
    let tag = code.replacingOccurrences(of: "_", with: "-")
    return tag.wholeMatch(of: /[A-Za-z]{2,3}(-[A-Za-z0-9]{1,8})*/) != nil ? tag : nil
  }
}

extension Item {
  var isPodcast: Bool {
    if case .audio = kind { return true }
    return false
  }

  var isMedia: Bool {
    switch kind {
    case .video, .audio: true
    case .article, .paper, .repository, .book: false
    }
  }

  var duration: Duration? {
    switch kind {
    case .video(let duration), .audio(let duration): duration
    case .article, .paper, .repository, .book: nil
    }
  }
}
