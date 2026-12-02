import AppKit
import SwiftUI

/// A field for writing Markdown, set as it is typed. Its text is plain: what is pasted keeps only its words.
struct MarkdownField: NSViewRepresentable {
  @Binding var text: String
  /// Whether the keyboard is in the field; setting it puts the keyboard there.
  @Binding var focused: Bool
  var editable = true
  var size: CGFloat = 13.5
  /// Escape in the field.
  var escape: () -> Void = {}

  func makeCoordinator() -> Coordinator {
    Coordinator(field: self)
  }

  func makeNSView(context: Context) -> NSScrollView {
    let view = MarkdownTextView()
    view.isRichText = false
    view.importsGraphics = false
    view.allowsUndo = true
    view.drawsBackground = false
    view.isAutomaticQuoteSubstitutionEnabled = false
    view.isAutomaticDashSubstitutionEnabled = false
    view.textContainerInset = .zero
    view.textContainer?.lineFragmentPadding = Size.textEditorLinePadding
    view.textContainer?.widthTracksTextView = true
    view.isVerticallyResizable = true
    view.autoresizingMask = [.width]
    view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    view.typingAttributes = MarkdownTyping.plain(size: size)
    view.insertionPointColor = Tones.ink
    view.string = text
    view.delegate = context.coordinator
    view.focusChanged = { [coordinator = context.coordinator] in coordinator.focusChanged($0) }
    view.escape = { [coordinator = context.coordinator] in coordinator.field.escape() }
    restyle(view)
    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.scrollerStyle = .overlay
    scroll.documentView = view
    return scroll
  }

  func updateNSView(_ scroll: NSScrollView, context: Context) {
    context.coordinator.field = self
    guard let view = scroll.documentView as? MarkdownTextView else { return }
    view.isEditable = editable
    view.isSelectable = editable
    if view.string != text {
      view.string = text
      restyle(view)
    }
    if focused, editable, view.window?.firstResponder !== view {
      Task { @MainActor in view.window?.makeFirstResponder(view) }
    }
  }

  private func restyle(_ view: NSTextView) {
    guard let storage = view.textStorage else { return }
    MarkdownTyping.style(storage, size: size)
    view.typingAttributes = MarkdownTyping.plain(size: size)
  }

  @MainActor
  final class Coordinator: NSObject, NSTextViewDelegate {
    var field: MarkdownField

    init(field: MarkdownField) {
      self.field = field
    }

    func textDidChange(_ notification: Notification) {
      guard let view = notification.object as? NSTextView else { return }
      field.text = view.string
      if !view.hasMarkedText() { field.restyle(view) }
    }

    func focusChanged(_ focused: Bool) {
      if field.focused != focused { field.focused = focused }
    }
  }
}

/// The text view under `MarkdownField`, saying when the keyboard comes and goes and when Escape is pressed.
final class MarkdownTextView: NSTextView {
  var focusChanged: (Bool) -> Void = { _ in }
  var escape: () -> Void = {}

  override func becomeFirstResponder() -> Bool {
    let became = super.becomeFirstResponder()
    if became { focusChanged(true) }
    return became
  }

  override func resignFirstResponder() -> Bool {
    let resigned = super.resignFirstResponder()
    if resigned { focusChanged(false) }
    return resigned
  }

  override func cancelOperation(_ sender: Any?) {
    escape()
  }
}
