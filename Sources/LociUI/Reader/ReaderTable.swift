import AppKit
import LociModel

final class ReaderTableAttachment: NSTextAttachment {
  private static let fileTypeName = "ai.superduck.loci.reading-table"
  let table: ReaderTableContent
  let source: String

  @MainActor init(rows: [[NSAttributedString]], source: String, original: NSRange, font: NSFont) {
    self.source = source
    table = ReaderTableContent(rows: rows, original: original, font: font)
    super.init(data: nil, ofType: Self.fileTypeName)
    allowsTextAttachmentView = true
  }

  required init?(coder: NSCoder) { nil }

  override func image(
    for bounds: CGRect, attributes: [NSAttributedString.Key: Any], location: any NSTextLocation,
    textContainer: NSTextContainer?
  ) -> NSImage? { nil }

  @MainActor static func registerViewProvider() {
    NSTextAttachment.registerViewProviderClass(ReaderTableProvider.self, forFileType: fileTypeName)
  }

  override func viewProvider(
    for parentView: NSView?, location: any NSTextLocation, textContainer: NSTextContainer?
  ) -> NSTextAttachmentViewProvider? {
    let provider = ReaderTableProvider(
      textAttachment: self, parentView: parentView, textLayoutManager: textContainer?.textLayoutManager,
      location: location)
    provider.tracksTextAttachmentViewBounds = true
    return provider
  }
}

@MainActor
final class ReaderTableContent {
  let original: NSRange
  let content: NSAttributedString
  let columns: Int
  let rowStarts: [Int]
  /// The part of the table's width each column takes.
  let shares: [CGFloat]

  init(rows: [[NSAttributedString]], original: NSRange, font: NSFont) {
    self.original = original
    columns = rows.map(\.count).max() ?? 1
    var position = 0
    rowStarts = rows.map { row in
      defer { position += row.reduce(0) { $0 + $1.length + 1 } }
      return position
    }
    let natural = (0..<columns).map { index in
      rows.compactMap { $0.indices.contains(index) ? $0[index].size().width : nil }.max() ?? 0
    }
    let weights = natural.map { min(max($0, 40), 240) }
    let total = weights.reduce(0, +)
    shares = weights.map { $0 / total }
    content = Self.makeTable(rows: rows, columns: columns, shares: shares, font: font)
  }

  /// The header row sits on a tint and every row is ruled off from the next.
  private static func makeTable(rows: [[NSAttributedString]], columns: Int, shares: [CGFloat], font: NSFont)
    -> NSAttributedString
  {
    let table = NSTextTable()
    table.numberOfColumns = columns
    table.layoutAlgorithm = .fixedLayoutAlgorithm
    let content = NSMutableAttributedString()
    for (row, cells) in rows.enumerated() {
      for (column, cell) in cells.enumerated() {
        let block = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
        block.setContentWidth(shares[column] * 100, type: .percentageValueType)
        block.setWidth(ReaderTableContent.padding.width, type: .absoluteValueType, for: .padding, edge: .minX)
        block.setWidth(ReaderTableContent.padding.width, type: .absoluteValueType, for: .padding, edge: .maxX)
        block.setWidth(ReaderTableContent.padding.height, type: .absoluteValueType, for: .padding, edge: .minY)
        block.setWidth(ReaderTableContent.padding.height, type: .absoluteValueType, for: .padding, edge: .maxY)
        if row == 0 { block.backgroundColor = Tones.fill }
        if row + 1 < rows.count {
          block.setWidth(Size.hairline, type: .absoluteValueType, for: .border, edge: .maxY)
          block.setBorderColor(row == 0 ? Tones.lineStrong : Tones.line, for: .maxY)
        }
        let style = NSMutableParagraphStyle()
        style.textBlocks = [block]
        style.lineSpacing = 3
        let paragraph = NSMutableAttributedString(attributedString: cell)
        paragraph.append(NSAttributedString(string: "\n", attributes: [.font: font, .foregroundColor: Tones.ink]))
        paragraph.addAttribute(.paragraphStyle, value: style, range: paragraph.fullRange)
        content.append(paragraph)
      }
    }
    Serif.setCJKFonts(in: content)
    return content
  }

  /// Columns share the width by how much they hold, up to a bound, so a column of short labels keeps room for
  /// them beside a column of sentences. Each cell's padding comes out of the width first.
  static func contentWidths(shares: [CGFloat], in width: CGFloat) -> [CGFloat] {
    let room = max(width - CGFloat(shares.count) * padding.width * 2, 0)
    return shares.map { (room * $0).rounded(.down) }
  }

  /// Room inside each cell.
  static let padding = CGSize(width: 12, height: 8)
  static let radius = Radius.row
  /// The narrowest a column gets before the table scrolls sideways instead.
  static let minimumColumn: CGFloat = 96
}

private final class ReaderTableProvider: NSTextAttachmentViewProvider {
  private let layout: ReaderTableLayout?

  override init(
    textAttachment: NSTextAttachment, parentView: NSView?, textLayoutManager: NSTextLayoutManager?,
    location: any NSTextLocation
  ) {
    layout = (textAttachment as? ReaderTableAttachment).map {
      ReaderTableLayout(content: $0.table, reader: parentView as? ReaderTextView)
    }
    super.init(
      textAttachment: textAttachment, parentView: parentView, textLayoutManager: textLayoutManager, location: location)
  }

  override func loadView() {
    let layout = layout
    view = MainActor.assumeIsolated { layout?.scroll }
  }

  override func attachmentBounds(
    for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation, textContainer: NSTextContainer?,
    proposedLineFragment: CGRect, position: CGPoint
  ) -> CGRect {
    guard let layout else { return .zero }
    return MainActor.assumeIsolated { layout.bounds(width: proposedLineFragment.width) }
  }
}

@MainActor
private final class ReaderTableLayout {
  private let content: ReaderTableContent
  private weak var reader: ReaderTextView?
  private lazy var table: ReaderTableView = {
    let table = ReaderTableView(usingTextLayoutManager: false)
    table.configure(content)
    table.reader = reader
    reader?.remember(table)
    return table
  }()
  private(set) lazy var scroll: NSScrollView = {
    let scroll = ReaderTableScrollView()
    scroll.drawsBackground = false
    scroll.scrollerStyle = .overlay
    scroll.autohidesScrollers = true
    scroll.documentView = table
    return scroll
  }()

  nonisolated init(content: ReaderTableContent, reader: ReaderTextView?) {
    self.content = content
    self.reader = reader
  }

  func bounds(width: CGFloat) -> CGRect {
    let scroll = scroll
    table.measure(width)
    scroll.hasHorizontalScroller = table.frame.width > width
    return CGRect(origin: .zero, size: CGSize(width: width, height: table.frame.height))
  }
}

private final class ReaderTableScrollView: NSScrollView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.cornerRadius = ReaderTableContent.radius
    layer?.masksToBounds = true
    layer?.borderWidth = Size.hairline
    layer?.borderColor = Tones.lineStrong.cgColor
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    effectiveAppearance.performAsCurrentDrawingAppearance {
      layer?.borderColor = Tones.lineStrong.cgColor
    }
  }

  override func scrollWheel(with event: NSEvent) {
    if hasHorizontalScroller, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) {
      super.scrollWheel(with: event)
    } else {
      nextResponder?.scrollWheel(with: event)
    }
  }
}

final class ReaderTableView: NSTextView, NSTextViewDelegate {
  weak var reader: ReaderTextView?
  private(set) var original = NSRange()
  private var rowStarts: [Int] = []
  private var shares: [CGFloat] = []
  private var minimumWidth: CGFloat = 0
  private var measuredWidth: CGFloat = 0
  private var marked: [(note: EntityID, range: NSRange, dot: Bool, thought: Bool)] = []
  private var noteDots: [EntityID: NoteDot] = [:]

  func configure(_ table: ReaderTableContent) {
    original = table.original
    rowStarts = table.rowStarts
    shares = table.shares
    minimumWidth = CGFloat(table.columns) * ReaderTableContent.minimumColumn
    isEditable = false
    isSelectable = true
    isRichText = true
    drawsBackground = false
    isVerticallyResizable = false
    isHorizontallyResizable = false
    autoresizingMask = []
    textContainer?.widthTracksTextView = false
    textContainer?.heightTracksTextView = false
    textContainer?.lineFragmentPadding = 0
    linkTextAttributes = [.foregroundColor: Tones.ink, .cursor: NSCursor.pointingHand]
    selectedTextAttributes = [.backgroundColor: Tones.selection]
    textStorage?.setAttributedString(table.content)
    delegate = self
  }

  /// The header's tint and cells sit inside the scroll view's rounded hairline border.
  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
  }

  func measure(_ viewportWidth: CGFloat) {
    guard let container = textContainer, let layoutManager else { return }
    let width = max(viewportWidth, minimumWidth)
    guard width != measuredWidth || frame.width != width else { return }
    measuredWidth = width
    fitColumns(to: width)
    container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
    layoutManager.ensureLayout(for: container)
    let used = layoutManager.usedRect(for: container)
    let bottom =
      layoutManager.extraLineFragmentTextContainer === container
      ? min(used.maxY, layoutManager.extraLineFragmentRect.minY) : used.maxY
    setFrameSize(CGSize(width: width, height: ceil(bottom)))
    placeDots()
  }

  private func fitColumns(to width: CGFloat) {
    guard let textStorage, let layoutManager else { return }
    let widths = ReaderTableContent.contentWidths(shares: shares, in: width)
    textStorage.enumerateAttribute(.paragraphStyle, in: textStorage.fullRange) { value, _, _ in
      guard let block = (value as? NSParagraphStyle)?.textBlocks.first as? NSTextTableBlock,
        widths.indices.contains(block.startingColumn)
      else { return }
      block.setContentWidth(widths[block.startingColumn], type: .absoluteValueType)
    }
    layoutManager.invalidateLayout(forCharacterRange: textStorage.fullRange, actualCharacterRange: nil)
  }

  func rects(of range: NSRange) -> [CGRect] {
    guard let container = textContainer, let layoutManager, range.length > 0 else { return [] }
    let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
    var rects: [CGRect] = []
    layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, line, _ in
      let part = NSIntersectionRange(line, glyphs)
      rects.append(layoutManager.boundingRect(forGlyphRange: part, in: container))
    }
    return rects
  }

  func top(of originalOffset: Int) -> CGFloat? {
    guard NSLocationInRange(originalOffset, original) else { return nil }
    return rects(of: NSRange(location: originalOffset - original.location, length: 1)).first?.minY
  }

  func originalOffset(near y: CGFloat) -> Int {
    let row = rowStarts.last { (rects(of: NSRange(location: $0, length: 1)).first?.minY ?? .infinity) <= y + 1 }
    return original.location + (row ?? 0)
  }

  func placeMarks(_ marks: [ReaderMark]) {
    guard let layoutManager, let textStorage else { return }
    let local = marks.compactMap { mark -> (note: EntityID, range: NSRange, dot: Bool, thought: Bool)? in
      guard let source = mark.original else { return nil }
      let part = NSIntersectionRange(source, original)
      guard part.length > 0 else { return nil }
      let range = NSRange(location: part.location - original.location, length: part.length)
      return (mark.note, range, mark.marginMark, mark.thought != nil)
    }
    for key in [NSAttributedString.Key.backgroundColor, .underlineStyle, .underlineColor] {
      layoutManager.removeTemporaryAttribute(key, forCharacterRange: textStorage.fullRange)
    }
    for mark in local {
      layoutManager.addTemporaryAttribute(
        .backgroundColor, value: Tones.Marked.readerBand, forCharacterRange: mark.range)
      guard mark.thought else { continue }
      layoutManager.addTemporaryAttributes(
        [.underlineStyle: NSUnderlineStyle.thick.rawValue, .underlineColor: Tones.Marked.fill],
        forCharacterRange: mark.range
      )
    }
    marked = local
    if measuredWidth > 0 { placeDots() }
  }

  private func placeDots() {
    var placed: [EntityID: NoteDot] = [:]
    for mark in marked where mark.dot {
      guard let last = rects(of: mark.range).last else { continue }
      let dot = noteDots[mark.note] ?? NoteDot()
      dot.frame = CGRect(x: last.maxX, y: last.maxY + 1, width: NoteDot.size, height: NoteDot.size)
      if dot.superview == nil {
        dot.clicked = { [weak self] in self?.reader?.markClicked(mark.note) }
        addSubview(dot)
      }
      placed[mark.note] = dot
    }
    for (id, dot) in noteDots where placed[id] == nil { dot.removeFromSuperview() }
    noteDots = placed
  }

  override func mouseDown(with event: NSEvent) {
    super.mouseDown(with: event)
    if selectedRange().length == 0 {
      let point = convert(event.locationInWindow, from: nil)
      if let mark = marked.first(where: { rects(of: $0.range).contains { $0.contains(point) } }) {
        reader?.markClicked(mark.note)
        return
      }
    }
    reader?.tableSelectionEnded(self)
  }

  func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
    guard let url = link as? URL ?? (link as? String).flatMap(URL.init(string:)) else { return false }
    reader?.tableLinkOpened(url)
    return true
  }
}
