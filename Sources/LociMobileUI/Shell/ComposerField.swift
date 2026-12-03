import LociGlance
import SwiftUI

#if canImport(UIKit)
  import UIKit
#endif

/// What text arriving in the composer does: Return, on the soft keyboard or a hardware one, sends what is
/// written; while the keyboard is still composing a word, as pinyin does before a choice, it puts the word in.
/// Shift-Return's line break, pasted lines and words are typed as they are.
enum ComposerKey: Equatable {
  case send
  case type

  init(inserting text: String, composing: Bool, breakingLine: Bool = false) {
    self = text == "\n" && !composing && !breakingLine ? .send : .type
  }
}

/// The words of the composer: one line growing to five, the placeholder while it is empty, Return to send and
/// Shift-Return on a hardware keyboard to break the line.
struct ComposerField: View {
  @Binding var text: String
  @Binding var focused: Bool
  let placeholder: String
  let send: () -> Void

  var body: some View {
    #if canImport(UIKit)
      ComposerTextHost(text: $text, focused: $focused, placeholder: placeholder, send: send)
    #else
      TextField(placeholder, text: $text, axis: .vertical)
        .font(.system(size: 16))
        .lineLimit(1...5)
        .onSubmit(send)
    #endif
  }
}

#if canImport(UIKit)
  private struct ComposerTextHost: UIViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool
    let placeholder: String
    let send: () -> Void

    static let font = UIFont.systemFont(ofSize: 16)
    static let lines: CGFloat = 5

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ComposerTextView {
      let view = ComposerTextView()
      view.font = Self.font
      view.textColor = Ink.ink.platform
      view.backgroundColor = .clear
      view.textContainerInset = .zero
      view.textContainer.lineFragmentPadding = 0
      view.isScrollEnabled = false
      view.returnKeyType = .send
      view.delegate = context.coordinator
      view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      return view
    }

    func updateUIView(_ view: ComposerTextView, context: Context) {
      context.coordinator.host = self
      if view.markedTextRange == nil, view.text != text { view.text = text }
      view.placeholder = placeholder
      if focused, !view.isFirstResponder {
        Task { @MainActor in view.becomeFirstResponder() }
      } else if !focused, view.isFirstResponder {
        view.resignFirstResponder()
      }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: ComposerTextView, context: Context) -> CGSize? {
      let width = proposal.width ?? 240
      let needed = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
      let most = (Self.font.lineHeight * Self.lines).rounded(.up)
      view.isScrollEnabled = needed > most
      return CGSize(width: width, height: max(Self.font.lineHeight.rounded(.up), min(needed, most)))
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
      var host: ComposerTextHost?

      func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        let breaking = (view as? ComposerTextView)?.breakingLine == true
        guard ComposerKey(inserting: text, composing: view.markedTextRange != nil, breakingLine: breaking) == .send
        else { return true }
        host?.send()
        return false
      }

      func textViewDidChange(_ view: UITextView) {
        host?.text = view.text
        (view as? ComposerTextView)?.showPlaceholder()
      }

      func textViewDidBeginEditing(_ view: UITextView) {
        if host?.focused == false { host?.focused = true }
      }

      func textViewDidEndEditing(_ view: UITextView) {
        if host?.focused == true { host?.focused = false }
      }
    }
  }

  /// A text view with a placeholder, which the reader hears as its label, and Shift-Return on a hardware keyboard
  /// breaking the line where the cursor is, ahead of Return sending.
  final class ComposerTextView: UITextView {
    private let hint = UILabel()
    /// Whether the line break arriving now is Shift-Return's, which stays.
    private(set) var breakingLine = false

    var placeholder = "" {
      didSet {
        hint.text = placeholder
        accessibilityLabel = placeholder
      }
    }

    override var text: String! {
      didSet { showPlaceholder() }
    }

    init() {
      super.init(frame: .zero, textContainer: nil)
      hint.font = ComposerTextHost.font
      hint.textColor = .placeholderText
      hint.isAccessibilityElement = false
      hint.translatesAutoresizingMaskIntoConstraints = false
      addSubview(hint)
      NSLayoutConstraint.activate([
        hint.leadingAnchor.constraint(equalTo: leadingAnchor),
        hint.topAnchor.constraint(equalTo: topAnchor),
        hint.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor),
      ])
    }

    required init?(coder: NSCoder) { nil }

    func showPlaceholder() {
      hint.isHidden = !text.isEmpty
    }

    override var keyCommands: [UIKeyCommand]? {
      let lineBreak = UIKeyCommand(input: "\r", modifierFlags: .shift, action: #selector(breakLine))
      lineBreak.wantsPriorityOverSystemBehavior = true
      return [lineBreak] + (super.keyCommands ?? [])
    }

    @objc private func breakLine() {
      breakingLine = true
      insertText("\n")
      breakingLine = false
    }
  }
#endif
