import Foundation
import LociGlance
import LociReaderKit
import SwiftMath

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// Per-reader cache for rendered LaTeX formulas and syntax-highlighted code words so re-laying out an
/// article after image arrival, rotation, or typography changes skips re-parsing unchanged blocks.
final class PhoneReadingCache {
  private struct FormulaKey: Hashable {
    let latex: String
    let display: Bool
    let size: Int
    let dark: Bool
  }

  private struct FormulaEntry {
    let image: PlatformImage
    let bounds: CGRect
  }

  private struct CodeKey: Hashable {
    let code: String
    let language: String
  }

  private var formulas: [FormulaKey: FormulaEntry] = [:]
  private var formulaOrder: [FormulaKey] = []
  private var codeWords: [CodeKey: [(NSRange, CodeWord)]] = [:]
  private var codeOrder: [CodeKey] = []
  private static let formulaCapacity = 256
  private static let codeCapacity = 128

  func formula(_ latex: String, display: Bool, size: CGFloat, dark: Bool) -> NSAttributedString? {
    let trimmed = latex.trimmingCharacters(in: .whitespacesAndNewlines)
    let key = FormulaKey(latex: trimmed, display: display, size: Int((size * 10).rounded()), dark: dark)
    let entry: FormulaEntry
    if let cached = formulas[key] {
      entry = cached
    } else {
      guard let built = Self.renderFormula(trimmed, display: display, size: size, dark: dark) else { return nil }
      formulas[key] = built
      formulaOrder.append(key)
      if formulaOrder.count > Self.formulaCapacity {
        formulas.removeValue(forKey: formulaOrder.removeFirst())
      }
      entry = built
    }
    let attachment = NSTextAttachment()
    attachment.image = entry.image
    attachment.bounds = entry.bounds
    return NSAttributedString(attachment: attachment)
  }

  func codeWords(in code: String, language: String?) -> [(NSRange, CodeWord)] {
    guard let language = language?.lowercased(), !language.isEmpty else { return [] }
    let key = CodeKey(code: code, language: language)
    if let cached = codeWords[key] { return cached }
    let computed = CodeWord.words(in: code, language: language)
    codeWords[key] = computed
    codeOrder.append(key)
    if codeOrder.count > Self.codeCapacity {
      codeWords.removeValue(forKey: codeOrder.removeFirst())
    }
    return computed
  }

  static func uncachedFormula(_ latex: String, display: Bool, size: CGFloat, dark: Bool) -> NSAttributedString? {
    let trimmed = latex.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let entry = renderFormula(trimmed, display: display, size: size, dark: dark) else { return nil }
    let attachment = NSTextAttachment()
    attachment.image = entry.image
    attachment.bounds = entry.bounds
    return NSAttributedString(attachment: attachment)
  }

  private static func renderFormula(_ latex: String, display: Bool, size: CGFloat, dark: Bool) -> FormulaEntry? {
    let ink = dark ? Ink.ink.dark : Ink.ink.light
    var image = MathImage(
      latex: latex, fontSize: display ? size * 1.15 : size,
      textColor: PlatformColor(ink), labelMode: display ? .display : .text, textAlignment: .left)
    let (error, rendered, layout) = image.asImage()
    guard error == nil, let rendered, let layout else { return nil }
    return FormulaEntry(
      image: rendered,
      bounds: CGRect(x: 0, y: -layout.descent, width: rendered.size.width, height: rendered.size.height))
  }
}
