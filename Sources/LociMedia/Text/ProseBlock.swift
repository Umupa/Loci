import Foundation

/// A code block that holds words to read rather than code to run: a prompt, a quote, a template or a poem set in a
/// block. Such a block is translated whole, keeping its lines; any other code block stays as it is.
public enum ProseBlock {
  /// Whether `code`, a code block's text, is prose. A block marked with a programming or data language is code
  /// whatever it says; one marked as text, Markdown or a prompt, or not marked at all, is prose when most of its
  /// lines read as sentences and none of them as code or a command.
  public static func isProse(_ code: String, language: String?) -> Bool {
    let tag = language?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
    let marked = !tag.isEmpty
    if marked, !proseLanguages.contains(tag) { return false }
    let lines = code.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    guard !lines.isEmpty, !lines.contains(where: isCommand) else { return false }
    let words = lines.map(withoutPlaceholders)
    let codeLines = words.count(where: looksLikeCode)
    if Double(codeLines) > Double(words.count) * (marked ? 0.34 : 0.2) { return false }
    let characters = words.joined().filter { !$0.isWhitespace }
    guard !characters.isEmpty else { return false }
    let letters = Double(characters.count(where: \.isLetter)) / Double(characters.count)
    if letters < (marked ? 0.65 : 0.78) { return false }
    let sentences = words.count(where: isSentence)
    return sentences > 0 && Double(sentences) >= Double(words.count) / 2
  }

  private static let proseLanguages: Set<String> = [
    "text", "txt", "plain", "plaintext", "prose", "markdown", "md", "prompt", "quote", "email", "poem", "none",
    "nohighlight",
  ]

  private static let placeholders = [
    #"\{\{[^}]*\}\}"#, #"\{[A-Za-z_][A-Za-z0-9_]*\}"#, #"</?[A-Za-z][A-Za-z0-9_-]*>"#, #"`[^`]*`"#,
  ]

  /// The line without what a prompt fills in or marks up: `{{name}}`, `{name}`, a bare `<tag>`, inline code.
  private static func withoutPlaceholders(_ line: String) -> String {
    placeholders.reduce(line) { $0.replacingOccurrences(of: $1, with: " ", options: .regularExpression) }
  }

  private static let prompts = ["$ ", "% ", "# $ ", ">>> ", "... ", "PS> ", "PS ", "C:\\>", "sudo "]

  private static func isCommand(_ line: String) -> Bool {
    prompts.contains { line.hasPrefix($0) } || line.hasPrefix("#!")
  }

  private static let keywords = [
    "def ", "func ", "fn ", "function ", "class ", "import ", "return ",
    "return;", "package ", "public ", "private ", "static ", "struct ", "enum ", "interface ", "#include", "#define",
    "SELECT ", "INSERT ", "UPDATE ", "CREATE ", "DELETE ", "if (", "for (", "while (", "} else", "//", "/*", "<?",
    "<!--", "@",
  ]

  private static let codeShapes = [
    #"^(let|var|const|val|auto)\s+\w+\s*[:=]"#, #"^from\s+[\w.]+\s+import\s"#,
    #"^[A-Za-z_$][\w.$\[\]]*\s*(:|[-+*/%|&]?)=\s*\S"#, #"\b\w+\.\w+\("#, #"\b[a-z_]\w*\(\)"#,
    #"\w\([^)]*[=,"'][^)]*\)"#, #"^[{\[\]}]"#, #"^"[^"]+"\s*:"#, #"(=>|::|&&|\|\||==|!=)"#,
  ]

  private static func looksLikeCode(_ line: String) -> Bool {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    if keywords.contains(where: { trimmed.hasPrefix($0) }) { return true }
    if let last = trimmed.last, "{}".contains(last) { return true }
    if trimmed.hasSuffix(";"), trimmed.contains(where: { "=()".contains($0) }) { return true }
    if trimmed.hasSuffix("):") || trimmed.hasSuffix(") {") { return true }
    return codeShapes.contains { trimmed.range(of: $0, options: .regularExpression) != nil }
  }

  /// At least three words of letters, or a handful of CJK characters.
  private static func isSentence(_ line: String) -> Bool {
    let ideographs = line.unicodeScalars.count {
      (0x3040...0x9FFF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value)
    }
    if ideographs >= 6 { return true }
    let words = line.split(whereSeparator: \.isWhitespace).count { token in
      let core = token.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?'\"()[]“”‘’—-*_"))
      return core.count > 0 && Double(core.count(where: \.isLetter)) >= Double(core.count) * 0.8
    }
    return words >= 3
  }
}
