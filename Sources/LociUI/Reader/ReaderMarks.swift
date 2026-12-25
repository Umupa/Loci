import AppKit
import LociModel

extension ReaderTextView {
  /// The line's ink area with a little padding, leaving the spacing between lines clear.
  static func band(behind line: CGRect, baseline: CGFloat, font: NSFont) -> CGRect {
    let top = max(line.minY, baseline - font.ascender)
    let bottom = min(line.maxY, baseline - font.descender + 1)
    return CGRect(x: line.minX - 2, y: top, width: line.width + 4, height: bottom - top)
  }

  /// Recomputes highlights only for marks overlapping the visible viewport, skipping offscreen layout.
  func refreshVisibleMarks() {
    guard !marks.isEmpty || !highlights.isEmpty || !markedPictures.isEmpty || !noteDots.isEmpty else { return }
    let visible = visibleMarkRange
    guard visible != lastVisibleMarkRange || frame.width != lastMarkWidth else { return }
    if let visible,
      !marks.contains(where: { NSIntersectionRange($0.range, visible).length > 0 }),
      highlights.isEmpty, markedPictures.isEmpty, noteDots.isEmpty
    {
      lastVisibleMarkRange = visible
      lastMarkWidth = frame.width
      return
    }
    placeVisibleMarks(visible)
  }

  var visibleMarkRange: NSRange? {
    guard let layoutManager = textLayoutManager, let storage = contentStorage,
      let viewport = layoutManager.textViewportLayoutController.viewportRange
    else { return nil }
    let total = textStorage?.length ?? 0
    guard total > 0 else { return nil }
    let start = storage.offset(from: storage.documentRange.location, to: viewport.location)
    let end = storage.offset(from: storage.documentRange.location, to: viewport.endLocation)
    let paddedStart = max(0, start - 512)
    let paddedEnd = min(total, max(paddedStart, end + 512))
    return NSRange(location: paddedStart, length: paddedEnd - paddedStart)
  }

  /// Lays the highlights and note dots over the text where it is now. Called again whenever the text may
  /// have moved.
  func placeMarginMarks(_ marks: [ReaderMark]) {
    if self.marks != marks {
      self.marks = marks
      for table in tables.allObjects { table.placeMarks(marks) }
    }
    placeVisibleMarks(visibleMarkRange)
  }

  func placeVisibleMarks(_ visible: NSRange?) {
    lastVisibleMarkRange = visible
    lastMarkWidth = frame.width
    let activeMarks: [ReaderMark] =
      if let visible {
        marks.filter { NSIntersectionRange($0.range, visible).length > 0 }
      } else {
        marks
      }
    var pictures: [(note: EntityID, frame: CGRect)] = []
    let laidOut = activeMarks.map { mark -> (note: EntityID, rects: [CGRect], bands: [CGRect]) in
      let lines = segments(of: mark.range).filter { line in
        line.rect.width > 0
          && !(textStorage?.attribute(.attachment, at: line.location, effectiveRange: nil)
            is ReaderTableAttachment)
      }
      var framed: [CGRect] = []
      var rects: [CGRect] = []
      var bands: [CGRect] = []
      for line in lines {
        if let frame = pictureFrame(at: line.location) {
          framed.append(frame)
          pictures.append((mark.note, frame))
        } else {
          let band = Self.band(behind: line.rect, baseline: line.baseline, font: font(at: line.location))
          bands.append(band)
          rects.append(line.rect.union(band))
        }
      }
      rects.append(contentsOf: framed)
      return (mark.note, rects, bands)
    }
    let lines = zip(activeMarks, laidOut).filter { $0.0.thought != nil }.flatMap(\.1.bands).map(Self.underline)
    let drawn = highlights.flatMap(\.bands) + markedPictures.map { Self.markedArea(of: $0.frame) }
    let drawing = laidOut.flatMap(\.bands) + pictures.map { Self.markedArea(of: $0.frame) }
    if drawn != drawing || lines != underlines {
      for area in drawn + drawing { setNeedsDisplay(area.insetBy(dx: -1, dy: -2)) }
    }
    highlights = laidOut
    markedPictures = pictures
    underlines = lines
    var placed: [EntityID: NoteDot] = [:]
    for (mark, layout) in zip(activeMarks, laidOut) {
      let note = mark.note
      guard mark.marginMark, let band = layout.bands.last else { continue }
      let size = NoteDot.size
      let frame = CGRect(x: band.maxX - size, y: band.maxY + 2, width: size, height: size)
      let view = noteDots[note] ?? NoteDot(frame: frame)
      if view.superview == nil {
        view.clicked = { [weak self] in self?.markClicked(note) }
        addSubview(view)
      }
      view.frame = frame
      placed[note] = view
    }
    for (note, view) in noteDots where placed[note] == nil { view.removeFromSuperview() }
    noteDots = placed
  }

  /// Updates the highlighted in-page find matches and redraws affected regions without mutating text storage.
  func setSearchMatches(_ ranges: [NSRange], active: Int?) {
    guard searchMatches != ranges || activeSearchIndex != active else { return }
    let oldRects = searchMatchBands + activeSearchBands
    searchMatches = ranges
    activeSearchIndex = active
    refreshSearchBands()
    let newRects = searchMatchBands + activeSearchBands
    for area in oldRects + newRects { setNeedsDisplay(area.insetBy(dx: -2, dy: -2)) }
  }

  func refreshSearchBands() {
    guard !searchMatches.isEmpty else {
      searchMatchBands = []
      activeSearchBands = []
      return
    }
    let visible = visibleMarkRange
    var others: [CGRect] = []
    var current: [CGRect] = []
    for (index, range) in searchMatches.enumerated() {
      if let visible, NSIntersectionRange(range, visible).length == 0 { continue }
      let bands = segments(of: range).map {
        Self.band(behind: $0.rect, baseline: $0.baseline, font: font(at: $0.location))
      }
      if index == activeSearchIndex {
        current.append(contentsOf: bands)
      } else {
        others.append(contentsOf: bands)
      }
    }
    searchMatchBands = others
    activeSearchBands = current
  }

  func drawSearchMatches(in rect: NSRect) {
    if !searchMatchBands.isEmpty {
      Tones.Marked.wash.setFill()
      for band in searchMatchBands where band.intersects(rect) {
        NSBezierPath(roundedRect: band, xRadius: 3, yRadius: 3).fill()
      }
    }
    if !activeSearchBands.isEmpty {
      Tones.Marked.flash.setFill()
      for band in activeSearchBands where band.intersects(rect) {
        NSBezierPath(roundedRect: band, xRadius: 3, yRadius: 3).fill()
      }
    }
  }

  /// The code block under `point`, with its visual frame in this view's coordinates.
  func codeSpot(at point: CGPoint) -> ReaderCodeSpot? {
    guard !codeBlocks.isEmpty, let location = offset(at: point),
      let block = codeBlocks.first(where: { NSLocationInRange(location, $0.range) }),
      let layoutManager = textLayoutManager, let storage = contentStorage,
      let firstLoc = storage.location(storage.documentRange.location, offsetBy: block.range.location),
      let lastLoc = storage.location(
        storage.documentRange.location, offsetBy: max(block.range.location, NSMaxRange(block.range) - 1)),
      let firstFragment = layoutManager.textLayoutFragment(for: firstLoc),
      let lastFragment = layoutManager.textLayoutFragment(for: lastLoc)
    else { return nil }
    let columnWidth = textContainer?.size.width ?? bounds.width
    let x = textContainerOrigin.x
    let top = firstFragment.layoutFragmentFrame.minY + textContainerOrigin.y
    let bottom = lastFragment.layoutFragmentFrame.maxY + textContainerOrigin.y
    let frame = CGRect(x: x, y: top, width: columnWidth, height: max(24, bottom - top))
    guard frame.insetBy(dx: -ReadingStyle.codePadding, dy: -ReadingStyle.codePadding).contains(point) else {
      return nil
    }
    return ReaderCodeSpot(block: block, frame: frame)
  }
}
