import Foundation
import LociModel

/// How kept feedback reads as an issue.
enum FeedbackIssue {
  static let label = "feedback"
  /// GitHub refuses a body longer than 65,536 characters; the log gives way first.
  static let longestLog = 40_000

  static func title(of note: String) -> String {
    let line = note.split(whereSeparator: \.isNewline).first.map(String.init) ?? note
    return line.count > longestTitle ? String(line.prefix(longestTitle - 1)) + "…" : line
  }

  static let longestTitle = 72

  static func body(note: String, screen: URL, context: FeedbackContext) -> String {
    let window = context.window
    let log = context.log.count > longestLog ? "…\n" + String(context.log.suffix(longestLog)) : context.log
    let fence = log.contains("```") ? "~~~~" : "```"
    return """
      \(note)

      ![screen](\(screen.absoluteString))

      | | |
      |---|---|
      | Version | \(context.version) (\(context.build)) |
      | macOS | \(context.system) |
      | Place | `\(window.place)` |
      | Mac | \(window.machine ?? "this Mac") |
      | Window | \(window.width)×\(window.height), \(window.dark ? "dark" : "light") |

      <details><summary>Log, last 5 minutes</summary>

      \(fence)
      \(log.isEmpty ? "(nothing logged)" : log)
      \(fence)

      </details>
      """
  }
}
