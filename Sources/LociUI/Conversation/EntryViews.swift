import LociModel
import SwiftUI

/// What the person said, under the passage it asks about; the passage shows where it was read.
struct AskedMessage: View {
  @Environment(\.locale) private var locale
  let prompt: Prompt
  let courseLessons: [Lesson]
  let revealPassage: @MainActor (Locator) -> Void

  var body: some View {
    let words = prompt.bubbleText(in: locale, courseLessons: courseLessons)
    let quoted = prompt.lineQuestion(words)
    VStack(alignment: .leading, spacing: 6) {
      if let quoted {
        QuotedLine(text: quoted.quote).padding(.top, 2)
      }
      if let passage = prompt.passage {
        Button {
          revealPassage(passage.locator)
        } label: {
          QuotedLine(text: passage.excerpt, pictures: !passage.pictures.isEmpty)
        }
        .buttonStyle(.plain)
        .padding(.top, 2)
      }
      Text(verbatim: quoted?.question ?? words).textSelection(.enabled)
    }
  }
}

/// Quoted words in serif, behind a thin amber bar; a picture among them shows as a picture symbol first.
struct QuotedLine: View {
  let text: String
  var pictures = false

  var body: some View {
    HStack(alignment: .top, spacing: 9) {
      Rectangle().fill(Palette.accent).frame(width: 2)
      if pictures {
        Image(systemName: Symbols.picture).font(Typography.body).foregroundStyle(Palette.accentInk)
      }
      Text(serif: text, Typography.quote)
        .foregroundStyle(Palette.inkMuted)
        .lineSpacing(3)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .fixedSize(horizontal: false, vertical: true)
    .contentShape(Rectangle())
  }
}

/// What Loci says when a turn did not finish: one sentence, with the agent's reason when it gave one.
struct EndedTurn: View {
  let ending: TurnEnding

  var body: some View {
    switch ending {
    case .interrupted: Text(.loci("ended.interrupted"))
    case .failed(let reason):
      if let cause = Self.cause(in: reason) {
        Text(.loci("ended.failedBecause \(cause)"))
      } else {
        Text(.loci("ended.failed"))
      }
    case .unstarted(let provider, let failure): Self.unstarted(provider, failure)
    }
  }

  /// The last line the agent said about the failure, where a traceback or log ends with its cause; `nil`
  /// when it said nothing. Cut to a sentence's length.
  nonisolated static func cause(in reason: String) -> String? {
    let line = reason.split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .last { !$0.isEmpty }
    guard let line else { return nil }
    let limit = 240
    return line.count > limit ? String(line.prefix(limit - 1)) + "…" : line
  }

  /// Why Loci's agent did not start, beginning with the agent's name.
  static func unstarted(_ provider: Provider, _ failure: AgentStartFailure) -> Text {
    let said: LocalizedStringResource =
      switch failure {
      case .notInstalled: .loci("conversation.agentNotInstalled")
      case .wouldNotStart: .loci("conversation.agentWouldNotStart")
      }
    return Text(joining: Text(Agents.label(of: provider)), Text(verbatim: " "), Text(said))
  }
}

/// Beside the last bubble of a finished answer: copy all of it. Shows while the pointer is over the answer.
struct AnswerActions: View {
  let text: String
  let reply: EntityID
  let pointed: PointedAnswer
  @Environment(\.showsCopyButtons) private var showsCopyButtons

  var body: some View {
    CopyButton { CopyButton.put(text) }
      .opacity(pointed.id == reply || showsCopyButtons ? 1 : 0)
  }
}

/// The answer the pointer is over. Only each answer's actions read it, so moving the pointer across the
/// conversation draws nothing else again.
@MainActor @Observable final class PointedAnswer {
  private(set) var id: EntityID?

  func hovering(_ inside: Bool, over reply: EntityID?) {
    if inside {
      if id != reply { id = reply }
    } else if id == reply, reply != nil {
      id = nil
    }
  }
}

/// The first row of a conversation in view, which nothing draws from.
@MainActor final class VisibleRow {
  var id: TalkRow.ID?
}

/// The question and its answer went into the highlight.
struct SavedChip: View {
  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: Symbols.done).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.accentInk)
      Text(.loci("conversation.saved")).font(.system(size: 11.5)).foregroundStyle(Palette.inkMuted)
    }
    .frame(height: 24)
    .padding(.leading, 8)
    .padding(.trailing, 10)
    .background(Capsule().fill(Palette.tint))
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Where the conversation started over, between the messages.
struct StartedOverLine: View {
  var body: some View {
    HStack(spacing: Spacing.s) {
      Rectangle().fill(Palette.line).frame(height: Size.hairline)
      Text(.loci("conversation.startedOver")).fixedSize()
      Rectangle().fill(Palette.line).frame(height: Size.hairline)
    }
    .padding(.vertical, Spacing.xs)
    .font(.system(size: 11, weight: .medium))
    .foregroundStyle(Palette.inkFaint)
    .frame(maxWidth: .infinity)
  }
}
