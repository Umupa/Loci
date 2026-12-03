import LociGlance
import LociModel
import SwiftUI

/// A conversation as the phone shows it, newest at the foot: the companion's bubbles on the left, the person's on
/// the right, and the reply being written growing a sentence at a time.
struct ChatPage: View {
  @Environment(\.chromeInsets) private var insets
  let conversation: Feed<Conversation>?
  var top: CGFloat?

  var body: some View {
    let rows = conversation?.value.map(ChatLayout.rows) ?? []
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 8) {
        ForEach(rows) { row in
          ChatRowView(row: row, conversation: conversation?.value?.ref)
        }
      }
    }
    .pageMargins(insets)
    .contentMargins(.top, top ?? insets.contentTop, for: .scrollContent)
    .defaultScrollAnchor(.bottom)
    .scrollDismissesKeyboard(.interactively)
  }
}

private struct ChatRowView: View {
  let row: ChatRow
  let conversation: ConversationRef?

  var body: some View {
    switch row {
    case .when(let date):
      Text(verbatim: ChatTime.text(date)).font(Typeface.monoSmall).foregroundStyle(Ink.inkFaint)
        .frame(maxWidth: .infinity).padding(.top, 4).padding(.bottom, 10)
    case .asked(_, let quoted, let text, let pictures):
      VStack(alignment: .trailing, spacing: 6) {
        if let conversation, !pictures.isEmpty {
          SentPictureRow(pictures: pictures, conversation: conversation).padding(.top, 10)
        }
        if !text.isEmpty { YourMessage(quote: quoted?.quote, text: quoted?.question ?? text) }
      }
      .frame(maxWidth: .infinity, alignment: .trailing)
    case .reply(let id, let text, let streaming):
      ReplyMessage(id: id, text: text, streaming: streaming)
    case .aside(_, let ending):
      Aside(ending: ending)
    case .waiting:
      Pulse().padding(.leading, 18).padding(.vertical, 12)
    }
  }
}

/// What the person said, on the right, with the line they asked about above it.
private struct YourMessage: View {
  let quote: String?
  let text: String

  var body: some View {
    VStack(alignment: .trailing, spacing: 6) {
      if let quote {
        HStack(alignment: .top, spacing: 6) {
          QuoteMark()
          Text(verbatim: quote).font(Typeface.small).foregroundStyle(Ink.inkMuted).lineLimit(3)
        }
        .padding(.leading, 11)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
        .background(Ink.fill, in: .rect(cornerRadius: 16, style: .continuous))
      }
      Text(verbatim: text)
        .font(Typeface.bubble).foregroundStyle(Ink.ink).lineSpacing(4)
        .textSelection(.enabled)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Ink.bubbleMine, in: .rect(cornerRadius: Metrics.bubbleCorner, style: .continuous))
    }
    .frame(maxWidth: .infinity, alignment: .trailing)
    .padding(.leading, 60)
    .padding(.top, 10)
  }
}

/// How a turn ended when it did not simply finish, or where the conversation started over: a faint line.
private struct Aside: View {
  let ending: Message.Body

  var body: some View {
    Text(words).font(Typeface.small).foregroundStyle(Ink.inkFaint)
      .frame(maxWidth: .infinity)
      .padding(.vertical, 8)
  }

  private var words: LocalizedStringResource {
    switch ending {
    case .startedOver: .mobile("chat.startedOver")
    case .ended(.interrupted): .mobile("chat.stopped")
    default: .mobile("chat.failed")
    }
  }
}

/// The amber dot that breathes while the companion is answering.
struct Pulse: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var up = false

  var body: some View {
    Circle().fill(Ink.accent).frame(width: 8, height: 8)
      .opacity(up ? 1 : 0.45)
      .offset(y: up && !reduceMotion ? -3 : 0)
      .onAppear {
        withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) { up = true }
      }
      .accessibilityLabel(Text(.mobile("chat.answering")))
  }
}

/// When a stretch of talk began: 「今天 09:12」, 「昨天 21:40」, a date before that.
enum ChatTime {
  static func text(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
    let time = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    if calendar.isDate(date, inSameDayAs: now) { return String(localized: .mobile("chat.today \(time)")) }
    if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday)
    {
      return String(localized: .mobile("chat.yesterday \(time)"))
    }
    return date.formatted(.dateTime.month().day()) + " " + time
  }
}
