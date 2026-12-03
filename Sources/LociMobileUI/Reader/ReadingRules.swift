import Foundation
import LociGlance

#if canImport(UIKit)
  import UIKit
#endif

/// The lines a reading draws beside its words without adding a character to them: an amber rule down the side
/// of a quote, and a hairline across a section break.
enum ReadingRule {
  /// On each paragraph of a quote: how far in from the column's edge its rule stands.
  static let quote = NSAttributedString.Key("lociQuoteRule")
  /// On the last paragraph of a quote, whose rule stops at its last line.
  static let quoteEnds = NSAttributedString.Key("lociQuoteEnds")
  /// On the empty paragraph a section break is set as.
  static let sectionBreak = NSAttributedString.Key("lociSectionBreak")

  static let width: CGFloat = 3
}

#if canImport(UIKit)
  /// A paragraph of a quote with its rule beside it, or a section break's hairline across the column.
  final class RuleFragment: NSTextLayoutFragment {
    enum Kind {
      case quote(at: CGFloat, ends: Bool)
      case sectionBreak
    }

    private let kind: Kind

    init(textElement: NSTextElement, range: NSTextRange?, kind: Kind) {
      self.kind = kind
      super.init(textElement: textElement, range: range)
    }

    required init?(coder: NSCoder) {
      return nil
    }

    private var columnWidth: CGFloat {
      textLayoutManager?.textContainer?.size.width ?? layoutFragmentFrame.width
    }

    override var renderingSurfaceBounds: CGRect {
      super.renderingSurfaceBounds.union(
        CGRect(x: -layoutFragmentFrame.minX, y: 0, width: columnWidth, height: layoutFragmentFrame.height))
    }

    override func draw(at point: CGPoint, in context: CGContext) {
      context.saveGState()
      let left = point.x - layoutFragmentFrame.minX
      switch kind {
      case .quote(let at, let ends):
        let first = textLineFragments.first?.typographicBounds.minY ?? 0
        let last = textLineFragments.last?.typographicBounds.maxY ?? layoutFragmentFrame.height
        let bottom = ends ? last : layoutFragmentFrame.height
        let rect = CGRect(x: left + at, y: point.y + first + 3, width: ReadingRule.width, height: bottom - first - 3)
        context.setFillColor(Ink.accent.platform.resolvedColor(with: .current).withAlphaComponent(0.7).cgColor)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
        context.fillPath()
      case .sectionBreak:
        let middle = point.y + (textLineFragments.first?.typographicBounds.midY ?? layoutFragmentFrame.height / 2)
        context.setFillColor(Ink.lineStrong.platform.resolvedColor(with: .current).cgColor)
        context.fill(CGRect(x: left, y: middle.rounded(), width: columnWidth, height: 1))
      }
      context.restoreGState()
      super.draw(at: point, in: context)
    }
  }

  /// Gives each line of a code block a `CodeFragment` and each paragraph of a quote or section break a
  /// `RuleFragment`; every other paragraph is laid out as usual.
  final class ReadingLayout: NSObject, NSTextLayoutManagerDelegate {
    func textLayoutManager(
      _ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: any NSTextLocation,
      in textElement: NSTextElement
    ) -> NSTextLayoutFragment {
      let range = textElement.elementRange
      guard let paragraph = textElement as? NSTextParagraph, paragraph.attributedString.length > 0 else {
        return NSTextLayoutFragment(textElement: textElement, range: range)
      }
      let text = paragraph.attributedString
      if let raw = text.attribute(CodeLine.key, at: 0, effectiveRange: nil) as? String,
        let line = CodeLine(rawValue: raw)
      {
        let style = text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        return CodeFragment(textElement: textElement, range: range, line: line, indent: style?.headIndent ?? 0)
      }
      if let at = text.attribute(ReadingRule.quote, at: 0, effectiveRange: nil) as? CGFloat {
        let ends = text.attribute(ReadingRule.quoteEnds, at: 0, effectiveRange: nil) != nil
        return RuleFragment(textElement: textElement, range: range, kind: .quote(at: at, ends: ends))
      }
      if text.attribute(ReadingRule.sectionBreak, at: 0, effectiveRange: nil) != nil {
        return RuleFragment(textElement: textElement, range: range, kind: .sectionBreak)
      }
      return NSTextLayoutFragment(textElement: textElement, range: range)
    }
  }
#endif
