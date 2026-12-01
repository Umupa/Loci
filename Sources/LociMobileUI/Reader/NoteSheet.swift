import LociGlance
import LociModel
import SwiftUI

/// A highlight opened: the words marked, the person's thought on them, the questions the companion answered
/// about them, and the way to ask another or let the highlight go.
struct NoteSheet: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.host) private var host
  @Environment(\.mac) private var mac
  @Environment(\.dismiss) private var dismiss
  @Environment(\.companionName) private var companion
  let note: Note
  let item: EntityID
  @State private var thought: String

  init(note: Note, item: EntityID) {
    self.note = note
    self.item = item
    _thought = State(initialValue: note.thought ?? "")
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        if let excerpt = note.excerpt {
          HStack(alignment: .top, spacing: 10) {
            Rectangle().fill(Ink.accent).frame(width: 2.5)
            Text(verbatim: excerpt).font(.system(size: 17, design: .serif)).foregroundStyle(Ink.ink).lineSpacing(4)
          }
          .fixedSize(horizontal: false, vertical: true)
        }
        TextField(text: $thought, axis: .vertical) { Text(.mobile("note.thought")) }
          .font(Typeface.body)
          .foregroundStyle(Ink.ink)
          .lineLimit(1...6)
          .padding(14)
          .background(Ink.fill, in: .rect(cornerRadius: 16, style: .continuous))
          .onSubmit(saveThought)
          .disabled(mac?.isOffline == true)
        ForEach(Array(note.exchanges.enumerated()), id: \.offset) { _, exchange in
          VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: exchange.question).font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.ink)
            Text(verbatim: exchange.answer).font(.system(size: 15)).foregroundStyle(Ink.inkMuted).lineSpacing(3)
          }
        }
        HStack(spacing: 12) {
          Button {
            guard let excerpt = note.excerpt else { return }
            dismiss()
            shell.ask(about: Passage(locator: note.locator, excerpt: excerpt))
          } label: {
            Label(.mobile("reader.ask \(companion)"), systemImage: "bubble.left")
              .font(.system(size: 16, weight: .semibold))
              .foregroundStyle(Ink.onAccent)
              .padding(.horizontal, 18)
              .frame(height: 44)
              .background(Ink.accent, in: .capsule)
          }
          .buttonStyle(.plain)
          Spacer(minLength: 0)
          Button(role: .destructive) {
            dismiss()
            Task { _ = try? await host.run(DeleteNote(content: .item(item), note: note.id)) }
          } label: {
            Image(systemName: "trash").font(.system(size: 17)).foregroundStyle(Ink.inkMuted)
              .frame(width: 44, height: 44)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(Text(.mobile("note.delete")))
        }
        .disabled(mac?.isOffline == true)
      }
      .padding(24)
    }
    .background(Backdrop())
    .onDisappear(perform: saveThought)
  }

  private func saveThought() {
    let words = thought.trimmingCharacters(in: .whitespacesAndNewlines)
    guard words != (note.thought ?? ""), mac?.isOffline != true else { return }
    Task {
      _ = try? await host.run(
        SetNoteThought(content: .item(item), note: note.id, thought: words.isEmpty ? nil : words))
    }
  }
}
