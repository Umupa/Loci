import Foundation
import LociModel
import Testing

@testable import LociHost

/// E-S11, E-S13: a video or episode taken in without a transcript or a translation gets one when asked from its
/// page.
struct TranscriptOnRequestTests {
  static func file(in world: MediaWorld) throws -> URL {
    let file = world.place.root.appending(path: ".outside/talk.wav")
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Silence.wav(seconds: 1).write(to: file)
    return file
  }

  @Test func anItemTakenInWithoutRecognitionIsRecognizedInTheLanguageAskedFor() async throws {
    let transcriber = FakeTranscriber(spoken)
    try await withMediaHost(transcriber: transcriber) { host, world in
      try world.installModel()
      let choice = ImportChoice(
        keeping: .local, quality: .hd720, siteSubtitles: false, recognition: nil, translation: nil)
      let item = try await host.run(
        ImportMediaFile(upload: try await host.upload(LocalFile(try Self.file(in: world))), mode: .copy, choice: choice)
      )
      #expect(await job(host, item.id, where: isDone) != nil)

      _ = try await host.run(RecognizeTranscript(item: item.id, language: "en"))

      #expect(await job(host, item.id, where: isDone) != nil)
      let page = try await host.run(ReadMediaPage(item: item.id))
      #expect(page.transcript?.segments.count == 3)
      #expect(transcriber.heardLanguages == ["en"])
      #expect(page.translations.isEmpty)
    }
  }

  @Test func recognitionAskedForGoesOnToTheTranslationTheItemWasTakenInWith() async throws {
    try await withMediaHost(transcriber: FakeTranscriber(spoken)) { host, world in
      try world.installModel()
      let choice = ImportChoice(
        keeping: .local, quality: .hd720, siteSubtitles: false, recognition: nil,
        translation: .init(language: "ja", model: nil))
      let item = try await host.run(
        ImportMediaFile(upload: try await host.upload(LocalFile(try Self.file(in: world))), mode: .copy, choice: choice)
      )
      #expect(await job(host, item.id, where: isDone) != nil)

      _ = try await host.run(RecognizeTranscript(item: item.id, language: nil))

      #expect(await job(host, item.id, where: isDone) != nil)
      #expect(try await host.run(ReadMediaPage(item: item.id)).translations.map(\.language) == ["ja"])
    }
  }

  @Test func anItemWithATranscriptIsNotRecognizedAgain() async throws {
    try await withMediaHost { host, world in
      world.programs.site(Links.youtube, FakeSite(title: "Me at the zoo", subtitles: zooSubtitles))
      let item = try await host.run(AddLink(url: Links.url(Links.youtube)))
      #expect(await job(host, item.id, where: isDone) != nil)

      await #expect(throws: HostError.self) { try await host.run(RecognizeTranscript(item: item.id, language: nil)) }
    }
  }

  @Test func aTranscriptLeftUntranslatedIsTranslatedIntoTheReadersLanguageWhenAsked() async throws {
    try await withMediaHost { host, world in
      world.programs.site(Links.youtube, FakeSite(title: "Me at the zoo", subtitles: zooSubtitles))
      let choice = ImportChoice(
        keeping: .online, quality: .audio, siteSubtitles: true, recognition: nil, translation: nil)
      let item = try await host.run(AddLink(url: Links.url(Links.youtube), choice: choice))
      #expect(await job(host, item.id, where: isDone) != nil)
      let before = try await host.run(ReadMediaPage(item: item.id))
      #expect(before.translatable)
      #expect(before.translations.isEmpty)

      _ = try await host.run(TranslateTranscript(item: item.id))

      #expect(await job(host, item.id, where: isDone) != nil)
      #expect(try await host.run(ReadMediaPage(item: item.id)).translations.map(\.language) == ["zh-Hans"])
    }
  }

  @Test func aTranscriptInTheReadersLanguageIsNotTranslated() async throws {
    try await withMediaHost(readerLanguage: "en-US") { host, world in
      world.programs.site(Links.youtube, FakeSite(title: "Me at the zoo", subtitles: zooSubtitles))
      let item = try await host.run(AddLink(url: Links.url(Links.youtube)))
      #expect(await job(host, item.id, where: isDone) != nil)

      #expect(try await host.run(ReadMediaPage(item: item.id)).translatable == false)
      await #expect(throws: HostError.self) { try await host.run(TranslateTranscript(item: item.id)) }
      #expect(!world.agent.requests.contains { $0.hasPrefix("translate") })
    }
  }
}
