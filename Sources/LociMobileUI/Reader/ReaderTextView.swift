import LociGlance
import LociModel
import SwiftUI

#if canImport(UIKit)
  import UIKit
#endif

/// What the person does in the text: highlights a passage, asks about one, taps a highlight, comes to rest at a
/// place, reaches the end.
struct ReaderActions {
  var highlight: (NSRange) -> Void = { _ in }
  var ask: (NSRange) -> Void = { _ in }
  var tapped: (EntityID) -> Void = { _ in }
  var rested: (Int) -> Void = { _ in }
  var ended: () -> Void = {}
}

/// An article's text in the system's text view, so a passage can be chosen and kept: the system's menu over a
/// choice gains 「划线」 and 「问 <伙伴名>」, a highlight is a tap away from its note, and the place the reader comes to
/// rest at is reported by its first character. Opens at `start` once.
struct ReaderTextView: View {
  let text: NSAttributedString
  let highlights: [(note: EntityID, range: NSRange)]
  let start: Int?
  let insets: EdgeInsets
  let actions: ReaderActions
  @Environment(\.companionName) private var companion

  var body: some View {
    #if canImport(UIKit)
      TextHost(
        text: shown, highlights: highlights, start: start, insets: insets, actions: actions,
        asking: String(localized: .mobile("reader.ask \(companion)")))
    #else
      ScrollView { Text(verbatim: text.string).padding(insets) }
    #endif
  }

  /// The text with each highlight washed in amber.
  private var shown: NSAttributedString {
    let marked = NSMutableAttributedString(attributedString: text)
    for highlight in highlights where NSMaxRange(highlight.range) <= marked.length {
      marked.addAttribute(.backgroundColor, value: Ink.highlight.platform, range: highlight.range)
    }
    return marked
  }
}

#if canImport(UIKit)
  private struct TextHost: UIViewRepresentable {
    let text: NSAttributedString
    let highlights: [(note: EntityID, range: NSRange)]
    let start: Int?
    let insets: EdgeInsets
    let actions: ReaderActions
    let asking: String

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
      context.coordinator.asking = asking
      context.coordinator.highlights = highlights
      let inset = UIEdgeInsets(top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing)
      let changed = !view.attributedText.isEqual(to: text)
      guard changed || view.textContainerInset != inset else { return }
      view.keepingPlace {
        if changed { view.attributedText = text }
        view.textContainerInset = inset
      }
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
      var actions = ReaderActions()
      var asking = ""
      var highlights: [(note: EntityID, range: NSRange)] = []
      let layout = ReadingLayout()
      private var finished = false

      func textView(
        _ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]
      ) -> UIMenu? {
        let highlight = UIAction(title: String(localized: .mobile("reader.highlight"))) { [actions] _ in
          actions.highlight(range)
        }
        let ask = UIAction(title: asking) { [actions] _ in actions.ask(range) }
        return UIMenu(children: [highlight, ask] + suggestedActions)
      }

      @objc func tap(_ recognizer: UITapGestureRecognizer) {
        guard let view = recognizer.view as? UITextView, view.selectedRange.length == 0,
          let position = view.closestPosition(to: recognizer.location(in: view))
        else { return }
        let offset = view.offset(from: view.beginningOfDocument, to: position)
        if let note = ReadingMarks.note(at: offset, in: highlights) { actions.tapped(note) }
      }

      func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
      ) -> Bool { true }

      func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { rest(scrollView) }
      }

      func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { rest(scrollView) }

      private func rest(_ scrollView: UIScrollView) {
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
