import LociModel
import SwiftUI

#if canImport(UIKit)
  import UIKit
#endif

/// What the person does in the text: highlights a passage, taps a highlight or anywhere else, starts scrolling,
/// scrolls through a share of it, comes to rest at a place, reaches the end.
struct ReaderActions {
  var highlight: (NSRange) -> Void = { _ in }
  var tapped: (EntityID) -> Void = { _ in }
  var touched: (CGFloat, CGFloat) -> Void = { _, _ in }
  var began: () -> Void = {}
  var scrolled: (Double) -> Void = { _ in }
  var rested: (Int) -> Void = { _ in }
  var ended: () -> Void = {}
}

/// A move to a share of the text, as the progress bar is let go; each has its own number, so going to the same
/// share twice goes twice.
struct ReadingJump: Equatable {
  let share: Double
  let number: Int
}

/// An article's text in the system's text view, so a passage can be chosen and kept: the system's menu over a
/// choice gains 「划线」, a highlight is a tap away from its note, and the place the reader comes to rest at is
/// reported by its first character. Opens at `start` once, and goes to each `jump`.
struct ReaderTextView: View {
  let text: NSAttributedString
  let highlights: [(note: EntityID, range: NSRange)]
  let start: Int?
  var jump: ReadingJump?
  let insets: EdgeInsets
  let actions: ReaderActions

  var body: some View {
    #if canImport(UIKit)
      TextHost(text: text, highlights: highlights, start: start, jump: jump, insets: insets, actions: actions)
    #else
      ScrollView { Text(verbatim: text.string).padding(insets) }
    #endif
  }
}

#if canImport(UIKit)
  private struct TextHost: UIViewRepresentable {
    let text: NSAttributedString
    let highlights: [(note: EntityID, range: NSRange)]
    let start: Int?
    let jump: ReadingJump?
    let insets: EdgeInsets
    let actions: ReaderActions

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ReadingTextView {
      let view = ReadingTextView(usingTextLayoutManager: true)
      view.isEditable = false
      view.isSelectable = true
      view.backgroundColor = .clear
      view.textContainer.lineFragmentPadding = 0
      view.showsVerticalScrollIndicator = false
      view.linkTextAttributes = [
        .foregroundColor: Ink.ink.platform,
        .underlineStyle: NSUnderlineStyle.single.rawValue,
        .underlineColor: Ink.accent.platform,
      ]
      view.delegate = context.coordinator
      view.textLayoutManager?.delegate = context.coordinator.layout
      view.pendingStart = start
      let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
      tap.delegate = context.coordinator
      view.addGestureRecognizer(tap)
      return view
    }

    func updateUIView(_ view: ReadingTextView, context: Context) {
      context.coordinator.actions = actions
      context.coordinator.highlights = highlights
      if let jump, jump != context.coordinator.jumped {
        context.coordinator.jumped = jump
        context.coordinator.go(to: jump.share, in: view)
      }
      let inset = UIEdgeInsets(top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing)
      let textID = ObjectIdentifier(text)
      let ranges = highlights.map(\.range)
      let textChanged = context.coordinator.renderedTextID != textID
      let highlightsChanged = context.coordinator.renderedHighlights != ranges
      let insetChanged = view.textContainerInset != inset
      guard textChanged || highlightsChanged || insetChanged else { return }
      if textChanged || insetChanged {
        view.keepingPlace {
          if textChanged {
            view.attributedText = text
            context.coordinator.renderedTextID = textID
            context.coordinator.applyHighlights(previous: [], current: ranges, in: view)
            context.coordinator.renderedHighlights = ranges
          }
          view.textContainerInset = inset
        }
      }
      if !textChanged && highlightsChanged {
        context.coordinator.applyHighlights(
          previous: context.coordinator.renderedHighlights, current: ranges, in: view)
        context.coordinator.renderedHighlights = ranges
      }
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
      var actions = ReaderActions()
      var highlights: [(note: EntityID, range: NSRange)] = []
      var renderedTextID: ObjectIdentifier?
      var renderedHighlights: [NSRange] = []
      var jumped: ReadingJump?
      let layout = ReadingLayout()
      private var finished = false

      /// Updates highlight shading via TextKit 2 rendering attributes so adding or removing a highlight never
      /// copies the full attributed text or triggers a full layout pass.
      func applyHighlights(previous: [NSRange], current: [NSRange], in view: UITextView) {
        guard let layoutManager = view.textLayoutManager,
          let contentManager = layoutManager.textContentManager
        else { return }
        let length = view.attributedText.length
        let previousSet = Set(previous)
        let currentSet = Set(current)
        let removed = previousSet.subtracting(currentSet)
        let added = currentSet.subtracting(previousSet)
        for range in removed where NSMaxRange(range) <= length {
          if let textRange = Self.textRange(for: range, in: contentManager) {
            layoutManager.removeRenderingAttribute(.backgroundColor, for: textRange)
          }
        }
        let toAdd: [NSRange] =
          if removed.isEmpty {
            Array(added)
          } else {
            current.filter { range in
              added.contains(range) || removed.contains { NSIntersectionRange($0, range).length > 0 }
            }
          }
        for range in toAdd where NSMaxRange(range) <= length {
          if let textRange = Self.textRange(for: range, in: contentManager) {
            layoutManager.addRenderingAttribute(.backgroundColor, value: Ink.highlight.platform, for: textRange)
          }
        }
      }

      private static func textRange(
        for nsRange: NSRange, in contentManager: NSTextContentManager
      ) -> NSTextRange? {
        let origin = contentManager.documentRange.location
        guard let start = contentManager.location(origin, offsetBy: nsRange.location),
          let end = contentManager.location(start, offsetBy: nsRange.length)
        else { return nil }
        return NSTextRange(location: start, end: end)
      }

      func textView(
        _ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]
      ) -> UIMenu? {
        let highlight = UIAction(title: String(localized: .mobile("reader.highlight"))) { [actions] _ in
          actions.highlight(range)
        }
        return UIMenu(children: [highlight] + suggestedActions)
      }

      @objc func tap(_ recognizer: UITapGestureRecognizer) {
        guard let view = recognizer.view as? UITextView, view.selectedRange.length == 0,
          let position = view.closestPosition(to: recognizer.location(in: view))
        else { return }
        let offset = view.offset(from: view.beginningOfDocument, to: position)
        if let note = ReadingMarks.note(at: offset, in: highlights) {
          actions.tapped(note)
        } else if offset >= view.attributedText.length
          || view.attributedText.attribute(.link, at: offset, effectiveRange: nil) == nil
        {
          actions.touched(recognizer.location(in: view).x, view.bounds.width)
        }
      }

      func go(to share: Double, in view: UITextView) {
        let top = -view.adjustedContentInset.top
        let most = max(view.contentSize.height - view.bounds.height + view.adjustedContentInset.bottom, top)
        view.setContentOffset(CGPoint(x: 0, y: top + (most - top) * min(max(share, 0), 1)), animated: false)
        rest(view)
      }

      func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { actions.began() }

      func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let top = -scrollView.adjustedContentInset.top
        let most = scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom
        guard most > top else { return }
        actions.scrolled(Double((scrollView.contentOffset.y - top) / (most - top)))
      }

      func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
      ) -> Bool { true }

      func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { rest(scrollView) }
      }

      func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { rest(scrollView) }

      func rest(_ scrollView: UIScrollView) {
        guard let view = scrollView as? UITextView else { return }
        let top = CGPoint(
          x: view.textContainerInset.left + 4, y: view.contentOffset.y + view.adjustedContentInset.top + 8)
        if let position = view.closestPosition(to: top) {
          actions.rested(view.offset(from: view.beginningOfDocument, to: position))
        }
        let bottom = view.contentOffset.y + view.bounds.height
        if !finished, bottom >= view.contentSize.height - 40 {
          finished = true
          actions.ended()
        }
      }
    }
  }

  /// The text view, scrolled to where reading resumes once it has laid its text out.
  final class ReadingTextView: UITextView {
    var pendingStart: Int?

    /// Makes `change` to the text or its margins and keeps the line at the top of the screen where it was, so a
    /// picture arriving above it, or the window changing width, does not move what is being read.
    func keepingPlace(_ change: () -> Void) {
      let top = contentOffset.y + adjustedContentInset.top
      guard pendingStart == nil, top > 1,
        let position = closestPosition(to: CGPoint(x: textContainerInset.left + 4, y: top))
      else {
        change()
        return
      }
      let offset = self.offset(from: beginningOfDocument, to: position)
      let before = caretRect(for: position).minY - top
      change()
      layoutIfNeeded()
      guard let after = self.position(from: beginningOfDocument, offset: offset) else { return }
      let line = caretRect(for: after).minY
      guard line.isFinite else { return }
      let most = max(contentSize.height - bounds.height + adjustedContentInset.bottom, -adjustedContentInset.top)
      let y = min(max(line - before - adjustedContentInset.top, -adjustedContentInset.top), most)
      setContentOffset(CGPoint(x: contentOffset.x, y: y), animated: false)
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard let start = pendingStart, bounds.height > 0, attributedText.length > 0 else { return }
      pendingStart = nil
      guard start > 0, let position = self.position(from: beginningOfDocument, offset: start),
        let range = textRange(from: position, to: position)
      else { return }
      let line = firstRect(for: range)
      guard line.minY.isFinite else { return }
      let top = max(0, min(line.minY - textContainerInset.top - 12, contentSize.height - bounds.height))
      setContentOffset(CGPoint(x: 0, y: top), animated: false)
    }
  }
#endif
