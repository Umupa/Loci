import Foundation
import Markdown

/// Markdown cleanups that need no model, made before one is asked about the article.
public enum ArticlePreCleaner {
  private static let languageNames: [String: String] = [
    "bash": "bash", "c": "c", "c++": "cpp", "cpp": "cpp", "csharp": "csharp", "c#": "csharp",
    "css": "css", "dockerfile": "dockerfile", "go": "go", "golang": "go", "graphql": "graphql",
    "html": "html", "java": "java", "javascript": "javascript", "js": "javascript", "json": "json",
    "kotlin": "kotlin", "latex": "latex", "lua": "lua", "markdown": "markdown", "md": "markdown",
    "objc": "objectivec", "objective-c": "objectivec", "perl": "perl", "php": "php", "python": "python",
    "py": "python", "r": "r", "ruby": "ruby", "rust": "rust", "scala": "scala", "sh": "bash",
    "shell": "bash", "sql": "sql", "swift": "swift", "toml": "toml", "ts": "typescript",
    "tsx": "tsx", "typescript": "typescript", "xml": "xml", "yaml": "yaml", "yml": "yaml", "zsh": "zsh",
  ]

  /// Performs fast, lossless Markdown cleanups that require no language model.
  public static func clean(_ markdown: String) -> String {
    var result = markdown.replacing("\r\n", with: "\n").replacing("\r", with: "\n")
    let unwrapped = unwrapList(result)
    if unwrapped != result { result = separateLines(unwrapped) }
    result = cleanBrokenLinksAndNoise(result)
    result = normalizeLatexOutsideFences(result)
    result = cleanBlocks(result)
    result = result.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
    return result.trimmingCharacters(in: .whitespacesAndNewlines) + (markdown.hasSuffix("\n") ? "\n" : "")
  }

  /// A page set as one list, the article its first item and replies to it the rest, taken out of the list. As one
  /// item the article is a single block: all of it is indented, and none of it can be told apart or changed alone.
  private static func unwrapList(_ text: String) -> String {
    guard let first = text.first, "-*+".contains(first) else { return text }
    let document = Document(parsing: text)
    guard document.childCount == 1, let list = document.child(at: 0) as? UnorderedList,
      let article = list.child(at: 0), article.childCount >= 3, article.format().count * 2 > text.count
    else { return text }
    return text.components(separatedBy: "\n").map { line in
      if line.hasPrefix("\(first) ") { return line.dropFirst(2).trimmingCharacters(in: .whitespaces) }
      if line.hasPrefix("\t") { return String(line.dropFirst()) }
      let spaces = line.prefix { $0 == " " }.count
      return String(line.dropFirst(min(spaces, 4)))
    }.joined(separator: "\n")
  }

  /// Blank lines around headings, pictures and fences, and between the lines of an unwrapped page, where each line
  /// was a paragraph of its own.
  private static func separateLines(_ text: String) -> String {
    var out: [String] = []
    var fence: String?
    for line in text.components(separatedBy: "\n") {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if let open = fence {
        out.append(line)
        if trimmed.hasPrefix(open), trimmed.allSatisfy({ $0 == open.first }) {
          fence = nil
          out.append("")
        }
        continue
      }
      let opening = fencePrefix(of: trimmed)
      if opening != nil || !continuesBlock(trimmed, after: out.last), out.last?.isEmpty == false { out.append("") }
      out.append(line)
      fence = opening
    }
    return out.joined(separator: "\n")
  }

  /// Items of a list, rows of a table and lines of a quote stay together.
  private static func continuesBlock(_ line: String, after previous: String?) -> Bool {
    guard let previous = previous?.trimmingCharacters(in: .whitespaces) else { return true }
    func mark(_ text: String) -> Character? {
      if text.firstMatch(of: /^(?:[-*+]|\d+[.)])\s/) != nil { return "-" }
      return text.first.flatMap { "|>".contains($0) ? $0 : nil }
    }
    guard let mine = mark(line) else { return false }
    return mine == mark(previous)
  }

  private static func cleanBrokenLinksAndNoise(_ text: String) -> String {
    var result = text.replacing("\u{2060}", with: "")
    let noisePhrases = [
      "（在新窗口中打开）", "(在新窗口中打开)", "（在新标签页中打开）",
      "(opens in a new window)", "(opens in a new tab)", "(open in a new window)",
    ]
    for phrase in noisePhrases {
      result = result.replacing(" " + phrase, with: "").replacing(phrase, with: "")
    }
    result = result.replacing(#/\[([^\]]*?\n[^\]]*?)\]\(([^)\n]+)\)/#) { match in
      let label = match.output.1
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
        .joined(separator: " ")
      return "[\(label)](\(match.output.2))"
    }
    return result
  }

  private static func normalizeLatexOutsideFences(_ text: String) -> String {
    let lines = text.components(separatedBy: "\n")
    var out: [String] = []
    var activeFence: String?
    for line in lines {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if let fence = activeFence {
        out.append(line)
        if trimmed.hasPrefix(fence) && trimmed.allSatisfy({ $0 == fence.first }) { activeFence = nil }
        continue
      }
      if let fence = fencePrefix(of: trimmed) {
        activeFence = fence
        out.append(line)
        continue
      }
      var updated = line
      updated = updated.replacingOccurrences(
        of: #"\\\[\s*(.+?)\s*\\\]"#, with: "$$$1$$", options: .regularExpression)
      updated = updated.replacingOccurrences(
        of: #"\\\(\s*(.+?)\s*\\\)"#, with: "$$1$", options: .regularExpression)
      out.append(updated)
    }
    return out.joined(separator: "\n")
  }

  private static func cleanBlocks(_ text: String) -> String {
    let lines = text.components(separatedBy: "\n")
    var out: [String] = []
    var index = 0
    while index < lines.count {
      let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
      if let fence = fencePrefix(of: trimmed) {
        let info = trimmed.dropFirst(fence.count).trimmingCharacters(in: .whitespaces)
        var body: [String] = []
        var endIndex = index + 1
        while endIndex < lines.count {
          let closeTrimmed = lines[endIndex].trimmingCharacters(in: .whitespaces)
          if closeTrimmed.hasPrefix(fence) && closeTrimmed.allSatisfy({ $0 == fence.first }) {
            break
          }
          body.append(lines[endIndex])
          endIndex += 1
        }
        let bodyText = body.joined(separator: "\n")
        if isPureLineNumbers(bodyText) {
          index = min(endIndex + 1, lines.count)
          continue
        }
        if info.isEmpty, let lang = popTrailingLanguageHeading(from: &out) {
          out.append(fence + lang)
        } else {
          out.append(lines[index])
        }
        out.append(contentsOf: body)
        if endIndex < lines.count { out.append(lines[endIndex]) }
        index = min(endIndex + 1, lines.count)
        continue
      }
      if let alt = standaloneImageAlt(in: trimmed) {
        out.append(lines[index])
        index += 1
        var peek = index
        while peek < lines.count, lines[peek].trimmingCharacters(in: .whitespaces).isEmpty { peek += 1 }
        if peek < lines.count {
          let caption = stripBasicMarkdown(lines[peek]).trimmingCharacters(in: .whitespacesAndNewlines)
          if !alt.isEmpty, caption.caseInsensitiveCompare(alt) == .orderedSame {
            index = peek + 1
          }
        }
        continue
      }
      out.append(lines[index])
      index += 1
    }
    return out.joined(separator: "\n")
  }

  private static func popTrailingLanguageHeading(from out: inout [String]) -> String? {
    var cursor = out.count - 1
    while cursor >= 0, out[cursor].trimmingCharacters(in: .whitespaces).isEmpty { cursor -= 1 }
    guard cursor >= 0 else { return nil }
    let line = out[cursor].trimmingCharacters(in: .whitespaces)
    let stripped = line.replacingOccurrences(of: #"^#{1,6}\s*"#, with: "", options: .regularExpression)
      .trimmingCharacters(in: .whitespaces)
      .lowercased()
    guard let lang = languageNames[stripped] else { return nil }
    out.removeSubrange(cursor..<out.count)
    return lang
  }

  private static func standaloneImageAlt(in trimmed: String) -> String? {
    guard let match = trimmed.wholeMatch(of: /!\[([^\]]+)\]\([^)\s]+(?:\s+"[^"]*")?\)/) else { return nil }
    return String(match.output.1).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func stripBasicMarkdown(_ line: String) -> String {
    line.replacingOccurrences(of: #"^[*_>\s]+|[*_\s]+$"#, with: "", options: .regularExpression)
  }

  private static func fencePrefix(of trimmed: String) -> String? {
    if trimmed.hasPrefix("```") {
      return String(trimmed.prefix { $0 == "`" })
    }
    if trimmed.hasPrefix("~~~") {
      return String(trimmed.prefix { $0 == "~" })
    }
    return nil
  }

  private static func isPureLineNumbers(_ code: String) -> Bool {
    let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return false }
    return trimmed.allSatisfy { $0.isNumber || $0.isWhitespace }
  }
}
