import AppKit
import LociModel
import SwiftUI

/// Feedback being given in one window: the picture taken when it began, and where the window was.
@MainActor
@Observable
final class FeedbackSession {
  /// The window as it was when feedback began; `nil` while none is being given.
  private(set) var draft: FeedbackDraft?
  /// What the sidebar has selected and the pages opened on it, kept current by the window.
  var place = ""
  /// What the sidebar has selected.
  var shown: Place?
  /// The other Mac the window shows; `nil` is this one.
  var machine: String?
  /// What became of feedback whose card is put away, while it is shown.
  var notice: FeedbackOutcome?
  /// What is written on the card, kept while it is put away until it is sent.
  private(set) var form: FeedbackForm
  private let desk: any FeedbackDesk
  private let shelf: FeedbackFormShelf
  private var taking = false
  private var begun = 0

  /// `defaults` keeps the words on the card between launches; `nil` keeps them only while the session lives.
  init(
    desk: any FeedbackDesk, draft: FeedbackDraft? = nil, notice: FeedbackOutcome? = nil,
    defaults: UserDefaults? = nil
  ) {
    self.desk = desk
    self.draft = draft
    self.notice = notice
    shelf = FeedbackFormShelf(defaults: defaults)
    form = shelf.recall()
  }

  /// Keeps what is written on the card as it changes.
  func keep(_ form: FeedbackForm) {
    guard form != self.form else { return }
    self.form = form
    shelf.keep(form)
  }

  /// Shows the issues feedback kept earlier becomes, until the task is cancelled.
  func hear() async {
    for await issue in desk.sentLater() { notice = .opened(issue) }
  }

  /// Pictures the window in front as it is, then shows the feedback card over it.
  func begin() {
    guard draft == nil, !taking, let window = NSApp.keyWindow ?? NSApp.mainWindow, let root = window.contentView
    else { return }
    taking = true
    begun += 1
    let number = begun
    let size = root.bounds.size
    let dark = window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    Task {
      defer { taking = false }
      guard let picture = await WindowShot.take(of: window) else { return }
      draft = FeedbackDraft(
        picture: picture,
        window: FeedbackWindow(
          place: place, machine: machine, width: Int(size.width), height: Int(size.height), dark: dark),
        placeName: shown?.feedbackName,
        version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, number: number)
    }
  }

  func cancel() {
    draft = nil
  }

  /// Hands the feedback over and keeps the card up until it is an issue, then puts it away and says which; nothing
  /// happens without a title. Feedback that has to wait or could not be kept says so on the card, or over the
  /// window once the card is put away. The next card starts empty, unless this one could not even be kept.
  func send(_ writing: FeedbackWriting) {
    guard var draft, draft.state != .sending, draft.state != .waiting else { return }
    let screen =
      writing.keepsScreen ? FeedbackPicture.png(of: draft.picture, boxes: writing.boxes, line: draft.boxLine) : nil
    let written = writing.form
    guard
      let feedback = Feedback(
        kind: written.kind, title: written.title, details: written.details,
        pictures: (screen.map { [$0] } ?? []) + written.added, window: draft.window)
    else { return }
    draft.state = .sending
    self.draft = draft
    keep(FeedbackForm())
    let number = draft.number
    Task { [desk] in settle(await desk.file(feedback), of: number, written: written) }
  }

  private func settle(_ outcome: FeedbackOutcome, of number: Int, written: FeedbackForm) {
    if outcome == .lost, form.isBlank { keep(written) }
    guard draft?.number == number else {
      notice = outcome
      return
    }
    switch outcome {
    case .opened:
      draft = nil
      notice = outcome
    case .waiting: draft?.state = .waiting
    case .lost: draft?.state = .lost
    }
  }
}

/// Where the card is with the feedback written on it.
enum FeedbackState: Hashable {
  case writing
  case sending
  /// Kept on this Mac and goes again later; the card only closes.
  case waiting
  /// Not even kept; it can be sent again.
  case lost
}

/// The picture feedback began with and the window it came from.
struct FeedbackDraft {
  let picture: CGImage
  let window: FeedbackWindow
  /// What the sidebar had selected, as it is called there.
  var placeName: LocalizedStringResource?
  /// This Loci's version; `nil` in a build that does not know it.
  var version: String?
  /// Which feedback this is since the window opened.
  var number = 0
  var state = FeedbackState.writing

  /// The picture's pixels in one of the window's points.
  var scale: CGFloat { window.width > 0 ? CGFloat(picture.width) / CGFloat(window.width) : 1 }

  /// How thick the boxes are drawn into the picture: as thick as they look on the card.
  var boxLine: CGFloat { Size.feedbackBoxLine * scale }
}

extension EnvironmentValues {
  @Entry var feedback: FeedbackSession?
}

extension FocusedValues {
  @Entry var feedback: FeedbackSession?
}

extension WindowMemory {
  /// Also tells `session` where the window is each time it moves.
  func telling(_ session: FeedbackSession) -> WindowMemory {
    WindowMemory(
      recall: {
        let state = recall()
        session.place = state.text
        session.shown = state.place
        return state
      },
      remember: { state in
        session.place = state.text
        session.shown = state.place
        remember(state)
      }, recallProject: recallProject, rememberProject: rememberProject)
  }
}

extension Place {
  /// What the sidebar calls the place.
  var feedbackName: LocalizedStringResource {
    switch self {
    case .talk, .loci, .connector, .watch: .loci("companion.title")
    case .library(let category): category.map(Messages.name(of:)) ?? .loci("sidebar.allItems")
    case .browser: .loci("sidebar.browser")
    case .courses: .loci("sidebar.courses")
    case .settings(.general): .loci("settings.general")
    case .settings(.agents): .loci("settings.agents")
    case .settings(.models): .loci("settings.models")
    case .settings(.media): .loci("settings.media")
    case .settings(.remote): .loci("settings.remote")
    }
  }
}
