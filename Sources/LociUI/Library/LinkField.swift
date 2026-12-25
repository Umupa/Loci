import LociModel
import SwiftUI

/// The one field at the heart of the library's top bar. What is in it decides what it does: a link is taken in on
/// Return or with the amber button that appears beside it, anything else searches the library as it is typed.
struct LinkField: View {
  let category: LibraryCategory?
  @Binding var text: String
  let matchCount: Int
  let focusRequest: Int
  let add: (URL) -> Void
  @Environment(\.changesAllowed) private var changesAllowed
  @FocusState private var focused: Bool
  @State private var hovering = false

  private var intent: Intent { Intent(text) }

  private var taking: Bool {
    if case .add = intent { return changesAllowed }
    return false
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
    let prompt = Text(Self.prompt(for: category))
    HStack(spacing: 7) {
      Image(systemName: taking ? Symbols.link : Symbols.search)
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(taking ? Palette.ink : Palette.inkMuted)
        .contentTransition(.symbolEffect(.replace))
        .frame(width: 16)
        .accessibilityHidden(true)
      TextField(text: $text, prompt: prompt.foregroundStyle(Palette.inkMuted)) {
        Text(.loci("library.search"))
      }
      .textFieldStyle(.plain)
      .font(Typography.body)
      .focused($focused)
      .onSubmit(submit)
      .onExitCommand { focused = false }
      trailing
    }
    .padding(.leading, 10)
    .padding(.trailing, 4)
    .frame(height: Size.libraryField)
    .background(shape.fill(focused ? Palette.surface : hovering ? Palette.fillStrong : Palette.fill))
    .overlay(shape.strokeBorder(focused ? Palette.Marked.line : .clear, lineWidth: 1))
    .background(shape.inset(by: -3).fill(focused ? Palette.Marked.wash : .clear))
    .contentShape(shape)
    .onTapGesture { focused = true }
    .onHover { hovering = $0 }
    .animation(Motion.quick, value: focused)
    .animation(Motion.quick, value: hovering)
    .animation(Motion.quick, value: taking)
    .animation(Motion.quick, value: text.isEmpty)
    .flightMark(.linkField)
    .onChange(of: focusRequest) { focused = true }
  }

  @ViewBuilder private var trailing: some View {
    switch intent {
    case .add where changesAllowed:
      Button(action: submit) {
        Image(systemName: Symbols.send)
          .font(.system(size: 11, weight: .bold))
          .foregroundStyle(Palette.Primary.label)
          .frame(width: 22, height: 22)
          .background(RoundedRectangle(cornerRadius: Radius.push, style: .continuous).fill(Palette.Primary.fill))
          .contentShape(Rectangle())
      }
      .buttonStyle(PressStyle())
      .help(Text(.loci("library.add")))
      .accessibilityLabel(Text(.loci("library.add")))
      .transition(.scale(scale: 0.6).combined(with: .opacity))
    case .search:
      HStack(spacing: 2) {
        Text(verbatim: "\(matchCount)")
          .font(Typography.figures)
          .foregroundStyle(Palette.inkFaint)
          .contentTransition(.numericText())
          .animation(Motion.quick, value: matchCount)
        Button(action: clear) {
          Image(systemName: Symbols.cancel)
            .font(.system(size: 8.5, weight: .bold))
            .foregroundStyle(Palette.inkMuted)
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(.loci("library.clearFilter")))
      }
      .transition(.opacity)
    case .add, .none:
      EmptyView()
    }
  }

  private func submit() {
    guard case .add(let link) = intent, changesAllowed else { return }
    text = ""
    add(link)
  }

  private func clear() {
    text = ""
    focused = false
  }

  /// What the field does with what is in it.
  enum Intent: Equatable {
    case none
    /// Words to find in the library.
    case search(String)
    /// A link to take in.
    case add(URL)

    init(_ text: String) {
      let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
      if trimmed.isEmpty {
        self = .none
      } else if let link = LinkField.link(in: trimmed) {
        self = .add(link)
      } else {
        self = .search(trimmed)
      }
    }

    /// The words the library is searched for; none while the field holds a link.
    var searchText: String {
      if case .search(let words) = self { return words }
      return ""
    }
  }

  /// The link in what was typed or pasted: the text itself, or the one link in words shared along with it, as apps
  /// do when sharing a video. Only a link written out with its scheme counts, so a search for a site's name stays
  /// a search.
  nonisolated static func link(in text: String) -> URL? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.localizedCaseInsensitiveContains("://") else { return nil }
    return Dropped.link(in: trimmed)
  }

  static func prompt(for category: LibraryCategory?) -> LocalizedStringResource {
    switch category {
    case .video: .loci("link.promptVideo")
    case .audio: .loci("link.promptAudio")
    case .article: .loci("link.promptArticle")
    case .book: .loci("link.promptBook")
    case nil: .loci("link.prompt")
    }
  }
}
