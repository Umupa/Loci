import AppKit
import LociModel
import SwiftUI

/// Markdown to read — an item's text or a lesson — with Loci's panel beside it. It opens where the reader last
/// was, remembers where they go and whether they reached the end, and shows the highlights left on it.
struct ContentReader: View {
  @Environment(\.host) private var host
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.openPage) private var openPage
  @Environment(\.peekLink) private var peekLink
  @Environment(\.standIns) private var standIns
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.showFailure) private var showFailure
  let content: ContentRef
  /// The item being read, for the thought on the whole of it; `nil` for a lesson.
  let item: Item?
  /// Set over the text, unless the text starts with a title of its own.
  let title: String?
  let markdown: String
  /// Under an item's title: who wrote it, where, when, and a link to the original.
  let byline: NSAttributedString?
  /// Pictures the Markdown names, by the address it names them with.
  let images: [String: NSImage]
  let serif: Bool
  let pane: PaneWidth
  /// The article's translation, when it is in another language than the reader's.
  let language: ArticleLanguage?
  /// Where tidying the article stands; `nil` for text that is not an article.
  let tidiness: ArticleTidiness?
  let openingQuote: TextQuote?
  let placeholder: FetchingItem?
  /// The number of the source a link cites, for text whose links to its sources are citations.
  let cite: ((URL) -> Int?)?
  /// Whether a thin amber line along the top shows how far down the text has been read.
  let showsProgress: Bool
  private let renderMermaid: MermaidRenderer.Render
  @State private var progress = ScrollProgressBox()
  @AppStorage(SubtitleMode.key) private var mode = SubtitleMode.both
  @AppStorage(SubtitleStyle.key) private var style = SubtitleStyle.standard
  @State private var keyPoints: Feed<KeyPointsPage>?
  @State private var onlyKeyPoints = false
  @State private var revealedKey: (number: Int, serial: Int)?
  @State private var textPlan = ReadingTextPlan()
  @State private var text: ReadingText?
  /// The translation `text` was last set with, and when.
  @State private var setTranslation: ShownTranslation?
  @State private var translationSet: ContinuousClock.Instant?
  @State private var mermaidImages: [String: NSImage] = [:]
  @State private var start: TextQuote?
  @State private var notes: Feed<[Note]>?
  @State private var reveal: Reveal?
  @State private var tab = SideTab.highlights
  @State private var chosen: ChosenNote?
  @AppStorage(SidePanelMemory.key) private var panelShown = SidePanelMemory.shownAtFirst
  /// The panel laid over the text, asked for where there is no room for it beside the text.
  @State private var floating = false
  @State private var available = CGFloat.infinity
  @AppStorage private var panelWidth: Double
  @AppStorage(ReadingWidth.key) private var readingWidth = ReadingWidth.comfortable
  @AppStorage(ReaderTypography.fontSizeKey) private var fontSize = ReaderTypography.defaultSize
  @AppStorage(ReaderTypeface.key) private var typeface = ReaderTypeface.serif
  @State private var passageBar = PassagePopover()
  @State private var marks: [ReaderMark] = []
  @State private var placedNotes: [PlacedNote] = []
  @State private var openedPicture: OpenedPicture?
  @State private var showingFind = false
  @State private var findQuery = ""
  @State private var findMatches: [NSRange] = []
  @State private var activeFindIndex: Int?
  @State private var findFocusSerial = 0

  init(
    content: ContentRef, item: Item? = nil, title: String?, markdown: String, byline: NSAttributedString? = nil,
    images: [String: NSImage] = [:], serif: Bool = false, pane: PaneWidth = .panel, language: ArticleLanguage? = nil,
    tidiness: ArticleTidiness? = nil, openingQuote: TextQuote? = nil, placeholder: FetchingItem? = nil,
    cite: ((URL) -> Int?)? = nil,
    showsProgress: Bool = false, renderMermaid: @escaping MermaidRenderer.Render = MermaidRenderer.render
  ) {
    self.cite = cite
    self.showsProgress = showsProgress
    self.renderMermaid = renderMermaid
    self.language = language
    self.tidiness = tidiness
    self.openingQuote = openingQuote
    self.placeholder = placeholder
    self.byline = byline
    self.images = images
    self.serif = serif
    self.pane = pane
    _panelWidth = AppStorage(wrappedValue: Double(pane.ideal), pane.key)
    self.content = content
    self.item = item
    self.title = title
    self.markdown = Self.titled(markdown, title)
  }

  private var itemID: EntityID { content.item }

  var body: some View {
    let width = beside ? pane.fitting(panelWidth, in: available) : pane.overlaid(panelWidth, in: available)
    SidePanel(open: panelOpen, beside: beside, width: width, expand: nil) {
      reader
        .animation(placeholder != nil && !reduceMotion ? Motion.standard : nil, value: text != nil)
    } panel: {
      ReaderPanel(
        content: content, item: item, whole: notes?.value?.first(where: \.isWhole), notes: placedNotes,
        images: images, keyPoints: keyPoints?.value, keyPointPlace: { text?.place(of: $0) }, openKeyPoint: { open($0) },
        tab: $tab,
        chosen: chosen, reveal: show, collapse: closePanel
      )
      .overlay(alignment: .leading) {
        if beside {
          PaneResizer(pane: pane, width: $panelWidth, maximum: pane.fitting(.infinity, in: available))
        }
      }
    }
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: {
      available = $0
    }
    .task(id: content) {
      if standIns?.moment?.panel == .highlights { tab = .highlights }
      if standIns?.moment?.panel == .chat { tab = .chat }
      if standIns?.moment?.onlyKeyPoints == true { onlyKeyPoints = true }
      let saved = (try? await host.run(ReadReadingState(content: content)))?.position?.quote
      let loaded = setText()
      if text == nil, let openingQuote, let original = loaded.originalRange(of: openingQuote) {
        start = openingQuote
        show(loaded.map.shown(original), original: original)
      } else {
        start = saved
      }
      text = loaded
      setTranslation = shownTranslation
      remark()
    }
    .onChange(of: markdown) { refreshText() }
    .onChange(of: byline) { refreshText() }
    .onChange(of: images.keys.sorted()) { refreshText() }
    .task(id: shownTranslation) { await refreshTranslation() }
    .onChange(of: mermaidImages) { refreshText() }
    .onChange(of: colorScheme) { refreshText() }
    .onChange(of: fontSize) { refreshText() }
    .onChange(of: typeface) { refreshText() }
    .onChange(of: findQuery) { recomputeFind(jump: true) }
    .task(id: mermaidRequest) {
      let request = mermaidRequest
      let images = await renderMermaid(request.sources.sorted(), request.dark)
      guard !Task.isCancelled, !images.isEmpty || !mermaidImages.isEmpty else { return }
      mermaidImages = images
    }
    .onChange(of: notes) { remark() }
    .subscribing(NotesOn(content: content), into: $notes)
    .subscribing(ItemKeyPoints(item: itemID), into: $keyPoints)
    .sheet(item: $openedPicture) { PictureSheet(image: $0.image) }
    .background {
      ReaderFindShortcuts(
        open: openFind, next: { stepFind(by: 1) }, previous: { stepFind(by: -1) }, active: showingFind)
    }
  }

  private var points: [KeyPoint] { keyPoints?.value?.keyPoints?.points ?? [] }

  @ViewBuilder private var reader: some View {
    if onlyKeyPoints, !points.isEmpty {
      KeyPassagesReader(title: title, markdown: markdown, points: points, revealed: revealedKey)
        .underTopBar()
        .overlay(alignment: .topTrailing) { corner }
    } else if let text {
      Reader(
        text: text, start: start, width: readingWidth, marks: marks, searchMatches: findMatches,
        activeSearchIndex: activeFindIndex, reveal: reveal, selected: standIns?.selection,
        events: events, passageBar: passageBar
      )
      .transition(.opacity)
      .onDisappear { passageBar.close() }
      .underTopBar()
      .overlay(alignment: .topTrailing) {
        VStack(alignment: .trailing, spacing: Spacing.xs) {
          corner
          if showingFind {
            ReaderFindBar(
              query: $findQuery, matchCount: findMatches.count, currentIndex: activeFindIndex,
              focusTrigger: findFocusSerial, previous: { stepFind(by: -1) }, next: { stepFind(by: 1) },
              close: closeFind
            )
            .padding(.trailing, Spacing.s)
            .transition(.opacity.combined(with: .move(edge: .top)))
          }
        }
      }
      .readingLine(progress, fixed: standIns?.readThrough, shown: showsProgress, roundsTrailing: !(beside && panelOpen))
    } else if let placeholder {
      placeholder
    } else {
      Palette.canvas
    }
  }

  private var corner: some View {
    ContentReaderCorner(
      hasPoints: !points.isEmpty, showTypography: item != nil && !onlyKeyPoints,
      work: tidiness == nil && language == nil ? nil : ArticleWork(language: language, tidiness: tidiness),
      onlyKeyPoints: $onlyKeyPoints, fontSize: $fontSize, typeface: $typeface, readingWidth: $readingWidth,
      mode: $mode, order: $style.order,
      actions: ArticleActions(
        translate: { runCommand(TranslateArticle(item: itemID)) }, tidy: { runCommand(TidyArticle(item: itemID)) },
        pause: { runCommand(PauseJob(item: itemID)) }, resume: { runCommand(RetryJob(item: itemID)) },
        cancel: { runCommand(CancelJob(item: itemID)) }),
      openPanel: panelOpen ? nil : { openPanel() })
  }

  private func runCommand<C: Command>(_ command: C) { showFailure.unless(command, runsOn: host) }

  private var beside: Bool { pane.fitsBeside(in: available) }

  private var panelOpen: Bool { beside ? panelShown : floating }

  private func openPanel() {
    withAnimation(Motion.fold) {
      panelShown = true
      floating = true
    }
  }

  private func closePanel() {
    withAnimation(Motion.fold) {
      if beside { panelShown = false }
      floating = false
    }
  }

  private var shownTranslation: ShownTranslation? {
    language?.shown(mode, order: style.order)
  }

  /// Brings a key passage into view and flashes it.
  private func open(_ point: KeyPoint) {
    guard let passage = point.passage else { return }
    if onlyKeyPoints {
      let number = (points.firstIndex(of: point) ?? 0) + 1
      revealedKey = (number, (revealedKey?.serial ?? 0) + 1)
    } else if let text,
      let range = KeyPassageLayout.range(of: passage.text, in: text.map.isIdentity ? text.plain : text.map.original)
    {
      show(text.map.shown(range), original: range)
    }
  }

  private func setText() -> ReadingText {
    let useSerif = item != nil ? typeface == .serif : serif
    let size = item != nil ? CGFloat(fontSize) : ReadingStyle.bodySize
    return textPlan.render(
      markdown: markdown, byline: byline, images: images, serif: useSerif, bodySize: size, dark: colorScheme == .dark,
      translation: shownTranslation, cite: cite, diagrams: mermaidImages)
  }

  private func openFind() {
    guard !onlyKeyPoints, text != nil else { return }
    withAnimation(Motion.quick) { showingFind = true }
    findFocusSerial += 1
    recomputeFind(jump: false)
  }

  private func closeFind() {
    withAnimation(Motion.quick) { showingFind = false }
    findQuery = ""
    findMatches = []
    activeFindIndex = nil
  }

  private func recomputeFind(jump: Bool) {
    guard showingFind, let text else {
      findMatches = []
      activeFindIndex = nil
      return
    }
    let matches = ReaderSearch.matches(of: findQuery, in: text.plain)
    findMatches = matches
    guard !matches.isEmpty else {
      activeFindIndex = nil
      return
    }
    let index = min(activeFindIndex ?? 0, matches.count - 1)
    activeFindIndex = index
    if jump { show(matches[index], original: nil) }
  }

  private func stepFind(by delta: Int) {
    guard !findMatches.isEmpty else { return }
    let current = activeFindIndex ?? 0
    let next = (current + delta + findMatches.count) % findMatches.count
    activeFindIndex = next
    show(findMatches[next], original: nil)
  }

  private struct MermaidRequest: Equatable {
    let sources: Set<String>
    let dark: Bool
  }

  /// Sets the text again with the translation that has arrived. While more keeps arriving it is set at most once in
  /// `translationPace`, as setting a long article holds up scrolling for a few frames each time.
  private func refreshTranslation() async {
    guard text != nil, setTranslation != shownTranslation else { return }
    if language?.running == true, let due = translationSet?.advanced(by: Self.translationPace), due > .now {
      try? await Task.sleep(until: due)
      guard !Task.isCancelled else { return }
    }
    refreshText()
  }

  private static let translationPace = Duration.milliseconds(90)

  private func refreshText() {
    guard text != nil else { return }
    text = setText()
    setTranslation = shownTranslation
    translationSet = .now
    remark()
    if showingFind { recomputeFind(jump: false) }
  }

  private var mermaidRequest: MermaidRequest {
    MermaidRequest(sources: text?.mermaidSources ?? [], dark: colorScheme == .dark)
  }

  private static func titled(_ markdown: String, _ title: String?) -> String {
    guard let title, !markdown.hasPrefix("# ") else { return markdown }
    return "# \(title)\n\n" + markdown
  }

  /// Works out again where highlights sit and what to mark, after the text or anything marked on it changed.
  private func remark() {
    guard let text else { return }
    placedNotes = PlacedNote.place(notes?.value ?? [], in: text)
    marks = PlacedNote.marks(placedNotes)
  }

  private func show(_ range: NSRange, original: NSRange?) {
    reveal = Reveal(range: range, serial: (reveal?.serial ?? 0) + 1, original: original)
  }

  private func show(_ note: PlacedNote) {
    if let range = note.range { show(range, original: note.original) }
  }

  private func show(_ locator: Locator) {
    guard let text, let quote = locator.quote, let original = text.originalRange(of: quote) else { return }
    show(text.map.shown(original), original: original)
  }

  private var events: ReaderEvents {
    ReaderEvents(
      moved: { quote in
        Task { _ = try? await host.run(SaveReadingPosition(content: content, position: Locator(quote, in: content))) }
      },
      reachedEnd: {
        Task { _ = try? await host.run(MarkRead(content: content)) }
      },
      scrolledThrough: { share in if showsProgress { progress.update(share) } },
      openLink: { url in
        if let locator = Locator(url.absoluteString) {
          openPage.follow(locator, in: content, reveal: show)
        } else if url.isWebLink {
          peekLink?(url)
        }
      },
      passage: passageActions(original: false),
      tablePassage: passageActions(original: true),
      noteClicked: { choose($0, writing: false) },
      pictureHighlighted: { choose($0, writing: true) },
      pictureOpened: { address in
        if let image = images[address] { openedPicture = OpenedPicture(image: image) }
      })
  }

  /// Turns the panel to the highlight's card; `writing` readies its field for typing.
  private func choose(_ note: EntityID, writing: Bool) {
    openPanel()
    tab = .highlights
    chosen = ChosenNote(note: note, serial: (chosen?.serial ?? 0) + 1, writing: writing)
  }

  /// Highlighting with an optional thought.
  private func passageActions(original: Bool) -> PassageActions {
    PassageActions(
      highlight: { range in
        guard let passage = original ? text?.quoteOriginal(range) : text?.quote(range) else { return nil }
        return try? await host.run(
          AddNote(locator: Locator(passage.quote, in: content), excerpt: passage.excerpt, pictures: passage.pictures)
        ).id
      },
      note: .on(content, host: host, changesAllowed: changesAllowed), changes: changesAllowed)
  }
}
