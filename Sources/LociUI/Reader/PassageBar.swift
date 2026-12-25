import AppKit
import LociModel
import SwiftUI

/// What can be done with a selected passage.
struct PassageActions {
  /// Highlights the passage at once and says which highlight it made, or `nil` when it could not.
  var highlight: (NSRange) async -> EntityID?
  /// What can be done with the highlight once it is made.
  var note: NoteActions
  /// Copies the selected passage to the pasteboard, when copying is available.
  var copy: (() -> Void)?
  /// Whether the Mac behind the window can take changes now; the bar's buttons are off while it cannot.
  var changes = true
}

/// Coordinates saving an unsaved thought before `PassagePopover` closes on an outside click.
@MainActor
final class PassageSession {
  var commit: (() -> Void)?
  var isEditing = false
}

/// The glass bar over the text. Over a selection it offers to highlight or copy; over a highlight, whether just
/// made or clicked, it is a field for the thought with saving and deleting beside it.
struct PassageBar: View {
  enum Mode {
    case selection(NSRange)
    case note(EntityID, thought: String?)
  }

  let actions: PassageActions
  let mode: Mode
  var session: PassageSession?
  /// Lets the bar take typing, once it shows the field for a thought.
  let typing: () -> Void
  let done: () -> Void
  @State private var made: EntityID?
  @State private var thought = ""
  @State private var committed = false
  @State private var hoveringHighlight = false
  @State private var hoveringCopy = false
  @FocusState private var focused: Bool

  var body: some View {
    Group {
      if let note {
        noteBar(note)
      } else if case .selection(let range) = mode {
        selectionBar(range)
      }
    }
    .padding(Spacing.xxs)
    .solidGlass(in: RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
    .fixedSize()
  }

  private func selectionBar(_ range: NSRange) -> some View {
    HStack(spacing: 2) {
      Button {
        Task {
          made = await actions.highlight(range)
          if made == nil { done() }
        }
      } label: {
        HStack(spacing: 5) {
          Image(systemName: Symbols.highlight)
            .font(.system(size: 13, weight: .medium))
          Text(.loci("passage.highlight"))
            .font(.system(size: 12.5, weight: .medium))
        }
        .foregroundStyle(!actions.changes ? Palette.inkFaint : hoveringHighlight ? Palette.ink : Palette.inkMuted)
        .padding(.horizontal, 10)
        .frame(height: Size.iconButton)
        .background(
          RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
            .fill(hoveringHighlight && actions.changes ? Palette.fillStrong : .clear)
        )
        .contentShape(Rectangle())
      }
      .buttonStyle(PressStyle())
      .disabled(!actions.changes)
      .onHover { hoveringHighlight = $0 }
      .help(Text(.loci("passage.highlight")))
      if let copy = actions.copy {
        Rectangle().fill(Palette.lineStrong).frame(width: Size.hairline, height: 16).padding(.horizontal, 2)
        Button {
          copy()
          done()
        } label: {
          HStack(spacing: 5) {
            Image(systemName: Symbols.copy)
              .font(.system(size: 12.5, weight: .medium))
            Text(.loci("note.copy"))
              .font(.system(size: 12.5, weight: .medium))
          }
          .foregroundStyle(hoveringCopy ? Palette.ink : Palette.inkMuted)
          .padding(.horizontal, 9)
          .frame(height: Size.iconButton)
          .background(
            RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
              .fill(hoveringCopy ? Palette.fillStrong : .clear)
          )
          .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hoveringCopy = $0 }
        .help(Text(.loci("note.copy")))
      }
    }
  }

  private var note: EntityID? {
    if case .note(let note, _) = mode { return note }
    return made
  }

  private var saved: String? {
    if case .note(_, let thought) = mode { return thought }
    return nil
  }

  private func noteBar(_ note: EntityID) -> some View {
    HStack(spacing: 2) {
      TextField(text: $thought) {
        Text(.loci("passage.thoughtPrompt"))
      }
      .textFieldStyle(.plain)
      .font(Typography.body)
      .focused($focused)
      .onSubmit { finish(note) }
      .onExitCommand {
        committed = true
        session?.isEditing = false
        session?.commit = nil
        done()
      }
      .disabled(!actions.changes)
      .frame(width: Size.thoughtFieldWidth, height: Size.iconButton)
      .padding(.leading, Spacing.xs)
      GlassIconButton(symbol: Symbols.done, title: .loci("passage.save"), enabled: actions.changes, lit: hasUnsavedText)
      {
        finish(note)
      }
      Rectangle().fill(Palette.lineStrong).frame(width: Size.hairline, height: 18).padding(.horizontal, 3)
      GlassIconButton(symbol: Symbols.delete, title: .loci("note.delete"), enabled: actions.changes) {
        committed = true
        session?.isEditing = false
        session?.commit = nil
        actions.note.delete(note)
        done()
      }
    }
    .onAppear {
      committed = false
      thought = saved ?? ""
      session?.isEditing = true
      session?.commit = { [thoughtSnapshot = { thought }] in
        commitIfNeeded(note, current: thoughtSnapshot())
      }
      typing()
      focused = true
    }
    .onChange(of: thought) { _, next in
      session?.commit = { commitIfNeeded(note, current: next) }
    }
    .onDisappear {
      session?.isEditing = false
      session?.commit = nil
    }
  }

  private var hasUnsavedText: Bool {
    let written = thought.trimmingCharacters(in: .whitespacesAndNewlines)
    let wanted = written.isEmpty ? nil : written
    return wanted != saved && wanted != nil
  }

  private func commitIfNeeded(_ note: EntityID, current: String) {
    guard !committed, actions.changes else { return }
    committed = true
    let written = current.trimmingCharacters(in: .whitespacesAndNewlines)
    let wanted = written.isEmpty ? nil : written
    if wanted != saved { actions.note.think(note, wanted) }
  }

  private func finish(_ note: EntityID) {
    commitIfNeeded(note, current: thought)
    session?.isEditing = false
    session?.commit = nil
    done()
  }
}

/// A square icon in the glass bar, named by its tooltip.
struct GlassIconButton: View {
  let symbol: String
  let title: LocalizedStringResource
  var enabled = true
  var lit = false
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 14, weight: .medium))
        .foregroundStyle(
          !enabled ? Palette.inkFaint : lit ? Palette.Marked.fill : hovering ? Palette.ink : Palette.inkMuted
        )
        .frame(width: Size.iconButton, height: Size.iconButton)
        .background(RoundedRectangle(cornerRadius: Radius.row).fill(hovering && enabled ? Palette.fillStrong : .clear))
        .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
    .disabled(!enabled)
    .onHover { hovering = $0 }
    .help(Text(title))
    .accessibilityLabel(Text(title))
  }
}

/// Floats the `PassageBar` over a finished selection, in a borderless panel of its own: a popover would draw
/// its own frame and arrow around the glass. A click anywhere else commits any edited thought and puts it away.
///
/// The panel takes typing only once the bar asks for a thought, so until then the text keeps its window's
/// focus and its selection keeps its color.
@MainActor
final class PassagePopover {
  private var panel: PassagePanel?
  private var monitor: Any?
  private var session: PassageSession?

  /// Where a bar of `size` goes over a selection covering `lines`, in the text's flipped coordinates: just
  /// above its first line, so the lines after it stay in view, or under its last line when the top of
  /// `visible` leaves no room. It never leaves `visible` sideways.
  static func frame(of size: CGSize, over lines: [CGRect], within visible: CGRect) -> CGRect {
    guard let first = lines.first, let last = lines.last else { return .zero }
    let above = first.minY - Spacing.xxs - size.height
    let fitsAbove = above >= visible.minY
    let x = min(max(fitsAbove ? first.minX : last.minX, visible.minX), visible.maxX - size.width)
    return CGRect(origin: CGPoint(x: x, y: fitsAbove ? above : last.maxY + Spacing.xxs), size: size)
  }

  /// `locale` is the window's, which a panel of its own does not inherit.
  func show(
    _ actions: PassageActions, for range: NSRange, over lines: [CGRect], in view: NSView, locale: Locale
  ) {
    show(actions, .selection(range), over: lines, in: view, locale: locale)
  }

  /// The bar over a highlight that was clicked: its thought to change, asking, deleting.
  func show(
    _ actions: PassageActions, note: EntityID, thought: String?, over lines: [CGRect], in view: NSView,
    locale: Locale
  ) {
    show(actions, .note(note, thought: thought), over: lines, in: view, locale: locale)
  }

  private func show(
    _ actions: PassageActions, _ mode: PassageBar.Mode, over lines: [CGRect], in view: NSView, locale: Locale
  ) {
    close()
    guard let window = view.window else { return }
    let session = PassageSession()
    self.session = session
    let panel = PassagePanel()
    panel.appearance = window.effectiveAppearance
    let place = { [weak view, weak panel, weak window] (size: CGSize) in
      guard let view, let panel, let window, view.window === window else { return }
      let frame = Self.frame(of: size, over: lines, within: view.visibleRect)
      panel.setFrame(window.convertToScreen(view.convert(frame, to: nil)), display: true)
    }
    let host = NSHostingView(
      rootView: PassageBar(
        actions: actions, mode: mode, session: session, typing: { [weak panel] in panel?.makeKey() }
      ) {
        [weak self] in self?.close()
      }
      .onGeometryChange(for: CGSize.self, of: \.size) { size in place(size) }
      .environment(\.locale, locale))
    host.sizingOptions = [.intrinsicContentSize]
    panel.contentView = host
    place(host.fittingSize)
    window.addChildWindow(panel, ordered: .above)
    panel.orderFront(nil)
    self.panel = panel
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
      if event.window !== self?.panel { self?.close() }
      return event
    }
  }

  var isShown: Bool { panel != nil }
  var isEditing: Bool { session?.isEditing == true }

  func close() {
    let activeSession = session
    session = nil
    activeSession?.commit?()
    activeSession?.commit = nil
    activeSession?.isEditing = false
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    guard let panel else { return }
    panel.parent?.removeChildWindow(panel)
    panel.orderOut(nil)
    self.panel = nil
  }
}

/// A clear, borderless panel that can take typing, for the thought field.
private final class PassagePanel: NSPanel {
  init() {
    super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    isReleasedWhenClosed = false
  }

  override var canBecomeKey: Bool { true }
}
