import Foundation
import LociModel

/// What is written on the feedback card. It stays when the card is put away, and its words stay after Loci quits,
/// until it is sent or started over.
struct FeedbackForm: Equatable {
  var kind = FeedbackKind.bug
  var title = ""
  var details = ""
  /// PNGs pasted, dropped or chosen, in order; kept only while Loci runs.
  var added: [Data] = []

  var isBlank: Bool { self == FeedbackForm() }
}

/// Where the words on the feedback card are kept between launches.
struct FeedbackFormShelf {
  let defaults: UserDefaults?
  private let key = "feedbackForm"

  init(defaults: UserDefaults?) {
    self.defaults = defaults
  }

  func recall() -> FeedbackForm {
    guard let kept = defaults?.dictionary(forKey: key) as? [String: String] else { return FeedbackForm() }
    return FeedbackForm(
      kind: kept["kind"].flatMap(FeedbackKind.init(rawValue:)) ?? .bug, title: kept["title"] ?? "",
      details: kept["details"] ?? "")
  }

  func keep(_ form: FeedbackForm) {
    let words = FeedbackForm(kind: form.kind, title: form.title, details: form.details)
    if words.isBlank {
      defaults?.removeObject(forKey: key)
    } else {
      defaults?.set(["kind": words.kind.rawValue, "title": words.title, "details": words.details], forKey: key)
    }
  }
}
