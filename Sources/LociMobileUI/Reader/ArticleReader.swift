import LociGlance
import LociModel
import SwiftUI

/// An article or a paper as the phone reads it: its text set as the Mac sets it, the person's highlights washed
/// in amber, and their place kept on the Mac. A passage chosen can be highlighted or asked about; a highlight
/// opens its note. The way back is at the top left, keeping it at the top right.
struct ArticleReader: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.host) private var host
  @Environment(\.mac) private var mac
  @Environment(\.colorScheme) private var scheme
  @Environment(\.chromeInsets) private var insets
  @Environment(\.downloads) private var downloads
  let item: Item
  let start: Locator?
  @State private var page: Feed<ItemPage>?
  @State private var notes: Feed<[Note]>?
  @State private var images: [String: PlatformImage] = [:]
  @State private var text: NSAttributedString?
  @State private var resume: Int?
  @State private var left: Locator?
  @State private var width: CGFloat = 0

  var body: some View {
    let notes = self.notes?.value ?? []
    let plain = text?.string ?? ""
    let highlights = ReadingMarks.highlights(notes, of: item.id, in: plain)
    ZStack(alignment: .top) {
      Backdrop()
      if let text {
        let side = ReadingMeasure.side(in: width)
        ReaderTextView(
          text: text, highlights: highlights, start: resume,
          insets: EdgeInsets(top: insets.contentTop, leading: side, bottom: insets.bottom + 60, trailing: side),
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
      EdgeFades(insets: insets)
      ReaderBar(item: item) { shell.reading = nil }
        .padding(.horizontal, Metrics.gutter)
    }
    .sheet(item: Binding(get: { shell.openNote.map(NoteID.init) }, set: { shell.openNote = $0?.id })) { id in
      if let note = notes.first(where: { $0.id == id.id }) {
        NoteSheet(note: note, item: item.id)
          .presentationDetents([.medium, .large])
      }
    }
    .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    .subscribing(OneItem(item: item.id), into: $page)
    .subscribing(NotesOn(content: .item(item.id)), into: $notes)
    .task(id: RenderKey(text: page?.value?.text, pictures: images.count, dark: scheme == .dark, width: width)) {
      render()
    }
    .task(id: page?.value?.text) { await fetchPictures() }
    .task(id: item.id) { await findStart() }
  }

  private func actions(plain: String) -> ReaderActions {
    let offline = mac?.isOffline == true
    return ReaderActions(
      highlight: { range in
        guard !offline, let add = ReadingMarks.highlight(range, of: item.id, in: plain) else { return }
        Task { _ = try? await host.run(add) }
      },
      ask: { range in
        guard !offline, let add = ReadingMarks.highlight(range, of: item.id, in: plain), let excerpt = add.excerpt
        else { return }
        shell.ask(about: Passage(locator: add.locator, excerpt: excerpt))
      },
      tapped: { shell.openNote = $0 },
      rested: { offset in
        guard !offline, let place = ReadingMarks.place(at: offset, of: item.id, in: plain) else { return }
        Task { _ = try? await host.run(SaveReadingPosition(content: .item(item.id), position: place)) }
      },
      ended: {
        guard !offline else { return }
        Task { _ = try? await host.run(MarkRead(content: .item(item.id))) }
      })
  }

  private func render() {
    guard let markdown = page?.value?.text, width > 0 else { return }
    let rendered = PhoneReadingText(
      markdown: markdown, images: images, serif: true, dark: scheme == .dark,
      column: ReadingMeasure.column(in: width)
    ).string
    text = rendered
    place()
  }

  /// Where the person left off, for when no place was asked for.
  private func findStart() async {
    guard start == nil, let state = try? await host.run(ReadReadingState(content: .item(item.id))) else { return }
    left = state.position
    place()
  }

  /// Opens at the place asked for, otherwise where the person left off, once both the text and the place are here.
  private func place() {
    guard resume == nil, let text else { return }
    resume = ReadingMarks.offset(of: start ?? left, of: item.id, in: text.string)
  }

  private func fetchPictures() async {
    for name in Downloads.pictures(in: page?.value?.text ?? "") where images[name] == nil {
      guard let data = try? await host.run(ReadItemImage(item: item.id, name: name)),
        let image = PlatformImage(data: data)
      else { continue }
      images[name] = image
    }
  }

  private struct RenderKey: Hashable {
    let text: String?
    let pictures: Int
    let dark: Bool
    let width: CGFloat
  }
}

/// A note by its id, for a sheet.
struct NoteID: Identifiable, Hashable {
  let id: EntityID
}

/// The top of a reading page: the way back on the left; on the right, keeping the item on this device.
struct ReaderBar: View {
  let item: Item
  let back: () -> Void

  var body: some View {
    HStack {
      GlassCircleButton(symbol: "chevron.left", label: .mobile("project.back"), action: back)
      Spacer(minLength: 0)
      DownloadButton(item: item)
    }
  }
}

/// Keeps an item on this device, shows it being fetched, or lets it go.
struct DownloadButton: View {
  @Environment(\.downloads) private var downloads
  @Environment(\.mac) private var mac
  let item: Item

  var body: some View {
    switch downloads?.state(of: item.id) {
    case .kept:
      GlassCircleButton(symbol: "arrow.down.circle.fill", label: .mobile("library.removeDownload")) {
        downloads?.remove(item)
      }
    case .fetching:
      DownloadMark(state: downloads?.state(of: item.id))
        .frame(width: Metrics.chrome, height: Metrics.chrome)
        .lociGlass(in: .circle)
    default:
      GlassCircleButton(symbol: "arrow.down.circle", label: .mobile("library.download")) { downloads?.keep(item) }
        .disabled(mac?.isOffline == true || downloads == nil)
    }
  }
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
