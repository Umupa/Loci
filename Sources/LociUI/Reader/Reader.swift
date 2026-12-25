import AppKit
import LociModel

@MainActor
final class ReaderCoordinator: NSObject, NSTextViewDelegate {
  var events: ReaderEvents
  var locale = Locale.current
  weak var textView: ReaderTextView?
  weak var scrollView: NSScrollView?
  var current: ReadingText?
  /// The place the reader was opened at, or put back at, and keeps until the person moves it: each new
  /// version of the text, as pictures arrive, and each new width, is set to show it again. While a place
  /// is held, where the window happens to be is not remembered, so it cannot overwrite the place.
  private var held: TextQuote?
  /// Where the window's top was left when the held place was last shown; moving away from it is the person
  /// moving.
  private var heldTop: CGFloat?
  private var aligning = false
  /// The column is changing width; the text moving meanwhile is the reader's doing, not the person's.
  private var resizing = false
  private var hadWidthBeforeResize = false
  private var lastResizeAt: ContinuousClock.Instant?
  private var resizeSettle: Task<Void, Never>?
  /// How far the window may drift from where it was put before that counts as the person moving it.
  private static let drift: CGFloat = 24
  private var reporting: Task<Void, Never>?
  private var lastReportedShare: Double?
  private var endReported = false
  private var marks: [ReaderMark] = []
  private var marksStale = false
  private let passageBar: PassagePopover
  private let pictureTools = PictureToolsHost()
  private let codeTools = CodeToolsHost()
  private var revealed: Int?
  private var selecting: String?
  private var selected: String?
  private var flashing: Task<Void, Never>?
  /// How long the reader stays still before its place is remembered.
  private let settle: Duration
  static let quoteLength = 40

  init(events: ReaderEvents, settle: Duration = .milliseconds(500), passageBar: PassagePopover = PassagePopover()) {
    self.events = events
    self.settle = settle
    self.passageBar = passageBar
  }

  /// The scroll view holding the text, which this coordinator then looks after.
  func makeScrollView() -> NSScrollView {
    let scrollView = NSScrollView()
    let clip = ReaderClipView()
    scrollView.contentView = clip
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.scrollerStyle = .overlay
    scrollView.automaticallyAdjustsContentInsets = false
    scrollView.drawsBackground = true
    scrollView.backgroundColor = Tones.canvas
    let textView = ReaderTextView()
    textView.delegate = self
    scrollView.documentView = textView
    self.textView = textView
    self.scrollView = scrollView
    textView.willResize = { [weak self] in
      guard let self else { return }
      self.hadWidthBeforeResize = (self.textView?.frame.width ?? 0) > 0
      self.resizing = true
      self.holdPlace()
    }
    textView.resized = { [weak self] in
      self?.finishResize()
    }
    clip.scrolled = { [weak self] in self?.scrolled() }
    textView.selectionEnded = { [weak self] in self?.selectionEnded() }
    textView.tableSelectionEnded = { [weak self] table in self?.offerTablePassage(table) }
    textView.tableLinkOpened = { [weak self] url in self?.events.openLink(url) }
    textView.windowChanged = { [weak self] window in
      if window == nil {
        self?.passageBar.close()
      } else {
        Task { self?.selectWanted() }
      }
    }
    textView.dragEnded = { [weak self] in self?.dragEnded() }
    textView.markClicked = { [weak self] in self?.chose($0) }
    textView.pictureHovered = { [weak self] in self?.hovered($0) }
    textView.pictureClicked = { [weak self] in self?.events.pictureOpened($0) }
    textView.codeHovered = { [weak self] in self?.hoveredCode($0) }
    return scrollView
  }

  /// Puts the picture tools over the picture the mouse is on, or away when it is on none.
  private func hovered(_ spot: ReaderPictureSpot?) {
    guard let spot, let textView, let actions = events.passage else { return pictureTools.hide() }
    pictureTools.show(
      spot, marked: textView.markedPictures.first { $0.frame == spot.frame }?.note, in: textView, actions: actions,
      locale: locale, chose: { [weak self] in self?.chose($0) },
      highlighted: { [weak self] in self?.events.pictureHighlighted($0) })
  }

  private func hoveredCode(_ spot: ReaderCodeSpot?) {
    guard let spot, let textView else { return codeTools.hide() }
    codeTools.show(spot, in: textView, locale: locale)
  }

  /// A highlight clicked in the text: its card is chosen, and the bar for its thought floats over it.
  private func chose(_ note: EntityID) {
    events.noteClicked(note)
    guard let textView, let actions = events.passage,
      let lines = textView.highlights.first(where: { $0.note == note })?.rects, !lines.isEmpty
    else { return }
    let thought = marks.first { $0.note == note }?.thought
    passageBar.show(actions, note: note, thought: thought, over: lines, in: textView, locale: locale)
  }

  func show(_ text: ReadingText, from start: TextQuote?) {
    guard let textView, current?.string !== text.string else { return }
    let previous = current
    let incremental = previous != nil
    if !incremental || !passageBar.isEditing { passageBar.close() }
    pictureTools.hide()
    codeTools.hide()
    let keep = previous == nil ? start : held ?? topQuote()
    let topVisibleOffset: Int? =
      if incremental, let scrollView {
        textView.offset(at: CGPoint(x: 0, y: scrollView.documentVisibleRect.minY + ReadingStyle.inset.height + 1))
      } else {
        nil
      }
    aligning = true
    current = text
    textView.codeBlocks = text.codeBlocks
    let editedOldRange = textView.applyText(text, replacing: previous)
    textView.layOutViewport()
    textView.placeMarginMarks(marks)
    textView.refreshSearchBands()
    aligning = false
    if let editedOldRange, held == nil, let topVisibleOffset, editedOldRange.location > topVisibleOffset {
      checkEnd()
      selectWanted()
    } else {
      held = keep
      showHeld()
    }
  }

  func highlightSearch(_ matches: [NSRange], active: Int?) {
    textView?.setSearchMatches(matches, active: active)
  }

  private func finishResize() {
    resizing = false
    guard hadWidthBeforeResize else {
      resizeSettle?.cancel()
      resizeSettle = nil
      showHeld()
      return
    }
    let rapid = textView?.inLiveResize == true
    lastResizeAt = ContinuousClock.now
    if rapid {
      reporting?.cancel()
      resizeSettle?.cancel()
      resizeSettle = Task { [weak self] in
        try? await Task.sleep(for: .milliseconds(80))
        guard !Task.isCancelled else { return }
        self?.showHeld()
      }
    } else {
      resizeSettle?.cancel()
      resizeSettle = nil
      showHeld()
    }
  }

  func measure(_ width: ReadingWidth) {
    textView?.readingWidth = width
  }

  func mark(_ marks: [ReaderMark]) {
    guard marks != self.marks else { return }
    self.marks = marks
    textView?.placeMarginMarks(marks)
    if let spot = pictureTools.spot { hovered(spot) }
  }

  /// Scrolls the passage a third of the way down the window and flashes it.
  func reveal(_ request: Reveal) {
    guard request.serial != revealed, let textView, let scrollView, current != nil, textView.frame.width > 0,
      let top = textView.top(of: request.range.location, original: request.original?.location)
    else { return }
    revealed = request.serial
    release()
    textView.layOutViewport()
    let y = max(0, top - scrollView.contentSize.height / 3)
    scrollView.contentView.scroll(to: CGPoint(x: 0, y: y))
    scrollView.reflectScrolledClipView(scrollView.contentView)
    textView.layOutViewport()
    textView.placeMarginMarks(marks)
    flashing?.cancel()
    textView.flash(request.range, strength: 1)
    flashing = Task { [weak self] in
      try? await Task.sleep(for: Motion.flashHold)
      for step in stride(from: Self.fadeSteps - 1, through: 0, by: -1) {
        guard !Task.isCancelled else { return }
        try? await Task.sleep(for: Motion.flashFadeStep)
        self?.textView?.flash(request.range, strength: CGFloat(step) / CGFloat(Self.fadeSteps))
      }
      guard !Task.isCancelled, let self else { return }
      self.textView?.placeMarginMarks(self.marks)
    }
  }

  private static let fadeSteps = 20

  /// Marks are not moved while a selection is dragged past the window's edge, only once it is let go.
  private func dragEnded() {
    guard marksStale else { return }
    marksStale = false
    textView?.placeMarginMarks(marks)
  }

  /// Selects the first place `words` appear and offers what can be done with them, once the text is in a
  /// window to float the bar over.
  func select(_ words: String) {
    guard words != selected else { return }
    selected = words
    selecting = words
    selectWanted()
  }

  /// Tries again until the words are laid out and the bar is over them; scrolling the text closes the bar, so
  /// a scroll while the words are wanted brings them back.
  private func selectWanted() {
    guard let words = selecting, let textView, textView.window != nil else { return }
    let range = (textView.string as NSString).range(of: words)
    guard range.location != NSNotFound else { return }
    textView.setSelectedRange(range)
    if offerPassage() {
      selecting = nil
    } else {
      Task { [weak self] in
        try? await Task.sleep(for: .milliseconds(50))
        self?.selectWanted()
      }
    }
  }

  private func selectionEnded() {
    offerPassage()
  }

  private func offerTablePassage(_ table: ReaderTableView) {
    guard var actions = events.tablePassage else { return }
    let local = table.selectedRange()
    let lines = table.rects(of: local)
    guard !lines.isEmpty, NSMaxRange(local) <= table.original.length else { return }
    let original = NSRange(location: table.original.location + local.location, length: local.length)
    let copied = (table.string as NSString).substring(with: local)
    actions.copy = {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(copied, forType: .string)
    }
    passageBar.show(actions, for: original, over: lines, in: table, locale: locale)
  }

  /// Floats the bar over the selected passage. Whether it is shown.
  @discardableResult private func offerPassage() -> Bool {
    guard let textView, var actions = events.passage else { return false }
    let range = textView.selectedRange()
    let lines = textView.rects(of: range)
    guard range.length > 0, !lines.isEmpty else { return false }
    let copied = textView.selectedPlainText(for: range)
    actions.copy = {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(copied, forType: .string)
    }
    passageBar.show(actions, for: range, over: lines, in: textView, locale: locale)
    return true
  }

  /// A new width lays the text out again from estimates, which would leave the reader somewhere else; the
  /// paragraph at the top is held there instead.
  private func holdPlace() {
    guard current != nil, held == nil else { return }
    held = topQuote()
    heldTop = scrollView?.documentVisibleRect.minY
  }

  /// Shows the held place, once the column has a width to lay the text out in. A picture not yet in the text
  /// is stood in for by the words after it until it arrives.
  private func showHeld() {
    guard let textView, let scrollView, textView.frame.width > 0 else { return }
    defer {
      checkEnd()
      textView.placeMarginMarks(marks)
      selectWanted()
    }
    guard let held, let current else { return }
    aligning = true
    defer {
      aligning = false
      heldTop = scrollView.documentVisibleRect.minY
    }
    guard
      let original = current.originalRange(of: held) ?? Self.after(picture: held).flatMap(current.originalRange(of:)),
      let top = textView.top(of: current.map.shown(original).location, original: original.location)
    else { return }
    textView.layOutViewport()
    scrollView.contentView.scroll(to: CGPoint(x: 0, y: max(0, top - ReadingStyle.inset.height)))
    scrollView.reflectScrolledClipView(scrollView.contentView)
    textView.layOutViewport()
  }

  /// The person moved the reader: from now on its place is wherever they leave it.
  private func release() {
    held = nil
    heldTop = nil
  }

  /// What the reader does to its own text, setting a new version, a new width or a held place, neither
  /// releases the place nor cancels remembering where the person left it.
  private func scrolled() {
    let adjusting = aligning || resizing
    if !adjusting, held != nil, let heldTop, let scrollView,
      abs(scrollView.documentVisibleRect.minY - heldTop) > Self.drift
    {
      release()
    }
    if !adjusting || !passageBar.isEditing { passageBar.close() }
    if let scrollView, let textView {
      let room = textView.frame.height - scrollView.documentVisibleRect.height
      let share = room > 0 ? min(max(scrollView.documentVisibleRect.minY / room, 0), 1) : 1
      if lastReportedShare == nil || share == 0 || share == 1 || abs(share - (lastReportedShare ?? 0)) >= 0.002 {
        lastReportedShare = share
        events.scrolledThrough(share)
      }
    }
    if let selected, selecting == nil {
      selecting = selected
      Task { selectWanted() }
    }
    checkEnd()
    if textView?.selecting == true {
      marksStale = true
    } else {
      textView?.refreshVisibleMarks()
      if textView?.searchMatches.isEmpty == false {
        textView?.refreshSearchBands()
        textView?.needsDisplay = true
      }
    }
    guard !adjusting, held == nil else { return }
    reporting?.cancel()
    reporting = Task { [weak self, settle] in
      try? await Task.sleep(for: settle)
      guard !Task.isCancelled, let self, let quote = self.topQuote() else { return }
      self.events.moved(quote)
    }
  }

  private func checkEnd() {
    guard !endReported, let textView, let scrollView, !textView.string.isEmpty, textView.frame.width > 0 else {
      return
    }
    let visible = scrollView.documentVisibleRect
    guard visible.maxY >= textView.frame.height - 1, textView.showsEnd(within: visible) else { return }
    endReported = true
    events.reachedEnd()
  }

  func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
    guard let url = link as? URL ?? (link as? String).flatMap(URL.init(string:)) else { return false }
    events.openLink(url)
    return true
  }
}
