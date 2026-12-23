import Foundation
import LociModel
import Testing

@testable import LociUI

@Suite struct LibraryTests {
  let video: Item
  let article: Item
  let podcast: Item

  init() throws {
    var entropy = Sample.Seeded()
    func id(_ offset: Double) -> EntityID {
      EntityID(at: Date(timeIntervalSince1970: 1_763_337_600 + offset), entropy: &entropy)
    }
    video = try Item(
      id: id(1), kind: .video(duration: .seconds(2052)), title: "Scheduling at Scale",
      source: URL(string: "https://www.youtube.com/watch?v=O_zcc6XI12g"), site: "CNCF")
    article = try Item(
      id: id(2), kind: .article, title: "Pingora", source: URL(string: "https://blog.cloudflare.com/pingora/"))
    podcast = try Item(id: id(3), kind: .audio(duration: .seconds(4323)), title: "Inference", site: "Latent Space")
  }

  @Test func articlesAndPapersAppearInTheSameCategory() {
    #expect(LibraryCategory(article.kind) == .article)
    #expect(LibraryCategory(.paper) == .article)
  }

  @Test func eachJobStateSaysHowFarAlongOrWhatFixesIt() {
    let item = video.id
    let fraction = Fraction(0.42)
    #expect(
      JobLine(Job(item: item, stage: .download, state: .running(progress: fraction)))
        == .working(.downloading, fraction))
    #expect(JobLine(Job(item: item, stage: .transcribe, state: .running(progress: nil))) == .working(.recognizing, nil))
    #expect(
      JobLine(Job(item: item, stage: .resolve, state: .waiting(.component(.ytDlp))))
        == .action(.downloadComponent(.ytDlp), nil))
    #expect(
      JobLine(Job(item: item, stage: .transcribe, state: .waiting(.speechModel(.largeV3TurboQuantized))))
        == .action(.downloadModel(.largeV3TurboQuantized), nil))
    let outdated = Job.Failure(reason: "Sign in to confirm", remedy: .updateComponent(.ytDlp))
    #expect(
      JobLine(Job(item: item, stage: .resolve, state: .failed(outdated)))
        == .action(.update(.ytDlp), JobLine.Problem(stage: .resolve, cause: nil, reason: "Sign in to confirm")))
    #expect(JobLine(Job(item: item, stage: .resolve, state: .paused(progress: nil))) == .action(.resume, nil))
  }

  @Test func finishedWorkSaysNothing() {
    #expect(JobLine(Job(item: video.id, stage: .outline, state: .done)) == .none)
    #expect(JobLine(nil) == .none)
  }

  @Test func aFailureWithoutARemedyCanBeRetried() {
    let failure = Job.Failure(reason: "Conversion failed!")
    #expect(
      JobLine(Job(item: video.id, stage: .download, state: .failed(failure)))
        == .action(.retry, JobLine.Problem(stage: .download, cause: nil, reason: "Conversion failed!")))
  }

  /// L-S11: a video that is gone offers its original page instead of a retry that cannot help, and says so in
  /// the reader's words rather than yt-dlp's.
  @Test func anUnavailableVideoOffersItsPageAndSaysWhyInPlainWords() {
    let said = "[youtube] O_zcc6XI12g: This video is unavailable"
    let failure = Job.Failure(reason: said, remedy: .openSource, cause: .unavailable)
    let line = JobLine(Job(item: video.id, stage: .resolve, state: .failed(failure)))

    guard case .action(let fix, let problem?) = line else {
      Issue.record("expected a fix")
      return
    }
    #expect(fix == .openSource)
    #expect(problem.reason == said)
    #expect(String(localized: problem.summary) != said)
    #expect(problem.explanation != nil)
  }

  /// L-S11: a failure whose kind is not known is named by the step that failed; the program's words are kept
  /// for the details.
  @Test func anUnknownFailureIsNamedByItsStep() {
    let failure = Job.Failure(reason: "Conversion failed!")
    let line = JobLine(Job(item: video.id, stage: .translate, state: .failed(failure)))

    guard case .action(_, let problem?) = line else {
      Issue.record("expected a fix")
      return
    }
    #expect(problem.summary.key == "job.failedTranslate")
    #expect(problem.explanation == nil)
  }

  @Test func howMuchWasWatchedIsThePositionOverTheLength() throws {
    var progress = Progress()
    progress.states[video.id] = try state(at: 1026, updated: 1)
    #expect(progress.share(of: video) == 0.5)
    progress.states[video.id] = ReadingState(position: nil, finished: true, updatedAt: stamp(2))
    #expect(progress.share(of: video) == 1)
    #expect(progress.share(of: article) == nil)
  }

  @Test func theBylineIsTheLengthAndWhereItComesFrom() {
    #expect(video.byline == "34:12 · CNCF")
    #expect(article.byline == "blog.cloudflare.com")
    #expect(podcast.byline == "1:12:03 · Latent Space")
  }

  @Test func listItemKindsUseSingularEnglishNames() {
    let en = Locale(identifier: "en")
    func word(_ kind: ItemKind) -> String {
      var resource = Messages.name(of: kind)
      resource.locale = en
      return String(localized: resource)
    }
    #expect(word(.article) == "Article")
    #expect(word(.paper) == "Paper")
    #expect(word(.video) == "Video")
    #expect(word(.audio) == "Podcast")
    #expect(word(.book) == "Book")
  }

  @Test func waitingFixesProvideDefaultGuidanceWithoutAProblem() {
    #expect(JobLine.Fix.downloadModel(.largeV3TurboQuantized).why(nil) != nil)
    #expect(JobLine.Fix.downloadComponent(.ytDlp).why(nil) != nil)
    #expect(JobLine.Fix.configureModels.why(nil) != nil)
  }

  @Test func libraryQueryFiltersByReadingStatusAndSortsItems() throws {
    let items = [video, article, podcast]
    var progress = Progress()
    progress.states[video.id] = try state(at: 1026, updated: 10)
    progress.states[podcast.id] = ReadingState(position: nil, finished: true, updatedAt: stamp(20))

    let unread = LibraryQuery.resolve(
      items: items, category: nil, progress: progress, filter: .unread, sort: .added, ascending: false,
      searchText: "", hits: []
    ).items
    #expect(unread.map(\.id) == [article.id])

    let reading = LibraryQuery.resolve(
      items: items, category: nil, progress: progress, filter: .reading, sort: .added, ascending: false,
      searchText: "", hits: []
    ).items
    #expect(reading.map(\.id) == [video.id])

    let finished = LibraryQuery.resolve(
      items: items, category: nil, progress: progress, filter: .finished, sort: .added, ascending: false,
      searchText: "", hits: []
    ).items
    #expect(finished.map(\.id) == [podcast.id])

    let byTitle = LibraryQuery.resolve(
      items: items, category: nil, progress: progress, filter: .all, sort: .title, ascending: true,
      searchText: "", hits: []
    ).items
    #expect(byTitle.map(\.title) == ["Inference", "Pingora", "Scheduling at Scale"])

    let byRecent = LibraryQuery.resolve(
      items: items, category: nil, progress: progress, filter: .all, sort: .recent, ascending: false,
      searchText: "", hits: []
    ).items
    #expect(byRecent.map(\.id) == [podcast.id, video.id, article.id])
  }

  @Test func libraryQueryCombinesInstantLocalSearchWithFullTextHitsAndSnippets() {
    let items = [video, article, podcast]
    let hit = SearchHit(target: .item(video.id), field: .body, snippet: "kubernetes pod scheduling loop", locator: nil)
    let resolved = LibraryQuery.resolve(
      items: items, category: nil, progress: Progress(), filter: .all, sort: .added, ascending: false,
      searchText: "pingora", hits: [hit])

    #expect(resolved.items.map(\.id) == [video.id, article.id])
    #expect(resolved.snippets[video.id] == "kubernetes pod scheduling loop")
    #expect(resolved.snippets[article.id] == nil)
  }

  @MainActor
  @Test func coversReturnsCachedPictureSynchronouslyAndDoesNotSubscribeWhenQuiet() async throws {
    let library = try SampleLibrary()
    var coverless = library
    coverless.covers[library.article.id] = nil
    let host = CountingCoverHost(base: FakeHost(try Sample(problems: false), library: coverless))
    let covers = Covers()

    let picture = try #require(await covers.load(library.video.id, pixels: 128, watch: false, from: host))
    #expect(covers.cachedPicture(for: library.video.id, pixels: 128) === picture)

    let missing = await covers.load(library.article.id, pixels: 128, watch: false, from: host)
    #expect(missing == nil)
    #expect(host.coverSubscriptions == 0)
  }

  private func state(at seconds: Int, updated: Int) throws -> ReadingState {
    ReadingState(
      position: .item(video.id, .time(try TimeSpan(start: .seconds(seconds)))), finished: false,
      updatedAt: stamp(updated))
  }

  private func stamp(_ offset: Int) -> Timestamp {
    Timestamp(millisecondsSince1970: 1_763_337_600_000 + Int64(offset) * 1000)
  }
}

@MainActor
private final class CountingCoverHost: LociModel.Host {
  let base: FakeHost
  private(set) var coverSubscriptions = 0

  init(base: FakeHost) { self.base = base }

  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
    try await base.run(command)
  }

  nonisolated func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> {
    if subscription is ItemCover {
      Task { @MainActor in coverSubscriptions += 1 }
    }
    return base.subscribe(subscription)
  }

  func upload(_ file: LocalFile) async throws(HostError) -> Upload { try await base.upload(file) }
  func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload {
    try await base.upload(bytes, named: name)
  }
  func localFile(_ place: LocalPlace) async -> LocalFile? { await base.localFile(place) }
}
