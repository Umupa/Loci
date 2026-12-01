import AppKit
import LociModel
import SwiftUI
import os

/// Feedback being given in one window: the picture taken when it began, and where the window was.
@MainActor
@Observable
final class FeedbackSession {
  /// The window as it was when feedback began; `nil` while none is being given.
  private(set) var draft: FeedbackDraft?
  /// What the sidebar has selected and the pages opened on it, kept current by the window.
  var place = ""
  /// The other Mac the window shows; `nil` is this one.
  var machine: String?
  private let desk: any FeedbackDesk
  private var taking = false

  private static let log = Logger(subsystem: "com.loci.native.dev", category: "feedback")

  init(desk: any FeedbackDesk, draft: FeedbackDraft? = nil) {
    self.desk = desk
    self.draft = draft
  }

  /// Pictures the window in front as it is, then shows the feedback card over it.
  func begin() {
    guard draft == nil, !taking, let window = NSApp.keyWindow ?? NSApp.mainWindow, let root = window.contentView
    else { return }
    taking = true
    let size = root.bounds.size
    let dark = window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    Task {
      defer { taking = false }
      guard let picture = await WindowShot.take(of: window) else { return }
      draft = FeedbackDraft(
        picture: picture,
        window: FeedbackWindow(
          place: place, machine: machine, width: Int(size.width), height: Int(size.height), dark: dark))
    }
  }

  func cancel() {
    draft = nil
  }

  /// Hands the feedback over and puts the card away; nothing happens while `note` is empty.
  func send(note: String, boxes: [CGRect]) {
    guard let draft,
      let png = FeedbackPicture.png(of: draft.picture, boxes: boxes, line: draft.boxLine),
      let feedback = Feedback(note: note, screen: png, window: draft.window)
    else { return }
    self.draft = nil
    Task { [desk] in
      do throws(HostError) {
        try await desk.file(feedback)
      } catch {
        Self.log.error("feedback could not be kept: \(String(describing: error), privacy: .public)")
      }
    }
  }
}

/// The picture feedback began with and the window it came from.
struct FeedbackDraft {
  let picture: CGImage
  let window: FeedbackWindow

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
        return state
      },
      remember: { state in
        session.place = state.text
        remember(state)
      }, recallProject: recallProject, rememberProject: rememberProject)
  }
}
