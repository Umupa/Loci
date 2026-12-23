import LociModel
import SwiftUI

/// A highlight opened: the words marked, the person's thought on them, and the way to let the highlight go.
struct NoteSheet: View {
  @Environment(\.host) private var host
  @Environment(\.mac) private var mac
  @Environment(\.dismiss) private var dismiss
  let note: Note
  let item: EntityID
  @State private var thought: String
  @State private var confirmingDelete = false
  @State private var deleted = false

  init(note: Note, item: EntityID) {
    self.note = note
    self.item = item
    _thought = State(initialValue: note.thought ?? "")
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Button(role: .destructive) {
          confirmingDelete = true
        } label: {
          Image(systemName: "trash")
            .font(.system(size: 16))
            .foregroundStyle(Ink.inkMuted)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(mac?.isOffline == true)
        .accessibilityLabel(Text(.mobile("note.delete")))
        Spacer(minLength: 0)
        Button {
          saveThought()
          dismiss()
        } label: {
          Text(.mobile("note.done"))
            .font(Typeface.line.weight(.semibold))
            .foregroundStyle(Ink.accentInk)
            .padding(.horizontal, 12)
            .frame(height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
      }
      .padding(.horizontal, 12)
      .padding(.top, 6)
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
            .onSubmit {
              saveThought()
              dismiss()
            }
            .disabled(mac?.isOffline == true)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 24)
      }
    }
    .background(Backdrop())
    .confirmationDialog(Text(.mobile("note.deleteConfirm")), isPresented: $confirmingDelete, titleVisibility: .visible)
    {
      Button(role: .destructive) {
        deleted = true
        dismiss()
        Task { _ = try? await host.run(DeleteNote(content: .item(item), note: note.id)) }
      } label: {
        Text(.mobile("note.delete"))
      }
    }
    .onDisappear(perform: saveThought)
  }

  private func saveThought() {
    guard !deleted else { return }
    let words = thought.trimmingCharacters(in: .whitespacesAndNewlines)
    guard words != (note.thought ?? ""), mac?.isOffline != true else { return }
    Task {
      _ = try? await host.run(
        SetNoteThought(content: .item(item), note: note.id, thought: words.isEmpty ? nil : words))
    }
  }
}
