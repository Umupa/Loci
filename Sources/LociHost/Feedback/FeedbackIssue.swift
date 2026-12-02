import Foundation
import LociModel

/// How kept feedback reads as an issue.
enum FeedbackIssue {
  static let label = "feedback"
  /// GitHub refuses a body longer than 65,536 characters; the log gives way first.
  static let longestLog = 40_000

  /// GitHub keeps titles to 256 characters.
  static func title(of title: String) -> String {
    title.count > longestTitle ? String(title.prefix(longestTitle - 1)) + "…" : title
  }

  static let longestTitle = 200

  static func body(details: String, pictures: [URL], context: FeedbackContext) -> String {
    let window = context.window
    let log = context.log.count > longestLog ? "…\n" + String(context.log.suffix(longestLog)) : context.log
    let fence = log.contains("```") ? "~~~~" : "```"
    let opening = ([details] + pictures.map { "![picture](\($0.absoluteString))" }).filter { !$0.isEmpty }
    return (opening.isEmpty ? "" : opening.joined(separator: "\n\n") + "\n\n")
      + """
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
