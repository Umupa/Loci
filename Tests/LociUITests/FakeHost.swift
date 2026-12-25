import Foundation
import LociModel

@testable import LociUI

/// A host with fixed sample data, so the interface can be rendered and tested without a disk.
final class FakeHost: LociModel.Host, CommandHandler {
  let sample: Sample
  let modelSettings: (any ModelSettingsAccess)?
  /// The design's library; when given, it is the library this host serves.
  let library: SampleLibrary?
  /// The library's video is still having its speech recognized.
  let recognizing: Bool
  /// How far the library's podcast episode has got.
  let episode: SampleEpisode
  /// Counts what is asked and answered, so a test can wait for the view's data.
  let activity: Activity
  /// The last way something was taken in; `nil` gives the first default.
  let lastChoice: ImportChoice?
  /// How far the library's key points have got.
  let keyPoints: SampleKeyPoints
  /// What the model menus offer; DeepSeek and OpenRouter unless a test gives none.
  let modelOptions: ModelOptions
  /// The books this host serves; none unless a test gives them.
  let books: SampleBooks?
  /// What was said about every item, and the answer being written.
  let chat: (messages: [ChatMessage], answer: ChatAnswer?)

  init(
    _ sample: Sample, library: SampleLibrary? = nil, recognizing: Bool = false, episode: SampleEpisode = .translated,
    activity: Activity = Activity(), lastChoice: ImportChoice? = nil, keyPoints: SampleKeyPoints = .picked,
    modelSettings: (any ModelSettingsAccess)? = nil, modelOptions: ModelOptions = .sample,
    books: SampleBooks? = nil, chat: (messages: [ChatMessage], answer: ChatAnswer?) = ([], nil)
  ) {
    self.chat = chat
    self.modelOptions = modelOptions
    self.books = books
    self.lastChoice = lastChoice
    self.modelSettings = modelSettings
    self.sample = sample
    self.library = library
    self.keyPoints = keyPoints
    self.recognizing = recognizing
    self.episode = episode
    self.activity = activity
  }

  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
    activity.begin()
    defer { activity.end() }
    return try await command.run(on: self)
  }

  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> {
    let (feed, continuation) = AsyncStream.makeStream(of: Feed<S.Value>.self)
    activity.watch(subscription)
    activity.begin()
    Task { [activity] in
      defer { activity.end() }
      do throws(HostError) {
        continuation.yield(.value(try await subscription.value(from: self)))
      } catch {
        continuation.yield(.unavailable(error))
      }
    }
    return feed
  }

  func upload(_ file: LocalFile) async throws(HostError) -> Upload { Upload(id: sample.items[0].id) }
  func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload { Upload(id: sample.items[0].id) }
  func localFile(_ place: LocalPlace) async -> LocalFile? { nil }
  func modelSettingsAccess() async -> (any ModelSettingsAccess)? { modelSettings }
  func modelOptions() async throws(HostError) -> ModelOptions { modelOptions }

  func addTextItem(_ command: AddTextItem) async throws(HostError) -> Item { sample.items[0] }
  func deleteItems(_ command: DeleteItems) async throws(HostError) -> Done { Done() }
  func restoreDeleted() async throws(HostError) -> [Item] { [] }
  func renameItem(_ command: RenameItem) async throws(HostError) -> Item { throw .notFound(command.item.description) }
  func setCover(_ command: SetCover) async throws(HostError) -> Done { Done() }
  func listItems() async throws(HostError) -> [Item] { library?.items ?? sample.items }
  func itemText(_ item: EntityID) async throws(HostError) -> String { sample.text }

  func itemPage(_ item: EntityID) async throws(HostError) -> ItemPage {
    if let books, let found = [books.nahan, books.meditations].first(where: { $0.id == item }) {
      return ItemPage(item: found, text: nil)
    }
    if let library, let found = library.items.first(where: { $0.id == item }) {
      return ItemPage(item: found, text: found.id == library.article.id ? SampleLibrary.articleText : nil)
    }
    guard let found = sample.items.first(where: { $0.id == item }) else { throw .notFound(item.description) }
    let translated = found.id == sample.borg.id ? sample.translation : nil
    return ItemPage(item: found, text: sample.text, translatable: translated != nil, translation: translated)
  }

  func search(_ command: Search) async throws(HostError) -> [SearchHit] { [] }
  func readingState(of content: ContentRef) async throws(HostError) -> ReadingState? {
    library?.states[content.item]
  }
  func allReadingStates() async throws(HostError) -> [EntityID: ReadingState] {
    library?.states ?? [:]
  }
  func saveReadingPosition(_ command: SaveReadingPosition) async throws(HostError) -> Done { Done() }
  func markRead(_ content: ContentRef) async throws(HostError) -> Done { Done() }
  func notes(on content: ContentRef) async throws(HostError) -> [Note] {
    if let library { return (try? library.notes(on: content.item)) ?? [] }
    return sample.notes
  }
  func addNote(_ command: AddNote) async throws(HostError) -> Note { sample.notes[0] }
  func setNoteThought(_ command: SetNoteThought) async throws(HostError) -> Note { sample.notes[0] }
  func setWholeThought(_ command: SetWholeThought) async throws(HostError) -> Note? { nil }
  func deleteNote(_ command: DeleteNote) async throws(HostError) -> Done { Done() }

  func health() async -> Health { sample.health }
  func dataLocation() async -> HostPath { HostPath(URL(filePath: "/Users/someone/Library/Application Support/Loci")) }
}

/// The key points of the sample library: not asked for, being picked, or picked.
enum SampleKeyPoints {
  case none, picking, picked
}

extension ModelOptions {
  /// DeepSeek with one model and OpenRouter with two, the first used for everything.
  static let sample: ModelOptions = {
    let deepSeek = ModelGroup(
      provider: ModelProviderID(.deepSeek), preset: .deepSeek, name: "", models: ["deepseek-chat"])
    let openRouter = ModelGroup(
      provider: ModelProviderID(.openRouter), preset: .openRouter, name: "",
      models: ["gemini-3-flash", "kimi-k3"])
    let chosen = ModelChoice(provider: ModelProviderID(.openRouter), model: "gemini-3-flash")
    return ModelOptions(
      groups: [deepSeek, openRouter],
      toolModel: chosen, translationModel: ModelChoice(provider: ModelProviderID(.deepSeek), model: "deepseek-chat"))
  }()
}
