import LociGlance
import LociModel
import SwiftUI

/// The glass field floating at the foot of the pages: what the person says to the companion, a line of a panel
/// quoted above it when they ask about one, and the button that sends it or stops the reply.
struct ComposerBar: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.host) private var host
  @Environment(\.locale) private var locale
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.companionName) private var companion
  let conversation: ConversationRef
  /// Whether the companion is answering in this conversation now.
  let running: Bool
  /// Whether the conversation is the page shown, so a reply can be stopped from here.
  var showsConversation = true
  /// After a message went: the main conversation's page is shown.
  var sent: () -> Void = {}
  @State private var text = ""
  @State private var shiftReturn = false
  @FocusState private var focused: Bool

  var body: some View {
    VStack(spacing: 2) {
      if let quote = shell.quote, conversation == .main {
        QuoteChip(text: quote) {
          withAnimation(Motion.spring(reduced: reduceMotion)) {
            shell.quote = nil
            shell.passage = nil
          }
        }
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
      HStack(spacing: 4) {
        TextField(text: $text, axis: .vertical) { Text(placeholder) }
          .font(Typeface.body)
          .foregroundStyle(Ink.ink)
          .lineLimit(1...5)
          .focused($focused)
          .padding(.leading, 16)
          .padding(.vertical, 12)
          .submitLabel(.send)
          .onSubmit(send)
          .onKeyPress(.return, phases: .down) { press in
            guard !press.modifiers.contains(.shift) else {
              shiftReturn = true
              return .ignored
            }
            send()
            return .handled
          }
          .onChange(of: text) { old, new in
            defer { shiftReturn = false }
            guard !shiftReturn, let key = ComposerReturn(from: old, to: new) else { return }
            text = key.text
            send()
          }
        button
      }
    }
    .padding(5)
    .lociGlass(in: .rect(cornerRadius: 29, style: .continuous))
    .onChange(of: shell.focusRequest) { focused = true }
  }

  @ViewBuilder private var button: some View {
    let empty = text.allSatisfy(\.isWhitespace)
    if running && empty && showsConversation {
      round("stop.fill", label: .mobile("composer.stop"), amber: false) {
        Task { _ = try? await host.run(StopTurn(in: conversation)) }
      }
    } else if !empty {
      round("arrow.up", label: .mobile("composer.send"), amber: true, action: send)
        .disabled(running)
        .opacity(running ? 0.4 : 1)
        .transition(.scale.combined(with: .opacity))
    }
  }

  private func round(
    _ symbol: String, label: LocalizedStringResource, amber: Bool, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: amber ? 18 : 14, weight: .bold))
        .foregroundStyle(amber ? AnyShapeStyle(Ink.onAccent) : AnyShapeStyle(Ink.ink))
        .frame(width: 42, height: 42)
        .background(amber ? AnyShapeStyle(Ink.accent) : AnyShapeStyle(Ink.fillStrong), in: .circle)
    }
    .buttonStyle(.plain)
    .pointerLift()
    .accessibilityLabel(Text(label))
  }

  private var placeholder: LocalizedStringResource {
    return shell.makingPanel && conversation == .main
      ? .mobile("composer.newPanel \(companion)") : .mobile("composer.placeholder \(companion)")
  }

  private func send() {
    let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !words.isEmpty, !running else { return }
    let message = outgoing(words)
    text = ""
    let quote = shell.quote
    let passage = conversation == .main ? shell.passage : nil
    let making = shell.makingPanel
    shell.quote = nil
    shell.passage = nil
    shell.makingPanel = false
    Task {
      do {
        _ = try await host.run(SendMessage(to: conversation, text: message, passage: passage))
        sent()
      } catch {
        text = words
        shell.quote = quote
        shell.passage = passage
        shell.makingPanel = making
      }
    }
  }

  private func outgoing(_ words: String) -> String {
    guard conversation == .main else { return words }
    if shell.makingPanel { return NewPanelRequest.message(words, locale: locale) }
    if shell.passage != nil { return words }
    if let quote = shell.quote { return QuotedQuestion(quote: quote, question: words).message }
    return words
  }
}

/// The line asked about, above the composer, with a button that drops it.
struct QuoteChip: View {
  let text: String
  let dismiss: () -> Void

  var body: some View {
    HStack(spacing: 8) {
      QuoteMark()
      Text(verbatim: text).font(Typeface.small).foregroundStyle(Ink.inkMuted).lineLimit(1)
      Spacer(minLength: 0)
      Button(action: dismiss) {
        Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.inkFaint)
          .frame(width: 28, height: 28)
      }
      .buttonStyle(.plain)
      .keyboardShortcut(.cancelAction)
      .accessibilityLabel(Text(.mobile("composer.dropQuote")))
    }
    .padding(.leading, 12)
    .padding(.trailing, 4)
    .padding(.vertical, 4)
    .background(Ink.fill, in: .rect(cornerRadius: 20, style: .continuous))
    .padding([.horizontal, .top], 4)
  }
}

/// The amber closing quote mark that opens a quoted line.
struct QuoteMark: View {
  var body: some View {
    Text(verbatim: "\u{201D}").font(.system(size: 22, weight: .bold, design: .serif)).foregroundStyle(Ink.accent)
      .frame(height: 14, alignment: .top)
  }
}
