import Foundation
import LociGlance

#if canImport(UIKit)
  import UIKit
#endif

/// Where a line sits in its code block: the block's first and last lines round its background's corners, so the
/// lines between them read as one block of paper.
enum CodeLine: String {
  case only, first, middle, last
  static let key = NSAttributedString.Key("lociCodeLine")

  init(line: Int, of count: Int) {
    switch (line == 0, line == count - 1) {
    case (true, true): self = .only
    case (true, false): self = .first
    case (false, true): self = .last
    case (false, false): self = .middle
    }
  }

  var opens: Bool { self == .only || self == .first }
  var closes: Bool { self == .only || self == .last }
}

#if canImport(UIKit)
  /// Lays out a line of a code block and draws the block's background behind it, out to the column's edge.
  final class CodeFragment: NSTextLayoutFragment {
    private let line: CodeLine
    private let indent: CGFloat
    private static let radius: CGFloat = 10

    init(textElement: NSTextElement, range: NSTextRange?, line: CodeLine, indent: CGFloat) {
      self.line = line
      self.indent = indent
      super.init(textElement: textElement, range: range)
    }

    required init?(coder: NSCoder) {
      return nil
    }

    override var renderingSurfaceBounds: CGRect {
      super.renderingSurfaceBounds.union(
        CGRect(x: -layoutFragmentFrame.minX, y: 0, width: columnWidth, height: layoutFragmentFrame.height))
    }

    override func draw(at point: CGPoint, in context: CGContext) {
      context.saveGState()
      drawBackground(at: point, in: context)
      context.restoreGState()
      super.draw(at: point, in: context)
    }

    private var columnWidth: CGFloat {
      textLayoutManager?.textContainer?.size.width ?? layoutFragmentFrame.width
    }

    private func drawBackground(at point: CGPoint, in context: CGContext) {
      guard let first = textLineFragments.first?.typographicBounds, let last = textLineFragments.last?.typographicBounds
      else { return }
      let left = point.x - layoutFragmentFrame.minX
      let top = line.opens ? first.minY - ReadingFonts.codePadding : 0
      let bottom = line.closes ? last.maxY + ReadingFonts.codePadding * 0.6 : layoutFragmentFrame.height
      let x = left + indent - ReadingFonts.codePadding
      let rect = CGRect(x: x, y: point.y + top, width: left + columnWidth - x, height: bottom - top)
      context.setFillColor(Ink.nest.platform.resolvedColor(with: .current).cgColor)
      context.addPath(
        Self.path(rect, top: line.opens ? Self.radius : 0, bottom: line.closes ? Self.radius : 0))
      context.fillPath()
    }

    private static func path(_ rect: CGRect, top: CGFloat, bottom: CGFloat) -> CGPath {
      let path = CGMutablePath()
      path.move(to: CGPoint(x: rect.midX, y: rect.minY))
      path.addArc(
        tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY), radius: top)
      path.addArc(
        tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY),
        radius: bottom)
      path.addArc(
        tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY),
        radius: bottom)
      path.addArc(
        tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: top)
      path.closeSubpath()
      return path
    }
  }

  /// Gives each line of a code block a `CodeFragment`; every other paragraph is laid out as usual.
  final class CodeLayout: NSObject, NSTextLayoutManagerDelegate {
    func textLayoutManager(
      _ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: any NSTextLocation,
      in textElement: NSTextElement
    ) -> NSTextLayoutFragment {
      guard let paragraph = textElement as? NSTextParagraph, paragraph.attributedString.length > 0,
        let raw = paragraph.attributedString.attribute(CodeLine.key, at: 0, effectiveRange: nil) as? String,
        let line = CodeLine(rawValue: raw)
      else { return NSTextLayoutFragment(textElement: textElement, range: textElement.elementRange) }
      let style = paragraph.attributedString.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
      return CodeFragment(
        textElement: textElement, range: textElement.elementRange, line: line, indent: style?.headIndent ?? 0)
    }
  }
#endif
