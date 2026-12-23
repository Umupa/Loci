import Foundation

/// Deterministic 0ms Markdown pre-cleaning and immutable placeholder protection applied before LLM tidying.
public enum ArticlePreCleaner {
  /// A Markdown piece whose code blocks and images are swapped for immutable placeholders so the LLM
  /// cannot corrupt code or drop body pictures and spends fewer tokens.
  public struct Protected: Sendable {
    public let text: String
    public let codeBlocks: [String]
    public let images: [String]

    /// Restores every `⟦CODE_k⟧` and `⟦IMG_k⟧` token back to its exact original Markdown.
    public func restore(_ output: String) -> String {
      var result = output
      for (index, block) in codeBlocks.enumerated() {
        result = result.replacing("⟦CODE_\(index)⟧", with: block)
      }
      for (index, image) in images.enumerated() {
        result = result.replacing("⟦IMG_\(index)⟧", with: image)
      }
      return result
    }
  }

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
    result = cleanBrokenLinksAndNoise(result)
    result = normalizeLatexOutsideFences(result)
    result = cleanBlocks(result)
    result = result.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
    return result.trimmingCharacters(in: .whitespacesAndNewlines) + (markdown.hasSuffix("\n") ? "\n" : "")
  }

  /// Replaces fenced code blocks and Markdown images with `⟦CODE_k⟧` and `⟦IMG_k⟧` placeholders.
  public static func protect(_ markdown: String) -> Protected {
    var codeBlocks: [String] = []
    var images: [String] = []
    let lines = markdown.components(separatedBy: "\n")
    var outLines: [String] = []
    var index = 0
    while index < lines.count {
      let line = lines[index]
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if let fence = fencePrefix(of: trimmed) {
        var blockLines = [line]
        index += 1
        while index < lines.count {
          blockLines.append(lines[index])
          if lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence)
            && lines[index].trimmingCharacters(in: .whitespaces).allSatisfy({ $0 == fence.first })
          {
            index += 1
            break
          }
          index += 1
        }
        let token = "⟦CODE_\(codeBlocks.count)⟧"
        codeBlocks.append(blockLines.joined(separator: "\n"))
        outLines.append(token)
        continue
      }
      var updated = line
      while let match = updated.firstMatch(of: /!\[[^\]]*\]\([^)\s]+(?:\s+"[^"]*")?\)/) {
        let token = "⟦IMG_\(images.count)⟧"
        images.append(String(updated[match.range]))
        updated.replaceSubrange(match.range, with: token)
      }
      outLines.append(updated)
      index += 1
    }
    return Protected(text: outLines.joined(separator: "\n"), codeBlocks: codeBlocks, images: images)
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
