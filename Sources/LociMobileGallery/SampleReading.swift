import Foundation
import LociMobileUI
import LociModel
import SwiftUI

/// The library, reading and listening on made-up data: `library` its shelves with an episode kept on the phone,
/// `search` what a search found, `article` an article with highlights, `note` a highlight opened, `paper` a paper's
/// PDF, `book` a book's page, `listen` the player, `listen-waiting` the player before
/// the Mac said where the episode was left, `listening` the home page with the episode ringing the companion's face;
/// `article-bars` and `book-bars` a reading page with its bars brought up, `book-contents` a book's contents, `article-look` Aa.
enum SampleReading {
  static let scenes: Set<String> = [
    "library", "search", "article", "note", "paper", "book", "listen", "listen-waiting", "listening",
    "article-bars", "book-bars", "book-contents", "article-look",
  ]

  @MainActor @ViewBuilder static func screen(
    _ scene: String, samples: Samples, host: SampleHost, mac: Machine
  ) -> some View {
    if let shelf = samples.shelf {
      let kept = KeptShelf(items: [shelf.episode.id, shelf.article.id])
      switch scene {
      case "search":
        MobileRoot(
          host: host, mac: mac, link: .connected(.direct), tab: .library, look: MobileLook(searching: "jailer"),
          offline: kept)
      case "article":
        MobileRoot(
          host: host, mac: mac, link: .connected(.direct), tab: .library, look: MobileLook(reading: shelf.article))
      case "note":
        MobileRoot(
          host: host, mac: mac, link: .connected(.direct), tab: .library,
          look: MobileLook(reading: shelf.article, openNote: shelf.notes.first?.id))
      case "paper":
        MobileRoot(
          host: host, mac: mac, link: .connected(.direct), tab: .library, look: MobileLook(reading: shelf.paper))
      case "book":
        MobileRoot(
          host: host, mac: mac, link: .connected(.direct), tab: .library, look: MobileLook(reading: shelf.book))
      case "article-bars", "article-look":
        MobileRoot(
          host: host, mac: mac, link: .connected(.direct), tab: .library, look: MobileLook(reading: shelf.article)
        )
        .readerStart(scene == "article-look" ? .look : .bars)
      case "book-bars", "book-contents":
        MobileRoot(
          host: host, mac: mac, link: .connected(.direct), tab: .library, look: MobileLook(reading: shelf.book)
        )
        .readerStart(scene == "book-contents" ? .contents : .bars)
      case "listen":
        MobileRoot(
          host: host, mac: mac, link: .connected(.direct), tab: .library,
          look: MobileLook(listening: shelf.episode, listenedTo: .seconds(1214), listenOpen: true), offline: kept)
      case "listen-waiting":
        MobileRoot(
          host: host, mac: mac, link: .connected(.direct), tab: .library,
          look: MobileLook(listening: shelf.episode, listenedTo: .seconds(1214), listenOpen: true, listenWaiting: true),
          offline: kept)
      case "listening":
        MobileRoot(
          host: host, mac: mac, link: .connected(.direct), tab: .home,
          look: MobileLook(listening: shelf.episode, listenedTo: .seconds(1214)))
      default: MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .library, offline: kept)
      }
    }
  }
}

/// A shelf that says some items are kept and keeps nothing else, for the gallery.
struct KeptShelf: OfflineShelf {
  let items: Set<EntityID>

  func kept() -> Set<EntityID> { items }
  func keep(_ item: EntityID) throws {}
  func keepMedia(_ item: EntityID, fileExtension: String, pieces: AsyncThrowingStream<Data, any Error>) async throws {}
  func remove(_ item: EntityID) throws {}
  func media(of item: EntityID) -> LocalFile? { nil }
}
