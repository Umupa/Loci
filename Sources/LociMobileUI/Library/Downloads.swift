import Foundation
import LociModel
import LociReaderKit
import Markdown
import SwiftUI

/// What is kept on this device to read and listen to while the Mac is offline, and what is being fetched now.
/// An article or a book is kept by reading everything it shows once, so the device's copy of each reply holds
/// it; a podcast's sound is fetched in ranges into the device's shelf.
@MainActor
@Observable
final class Downloads {
  enum State: Equatable {
    case fetching(Double)
    case kept
    case failed
  }

  private let host: any LociModel.Host
  private let shelf: any OfflineShelf
  private(set) var states: [EntityID: State]

  init(host: any LociModel.Host, shelf: any OfflineShelf) {
    self.host = host
    self.shelf = shelf
    states = Dictionary(uniqueKeysWithValues: shelf.kept().map { ($0, .kept) })
  }

  func state(of item: EntityID) -> State? { states[item] }

  func keep(_ item: Item) {
    guard states[item.id] != .kept, !isFetching(item.id) else { return }
    states[item.id] = .fetching(0)
    Task {
      do {
        try await fetch(item)
        states[item.id] = .kept
      } catch {
        states[item.id] = .failed
      }
    }
  }

  func remove(_ item: Item) {
    try? shelf.remove(item.id)
    states[item.id] = nil
  }

  private func isFetching(_ id: EntityID) -> Bool {
    if case .fetching = states[id] { true } else { false }
  }

  private func fetch(_ item: Item) async throws {
    switch item.kind {
    case .paper:
      _ = try await host.run(ReadItemPDF(item: item.id))
      try shelf.keep(item.id)
    case .article:
      let page = try await first(of: OneItem(item: item.id))
      for name in Self.pictures(in: page.text ?? "") {
        _ = try? await host.run(ReadItemImage(item: item.id, name: name))
      }
      _ = try await first(of: NotesOn(content: .item(item.id)))
      _ = try? await host.run(ReadReadingState(content: .item(item.id)))
      try shelf.keep(item.id)
    case .book:
      let contents = try await host.run(ReadBookContents(item: item.id))
      for (index, chapter) in contents.chapters.enumerated() {
        let page = try await host.run(ReadBookFile(item: item.id, path: chapter.path))
        for path in BookFiles.references(in: page, of: chapter.path) {
          _ = try? await host.run(ReadBookFile(item: item.id, path: path))
        }
        states[item.id] = .fetching(Double(index + 1) / Double(max(contents.chapters.count, 1)))
      }
      try shelf.keep(item.id)
    case .audio:
      try await fetchSound(item.id)
    case .video, .repository:
      throw HostError.invalidRequest("only articles, books and podcasts are kept on the phone")
    }
  }

  /// The episode's file from the Mac, a range at a time, into the shelf.
  private func fetchSound(_ id: EntityID) async throws {
    guard case .downloaded = try await host.run(ReadPlayback(item: id)) else {
      throw HostError.invalidRequest("the Mac has not downloaded it")
    }
    let info = try await host.run(ReadMediaFileInfo(item: id))
    let ranges = RangedMedia.chunks(from: 0, to: info.byteCount)
    let (pieces, continuation) = AsyncThrowingStream.makeStream(of: Data.self)
    let reading = Task { [host] in
      do {
        for (index, range) in ranges.enumerated() {
          continuation.yield(try await host.run(ReadMediaBytes(item: id, offset: range.offset, length: range.length)))
          states[id] = .fetching(Double(index + 1) / Double(max(ranges.count, 1)))
        }
        continuation.finish()
      } catch {
        continuation.finish(throwing: error)
      }
    }
    defer { reading.cancel() }
    try await shelf.keepMedia(id, fileExtension: info.fileExtension, pieces: pieces)
  }

  private func first<S: Subscription>(of subscription: S) async throws -> S.Value {
    for await feed in host.subscribe(subscription) {
      switch feed {
      case .value(let value): return value
      case .unavailable(let error): throw error
      }
    }
    throw HostError.offline
  }

  /// The addresses of the pictures an article's Markdown shows, as `ReadItemImage` takes them.
  nonisolated static func pictures(in markdown: String) -> [String] {
    var found: [String] = []
    func walk(_ markup: any Markup) {
      if let image = markup as? Markdown.Image, let source = image.source, !source.contains("://") {
        found.append(source)
      }
      for child in markup.children { walk(child) }
    }
    walk(Document(parsing: markdown))
    return found
  }
}

extension EnvironmentValues {
  @Entry var downloads: Downloads?
}
