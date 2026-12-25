import LociModel
import SwiftUI

/// The chat page of the panel beside an item: the reader's questions in quiet bubbles on the right, the tool
/// model's answers as plain text on the page, the answer being written growing in place, and a field to ask in.
/// Empty, it offers a few questions to start with where the first would go.
struct ChatPanel: View {
  @Environment(\.host) private var host
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.openPlace) private var openPlace
  @Environment(\.showFailure) private var showFailure
  @Environment(\.locale) private var locale
  let item: Item
  @State private var feed: Feed<ChatPage>?
  @State private var draft = ""

  private var page: ChatPage? { feed?.value }
  private var messages: [ChatMessage] { page?.messages ?? [] }
  private var configured: Bool { page?.model != nil }

  var body: some View {
    VStack(spacing: 0) {
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 20) {
            ForEach(messages) { message in
              ChatLine(message: message)
            }
            answer
            Color.clear.frame(height: 1).id(Self.end)
          }
          .padding(.horizontal, Spacing.m)
          .padding(.top, Spacing.xs)
          .padding(.bottom, Spacing.s)
        }
        .scrollIndicators(.never)
        .defaultScrollAnchor(.bottom)
        .onChange(of: growth) { proxy.scrollTo(Self.end, anchor: .bottom) }
      }
      .overlay(alignment: .bottomTrailing) {
        if page != nil, messages.isEmpty, page?.answer == nil, configured {
          ChatStarters(kind: item.kind, locale: locale, ask: ask).padding(.horizontal, Spacing.m)
            .padding(.bottom, Spacing.s)
        }
      }
      foot
    }
    .subscribing(ItemChat(item: item.id), into: $feed)
  }

  private static let end = "end"

  /// What changes as the chat grows, so the view keeps to its foot.
  private var growth: [Int] {
    let writing = if case .writing(let text) = page?.answer { text.count } else { -1 }
    return [messages.count, writing]
  }

  @ViewBuilder private var answer: some View {
    switch page?.answer {
    case .writing(let text):
      if text.isEmpty { WritingDots() } else { AnswerText(markdown: text) }
    case .failed(let reason):
      ChatFailure(reason: reason) { run(AnswerAgain(item: item.id)) }
    case nil:
      if page?.unanswered == true {
        ChatFailure(reason: nil) { run(AnswerAgain(item: item.id)) }
      }
    }
  }

  @ViewBuilder private var foot: some View {
    if page != nil, !configured {
      Button {
        openPlace(.settings(.models))
      } label: {
        Label {
          Text(.loci("keypoints.configureModels"))
        } icon: {
          Image(systemName: Symbols.models)
        }
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(Palette.inkMuted)
        .frame(maxWidth: .infinity)
        .frame(height: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(PressStyle())
      .padding(Spacing.s)
    } else {
      ChatComposer(
        draft: $draft, writing: isWriting, canClear: !messages.isEmpty || page?.answer != nil,
        enabled: changesAllowed && page != nil, send: { ask(draft) }, clear: { run(ClearChat(item: item.id)) }
      )
      .padding(.horizontal, Spacing.s)
      .padding(.bottom, Spacing.s)
    }
  }

  private var isWriting: Bool {
    if case .writing = page?.answer { true } else { false }
  }

  private func ask(_ question: String) {
    let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !question.isEmpty, !isWriting, changesAllowed else { return }
    draft = ""
    Task {
      do throws(HostError) {
        _ = try await host.run(AskAboutItem(item: item.id, question: question))
      } catch {
        if draft.isEmpty { draft = question }
        showFailure(error)
      }
    }
  }

  private func run<C: Command>(_ command: C) {
    Task {
      do throws(HostError) {
        _ = try await host.run(command)
      } catch {
        showFailure(error)
      }
    }
  }
}

/// One thing said: the reader's question in a quiet bubble on the right, or the model's answer on the page.
private struct ChatLine: View {
  let message: ChatMessage

  var body: some View {
    switch message.role {
    case .reader:
      HStack {
        Spacer(minLength: 44)
        Text(verbatim: message.text)
          .font(.system(size: 13.5))
          .foregroundStyle(Palette.ink)
          .lineSpacing(3)
          .textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 13)
          .padding(.vertical, 8)
          .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Palette.fill))
      }
    case .model:
      AnswerText(markdown: message.text)
    }
  }
}

/// Where the answer will be, before its first words.
private struct WritingDots: View {
  @Environment(\.reducesMotion) private var reduceMotion

  var body: some View {
    TimelineView(.animation(paused: reduceMotion)) { context in
      let phase = context.date.timeIntervalSinceReferenceDate * 2.4
      HStack(spacing: 5) {
        ForEach(0..<3, id: \.self) { index in
          Circle()
            .fill(Palette.Active.fill)
            .frame(width: 5, height: 5)
            .opacity(reduceMotion ? 0.6 : 0.3 + 0.7 * max(0, sin(phase - Double(index) * 0.7)))
        }
      }
    }
    .frame(height: 18)
    .accessibilityHidden(true)
  }
}

/// An answer that did not come, in one line, with asking again.
private struct ChatFailure: View {
  let reason: String?
  let retry: () -> Void
  @State private var hovering = false

  var body: some View {
    HStack(spacing: 7) {
      Image(systemName: Symbols.problem).font(.system(size: 11)).foregroundStyle(Palette.inkFaint)
      if let reason {
        Text(verbatim: reason).foregroundStyle(Palette.inkMuted).lineLimit(1).truncationMode(.tail)
          .help(Text(verbatim: reason))
      }
      Button(action: retry) {
        Text(.loci("chat.retry")).foregroundStyle(hovering ? Palette.ink : Palette.Marked.text)
      }
      .buttonStyle(PressStyle())
      .onHover { hovering = $0 }
      .changesData()
    }
    .font(.system(size: 12))
  }
}

/// A few questions to start a chat with, in outlined bubbles where the first question would go.
private struct ChatStarters: View {
  let kind: Item.Kind
  let locale: Locale
  let ask: (String) -> Void

  private var keys: [String] {
    let about =
      switch kind {
      case .video: "chat.startVideo"
      case .audio: "chat.startPodcast"
      case .article, .paper, .repository, .book: "chat.startArticle"
      }
    let here =
      switch kind {
      case .video, .audio: "chat.startJustSaid"
      case .article, .paper, .repository, .book: "chat.startReading"
      }
    return [about, here, "chat.startRemember"]
  }

  var body: some View {
    VStack(alignment: .trailing, spacing: 8) {
      ForEach(keys, id: \.self) { key in
        Starter(question: LociCopy.string(key, locale: locale)) { ask($0) }
      }
    }
    .frame(maxWidth: .infinity, alignment: .trailing)
  }
}

private struct Starter: View {
  let question: String
  let ask: (String) -> Void
  @State private var hovering = false

  var body: some View {
    Button {
      ask(question)
    } label: {
      Text(verbatim: question)
        .font(.system(size: 13))
        .foregroundStyle(hovering ? Palette.ink : Palette.inkMuted)
        .padding(.horizontal, 13)
        .padding(.vertical, 7)
        .background(
          RoundedRectangle(cornerRadius: 17, style: .continuous).fill(hovering ? Palette.fill : Palette.canvas)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(
            Palette.lineStrong, lineWidth: Size.hairline)
        )
        .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
    }
    .buttonStyle(PressStyle())
    .onHover { hovering = $0 }
    .changesData()
  }
}
