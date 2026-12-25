import LociModel
import SwiftUI

/// What was written on the feedback card when it was sent.
struct FeedbackWriting {
  let form: FeedbackForm
  /// Fractions of the window's picture, from its top left.
  let boxes: [CGRect]
  /// Whether the window's picture goes with it.
  let keepsScreen: Bool
}

/// The card over the window while feedback is given, laid out like a new issue: its kind, a title, a description
/// written in Markdown, the pictures — the window's, which can be marked up or taken off, and any pasted, dropped or
/// chosen — and what goes with it. What is written starts as `form` and is handed to `keep` as it changes; the
/// arrow by ✕ starts the card over. ⌘Return sends it, and the card stays, its button turning, until the feedback
/// is an issue; Escape or a click beside the card puts it away.
struct FeedbackSheet: View {
  let draft: FeedbackDraft
  let keep: (FeedbackForm) -> Void
  let send: (FeedbackWriting) -> Void
  let cancel: () -> Void
  @State private var form: FeedbackForm
  @State private var boxes: [CGRect]
  @State private var keepsScreen = true
  @State private var dropping = false
  @State private var marking: Bool
  @State private var writingDetails = false
  @FocusState private var titleFocused: Bool
  @Environment(\.colorScheme) private var scheme

  init(
    draft: FeedbackDraft, form: FeedbackForm = FeedbackForm(), boxes: [CGRect] = [], marking: Bool = false,
    keep: @escaping (FeedbackForm) -> Void = { _ in }, send: @escaping (FeedbackWriting) -> Void,
    cancel: @escaping () -> Void
  ) {
    self.draft = draft
    self.keep = keep
    self.send = send
    self.cancel = cancel
    _form = State(initialValue: form)
    _boxes = State(initialValue: boxes)
    _marking = State(initialValue: marking)
  }

  var body: some View {
    GeometryReader { room in
      ZStack {
        Palette.scrim.contentShape(Rectangle()).ignoresSafeArea().onTapGesture(perform: cancel)
        VStack(alignment: .leading, spacing: Spacing.s) {
          header
          if marking { markingUp(in: room.size) } else { fields }
        }
        .frame(
          width: marking
            ? Self.pictureSize(draft.picture, in: room.size).width
            : Size.feedbackCardWidth - Size.feedbackPadding * 2
        )
        .padding(Size.feedbackPadding)
        .solidGlass(in: RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous))
        .overlay {
          RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous)
            .stroke(Palette.Marked.fill, lineWidth: dropping ? 2 : 0)
        }
        .onDrop(of: FeedbackImages.droppable, isTargeted: $dropping) { providers in
          FeedbackImages.load(providers) { form.added.append($0) }
          return true
        }
        .shadow(color: .black.opacity(0.3), radius: 40, y: 30)
      }
      .frame(width: room.size.width, height: room.size.height)
    }
    .animation(Motion.standard, value: marking)
    .animation(Motion.standard, value: keepsScreen)
    .onExitCommand(perform: escape)
    .onAppear { titleFocused = true }
    .onChange(of: form) { keep(form) }
    .background(
      WindowKeys(whileTyping: true) { event in
        guard !settled, event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "v",
          let picture = FeedbackImages.pasted(from: .general)
        else { return false }
        form.added.append(picture)
        return true
      })
  }

  private var header: some View {
    HStack {
      SheetTitle(text: Text(.loci("feedback.button")))
      Spacer(minLength: 0)
      if started, !settled, !marking {
        Button(action: startOver) { round(Symbols.undo) }
          .buttonStyle(PressStyle())
          .help(Text(.loci("feedback.startOver")))
          .accessibilityLabel(Text(.loci("feedback.startOver")))
          .transition(.opacity)
      }
      if marking {
        Button(action: cancel) { round(Symbols.cancel) }
          .buttonStyle(PressStyle())
          .accessibilityLabel(Text(.loci("dialog.cancel")))
      }
    }
    .frame(minHeight: Size.feedbackClose)
    .animation(Motion.standard, value: started)
  }

  private func round(_ symbol: String) -> some View {
    Image(systemName: symbol)
      .font(.system(size: 11, weight: .bold))
      .foregroundStyle(Palette.inkMuted)
      .frame(width: Size.feedbackClose, height: Size.feedbackClose)
      .background(Circle().fill(Palette.fill))
  }

  private var fields: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      FeedbackKindPicker(kind: $form.kind).disabled(settled)
      TextField(
        text: $form.title,
        prompt: Text(.loci("feedback.titlePrompt")).foregroundStyle(Palette.inkMuted)
      ) { EmptyView() }
      .textFieldStyle(.plain)
      .font(.system(size: 14, weight: .medium))
      .foregroundStyle(Palette.ink)
      .focused($titleFocused)
      .accessibilityLabel(Text(.loci("feedback.titleField")))
      .onSubmit { writingDetails = true }
      .padding(.horizontal, Spacing.s)
      .frame(height: Size.feedbackField)
      .background(Palette.fill, in: Capsule())
      .overlay {
        Capsule(style: .circular)
          .strokeBorder(titleFocused ? Palette.Marked.line : .clear, lineWidth: 1)
      }
      .disabled(settled)
      MarkdownField(text: $form.details, focused: $writingDetails, editable: !settled, escape: escape)
        .accessibilityLabel(Text(.loci("feedback.details")))
        .overlay(alignment: .topLeading) {
          if form.details.isEmpty {
            Text(.loci("feedback.detailsPrompt"))
              .font(.system(size: 13))
              .foregroundStyle(Palette.inkMuted)
              .padding(.leading, Size.textEditorLinePadding)
              .padding(.top, 1)
              .allowsHitTesting(false)
          }
        }
        .padding(.horizontal, Spacing.xs)
        .padding(.vertical, Spacing.xs)
        .frame(height: Size.feedbackDetails)
        .background {
          RoundedRectangle(cornerRadius: Radius.group, style: .continuous).fill(Palette.fill)
            .onTapGesture { writingDetails = true }
        }
        .overlay {
          RoundedRectangle(cornerRadius: Radius.group, style: .continuous)
            .strokeBorder(writingDetails ? Palette.Marked.line : .clear, lineWidth: 1)
        }
        .pointerStyle(.horizontalText)
        .disabled(settled)
      ScrollView(.horizontal) {
        HStack(spacing: Spacing.s) {
          attachment
          ForEach(Array(form.added.enumerated()), id: \.offset) { index, picture in
            FeedbackAddedPicture(png: picture) { form.added.remove(at: index) }
          }
          if !settled { FeedbackAddTile { form.added.append(contentsOf: $0) } }
        }
        .padding(.top, 6)
        .padding(.trailing, 6)
      }
      .scrollIndicators(.never)
      .disabled(settled)
      footer.padding(.top, Spacing.xxs)
    }
  }

  @ViewBuilder private var footer: some View {
    HStack(spacing: Spacing.xs) {
      switch draft.state {
      case .waiting: FeedbackTrouble(text: Text(.loci("feedback.waiting")))
      case .lost: FeedbackTrouble(text: Text(.loci("feedback.lost")))
      case .writing, .sending: FeedbackChips(place: draft.placeName, version: draft.version)
      }
      Spacer(minLength: 0)
      if draft.state == .waiting {
        Button(action: cancel) { Text(.loci("feedback.done")) }
          .buttonStyle(AmberButtonStyle())
          .keyboardShortcut(.defaultAction)
      } else {
        Button(action: cancel) { Text(.loci("dialog.cancel")) }
          .buttonStyle(QuietButtonStyle())
        Button(action: submit) {
          HStack(spacing: 6) {
            if draft.state == .sending {
              ProgressView().controlSize(.mini).environment(\.colorScheme, .light)
            }
            Text(.loci(draft.state == .sending ? "feedback.sending" : "feedback.submit"))
          }
        }
        .buttonStyle(AmberButtonStyle())
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(untitled)
      }
    }
    .animation(Motion.standard, value: draft.state)
  }

  /// Sending or sent: what was written can no longer change.
  private var settled: Bool { draft.state == .sending || draft.state == .waiting }

  @ViewBuilder private var attachment: some View {
    if keepsScreen {
      Button {
        marking = true
      } label: {
        Image(decorative: draft.picture, scale: 1)
          .resizable()
          .aspectRatio(contentMode: .fit)
          .overlay { GeometryReader { shown in FeedbackMarks(boxes: boxes, size: shown.size) } }
          .clipShape(RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
          .overlay {
            RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
              .stroke(Palette.lineStrong, lineWidth: Size.hairline)
          }
          .frame(height: Size.feedbackThumbnail)
      }
      .buttonStyle(PressStyle())
      .help(Text(.loci("feedback.mark")))
      .overlay(alignment: .topTrailing) { FeedbackRemoveBadge { keepsScreen = false } }
      .transition(.scale(scale: 0.9).combined(with: .opacity))
    } else {
      FeedbackTile(symbol: Symbols.windowPicture, title: Text(.loci("feedback.screenshot"))) { keepsScreen = true }
        .transition(.opacity)
    }
  }

  private func markingUp(in room: CGSize) -> some View {
    let shown = Self.pictureSize(draft.picture, in: room)
    return VStack(alignment: .trailing, spacing: Spacing.s) {
      FeedbackCanvas(picture: draft.picture, boxes: $boxes).frame(width: shown.width, height: shown.height)
      Button {
        marking = false
      } label: {
        Text(.loci("feedback.done"))
      }
      .buttonStyle(AmberButtonStyle())
      .keyboardShortcut(.defaultAction)
    }
    .transition(.opacity)
  }

  /// As large as the room allows, keeping the picture's proportions.
  static func pictureSize(_ picture: CGImage, in room: CGSize) -> CGSize {
    let widest = max(
      min(room.width - Size.feedbackMargin * 2, Size.feedbackMarkingWidth) - Size.feedbackPadding * 2, 1)
    let tallest = max(room.height * Size.feedbackPictureShare, 1)
    let aspect = CGFloat(picture.width) / CGFloat(max(picture.height, 1))
    return tallest * aspect <= widest
      ? CGSize(width: tallest * aspect, height: tallest) : CGSize(width: widest, height: widest / aspect)
  }

  private var untitled: Bool { form.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  /// Anything on the card differs from a new one.
  private var started: Bool { !form.isBlank || !boxes.isEmpty || !keepsScreen }

  private func escape() {
    if marking {
      marking = false
    } else {
      cancel()
    }
  }

  private func startOver() {
    form = FeedbackForm()
    boxes = []
    keepsScreen = true
    titleFocused = true
  }

  private func submit() {
    guard !untitled, !settled else { return }
    send(FeedbackWriting(form: form, boxes: boxes, keepsScreen: keepsScreen))
  }
}
