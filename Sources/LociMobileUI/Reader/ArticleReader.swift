import LociModel
import SwiftUI

/// An article as the phone reads it: its text alone, set as the Mac sets it in the size the reader chose, the
/// person's highlights washed in amber, and their place kept on the Mac. A passage chosen can be highlighted; a
/// highlight opens its note. A tap brings the bars, scrolling puts them away.
struct ArticleReader: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.host) private var host
  @Environment(\.mac) private var mac
  @Environment(\.colorScheme) private var scheme
  @Environment(\.chromeInsets) private var insets
  @Environment(\.readerStart) private var opening
  @AppStorage(ReadingLook.key) private var look = ReadingLook.standard
  let item: Item
  let start: Locator?
  @State private var page: Feed<ItemPage>?
  @State private var notes: Feed<[Note]>?
  @State private var images: [String: PlatformImage] = [:]
  @State private var text: NSAttributedString?
  @State private var resume: Int?
  @State private var left: Locator?
  @State private var width: CGFloat = 0
  @State private var chrome = ReaderChrome()
  @State private var jump: ReadingJump?
  @State private var lookOpen = false

  private var cachedEntry: MobileArticleCache.Entry? {
    shell.articleCache.entry(for: item)
  }

  private var resolvedPage: ItemPage? {
    page?.value ?? cachedEntry?.page
  }

  private var resolvedImages: [String: PlatformImage] {
    guard let cached = cachedEntry?.images, !cached.isEmpty else { return images }
    if images.isEmpty { return cached }
    return cached.merging(images) { _, updated in updated }
  }

  var body: some View {
    let notes = self.notes?.value ?? cachedEntry?.notes ?? []
    let activeText = text ?? matchingCachedText()
    let plain = activeText?.string ?? ""
    let highlights = ReadingMarks.highlights(notes, of: item.id, in: plain)
    let startOffset = resume ?? initialStartOffset(in: plain)
    ZStack(alignment: .top) {
      Backdrop()
      if let activeText {
        let side = ReadingMeasure.side(in: width)
        ReaderTextView(
          text: activeText, highlights: highlights, start: startOffset, jump: jump,
          insets: EdgeInsets(top: insets.top + 28, leading: side, bottom: insets.bottom + 36, trailing: side),
          actions: actions(plain: plain)
        )
        .ignoresSafeArea()
        .id(item.id)
      } else {
        switch ReadingStatus(page) {
        case .unreachable(let why): ReaderNote(unreachable: why)
        case .waiting, .text: ReaderNote(unreachable: nil)
        }
      }
      ReaderBars(chrome: chrome, title: item.title, back: { shell.reading = nil }, foot: foot)
    }
    .sheet(item: Binding(get: { shell.openNote.map(NoteID.init) }, set: { shell.openNote = $0?.id })) { id in
      if let note = notes.first(where: { $0.id == id.id }) {
        NoteSheet(note: note, item: item.id)
          .presentationDetents([.medium, .large])
      }
    }
    .sheet(isPresented: $lookOpen) {
      LookPanel(look: $look)
        .presentationDetents([.height(164)])
        .presentationDragIndicator(.visible)
    }
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    .subscribing(OneItem(item: item.id), into: $page)
    .subscribing(NotesOn(content: .item(item.id)), into: $notes)
    .onChange(of: page?.value) { _, latest in
      if let latest { shell.articleCache.rememberPage(latest) }
    }
    .onChange(of: self.notes?.value) { _, latest in
      if let latest { shell.articleCache.rememberNotes(latest, for: item) }
    }
    .task(
      id: RenderKey(
        text: resolvedPage?.text, pictures: resolvedImages.count, dark: scheme == .dark, width: width, look: look)
    ) {
      render()
    }
    .task(id: resolvedPage?.text) { await fetchPictures() }
    .task(id: item.id) { await findStart() }
    .onAppear {
      if opening != .text { chrome.show() }
      lookOpen = opening == .look
    }
  }

  private var foot: ReaderBars.Foot {
    ReaderBars.Foot(
      look: { lookOpen = true },
      jump: { share in jump = ReadingJump(share: share, number: (jump?.number ?? 0) + 1) })
  }

  private func actions(plain: String) -> ReaderActions {
    let offline = mac?.isOffline == true
    return ReaderActions(
      highlight: { range in
        guard !offline, let add = ReadingMarks.highlight(range, of: item.id, in: plain) else { return }
        Task { _ = try? await host.run(add) }
      },
      tapped: { shell.openNote = $0 },
      touched: { [chrome] x, width in _ = chrome.tap(at: x, in: width, turns: false) },
      began: { [chrome] in chrome.moved() },
      scrolled: { [chrome] share in chrome.track(share) },
      rested: { [chrome] offset in
        chrome.syncShare()
        guard !offline, let place = ReadingMarks.place(at: offset, of: item.id, in: plain) else { return }
        shell.articleCache.rememberPosition(place, for: item)
        Task { _ = try? await host.run(SaveReadingPosition(content: .item(item.id), position: place)) }
      },
      ended: {
        guard !offline else { return }
        Task { _ = try? await host.run(MarkRead(content: .item(item.id))) }
      })
  }

  private func matchingCachedText() -> NSAttributedString? {
    guard let markdown = resolvedPage?.text, width > 0, let cached = cachedEntry?.rendered else { return nil }
    let signature = MobileArticleCache.RenderSignature(
      text: markdown, pictures: resolvedImages.count, dark: scheme == .dark,
      column: ReadingMeasure.column(in: width), look: look)
    return cached.signature == signature ? cached.text : nil
  }

  private func initialStartOffset(in plain: String) -> Int? {
    guard !plain.isEmpty else { return nil }
    return ReadingMarks.offset(of: start ?? left ?? cachedEntry?.savedPosition, of: item.id, in: plain)
  }

  private func render() {
    guard let markdown = resolvedPage?.text, width > 0 else { return }
    let column = ReadingMeasure.column(in: width)
    let activeImages = resolvedImages
    let signature = MobileArticleCache.RenderSignature(
      text: markdown, pictures: activeImages.count, dark: scheme == .dark, column: column, look: look)
    if let cached = cachedEntry?.rendered, cached.signature == signature {
      text = cached.text
      place()
      return
    }
    let rendered = PhoneReadingText(
      markdown: markdown, images: activeImages, serif: true, dark: scheme == .dark,
      column: column, look: look, cache: shell.formulaCache
    ).string
    text = rendered
    shell.articleCache.rememberRendered(rendered, signature: signature, for: item)
    place()
  }

  /// Where the person left off, for when no place was asked for.
  private func findStart() async {
    guard start == nil, let state = try? await host.run(ReadReadingState(content: .item(item.id))) else { return }
    left = state.position
    shell.articleCache.rememberPosition(state.position, for: item)
    place()
  }

  /// Opens at the place asked for, otherwise where the person left off, once both the text and the place are here.
  private func place() {
    guard resume == nil, let current = text ?? matchingCachedText() else { return }
    resume = ReadingMarks.offset(of: start ?? left ?? cachedEntry?.savedPosition, of: item.id, in: current.string)
  }

  private func fetchPictures() async {
    let activeImages = resolvedImages
    let missing = Downloads.pictures(in: resolvedPage?.text ?? "").filter { activeImages[$0] == nil }
    guard !missing.isEmpty else { return }
    let itemID = item.id
    let host = host
    let concurrencyLimit = 6
    let decoded = await withTaskGroup(of: (String, CGImage?).self, returning: [String: CGImage].self) { group in
      var iterator = missing.makeIterator()
      for _ in 0..<min(concurrencyLimit, missing.count) {
        guard let name = iterator.next() else { break }
        group.addTask { await Self.fetchThumbnail(name, of: itemID, host: host) }
      }
      var found: [String: CGImage] = [:]
      for await (name, image) in group {
        if let image { found[name] = image }
        if let next = iterator.next() {
          group.addTask { await Self.fetchThumbnail(next, of: itemID, host: host) }
        }
      }
      return found
    }
    guard !Task.isCancelled, !decoded.isEmpty else { return }
    var next: [String: PlatformImage] = [:]
    for (name, cgImage) in decoded {
      next[name] = Picture.platformImage(from: cgImage)
    }
    images.merge(next) { _, updated in updated }
    shell.articleCache.rememberImages(next, for: item)
  }

  private nonisolated static func fetchThumbnail(
    _ name: String, of item: EntityID, host: any LociModel.Host
  ) async -> (String, CGImage?) {
    guard let data = try? await host.run(ReadItemImage(item: item, name: name)) else { return (name, nil) }
    return (name, await Picture.thumbnailCGImage(data, maxPixels: 1170))
  }

  private struct RenderKey: Hashable {
    let text: String?
    let pictures: Int
    let dark: Bool
    let width: CGFloat
    let look: ReadingLook
  }
}

/// A note by its id, for a sheet.
struct NoteID: Identifiable, Hashable {
  let id: EntityID
}

/// What is open to read: an article's text, a paper's PDF, or a book's pages.
struct ReadingView: View {
  let opening: Opening

  var body: some View {
    switch opening {
    case .read(let item, let place): ArticleReader(item: item, start: place)
    case .page(let item, let place): BookPages(item: item, start: place)
    case .pdf(let item): PaperReader(item: item)
    case .listen: EmptyView()
    }
  }
}
