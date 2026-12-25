import AppKit

/// Lays out a paragraph that carries a `BlockDecoration` and draws the decoration behind its text: the
/// background, hairline border, and language tag of a code block, the bar beside a quote, or the hairline of a rule.
final class BlockFragment: NSTextLayoutFragment {
  private let decoration: BlockDecoration
  private let indent: CGFloat
  private let language: String?
  private static let radius: CGFloat = Radius.group
  private static let barWidth: CGFloat = 3

  init(
    textElement: NSTextElement, range: NSTextRange?, decoration: BlockDecoration, indent: CGFloat,
    language: String? = nil
  ) {
    self.decoration = decoration
    self.indent = indent
    self.language = language
    super.init(textElement: textElement, range: range)
  }

  required init?(coder: NSCoder) {
    return nil
  }

  /// The decoration reaches the column's edges, beyond the text, and a code box its padding past the last line, which
  /// the text's last paragraph leaves no room for.
  override var renderingSurfaceBounds: CGRect {
    super.renderingSurfaceBounds.union(
      CGRect(
        x: -layoutFragmentFrame.minX, y: 0, width: columnWidth,
        height: layoutFragmentFrame.height + ReadingStyle.codePadding))
  }

  override func draw(at point: CGPoint, in context: CGContext) {
    context.saveGState()
    drawDecoration(at: point, in: context)
    context.restoreGState()
    super.draw(at: point, in: context)
  }

  private var columnWidth: CGFloat {
    textLayoutManager?.textContainer?.size.width ?? layoutFragmentFrame.width
  }

  private func drawDecoration(at point: CGPoint, in context: CGContext) {
    guard let first = textLineFragments.first?.typographicBounds, let last = textLineFragments.last?.typographicBounds
    else { return }
    let left = point.x - layoutFragmentFrame.minX
    let height = layoutFragmentFrame.height
    switch decoration {
    case .codeOnly, .codeFirst, .codeMiddle, .codeLast:
      let opensBlock = decoration == .codeOnly || decoration == .codeFirst
      let closesBlock = decoration == .codeOnly || decoration == .codeLast
      let top = opensBlock ? first.minY - ReadingStyle.codePadding : 0
      let bottom = closesBlock ? last.maxY + ReadingStyle.codePadding : height
      let x = left + indent - ReadingStyle.codePadding
      let rect = CGRect(x: x, y: point.y + top, width: left + columnWidth - x, height: bottom - top)
      let fillPath = Self.path(rect, top: opensBlock ? Self.radius : 0, bottom: closesBlock ? Self.radius : 0)
      context.setFillColor(Tones.well.cgColor)
      context.addPath(fillPath)
      context.fillPath()
      drawCodeBorder(rect: rect, opens: opensBlock, closes: closesBlock, in: context)
      if opensBlock, let language, !language.isEmpty {
        drawLanguageBadge(language, in: rect, context: context)
      }
    case .quote:
      context.setFillColor(Tones.line.cgColor)
      context.fill(
        CGRect(
          x: left + indent - ReadingStyle.quoteIndent, y: point.y + first.minY, width: Self.barWidth,
          height: last.maxY - first.minY))
    case .rule:
      context.setFillColor(Tones.line.cgColor)
      context.fill(CGRect(x: left + indent, y: point.y + height / 2, width: columnWidth - indent, height: 1))
    }
  }

  private func drawCodeBorder(rect: CGRect, opens: Bool, closes: Bool, in context: CGContext) {
    let inset = Size.hairline / 2
    let strokeRect = rect.insetBy(dx: inset, dy: 0)
    context.setStrokeColor(Tones.line.cgColor)
    context.setLineWidth(Size.hairline)
    if opens && closes {
      let full = strokeRect.insetBy(dx: 0, dy: inset)
      context.addPath(Self.path(full, top: Self.radius, bottom: Self.radius))
      context.strokePath()
      return
    }
    let border = CGMutablePath()
    if opens {
      let r = min(Self.radius, strokeRect.height, strokeRect.width / 2)
      let topY = strokeRect.minY + inset
      border.move(to: CGPoint(x: strokeRect.minX, y: strokeRect.maxY))
      border.addLine(to: CGPoint(x: strokeRect.minX, y: topY + r))
      border.addArc(
        tangent1End: CGPoint(x: strokeRect.minX, y: topY), tangent2End: CGPoint(x: strokeRect.minX + r, y: topY),
        radius: r)
      border.addLine(to: CGPoint(x: strokeRect.maxX - r, y: topY))
      border.addArc(
        tangent1End: CGPoint(x: strokeRect.maxX, y: topY), tangent2End: CGPoint(x: strokeRect.maxX, y: topY + r),
        radius: r)
      border.addLine(to: CGPoint(x: strokeRect.maxX, y: strokeRect.maxY))
    } else if closes {
      let r = min(Self.radius, strokeRect.height, strokeRect.width / 2)
      let botY = strokeRect.maxY - inset
      border.move(to: CGPoint(x: strokeRect.minX, y: strokeRect.minY))
      border.addLine(to: CGPoint(x: strokeRect.minX, y: botY - r))
      border.addArc(
        tangent1End: CGPoint(x: strokeRect.minX, y: botY), tangent2End: CGPoint(x: strokeRect.minX + r, y: botY),
        radius: r)
      border.addLine(to: CGPoint(x: strokeRect.maxX - r, y: botY))
      border.addArc(
        tangent1End: CGPoint(x: strokeRect.maxX, y: botY), tangent2End: CGPoint(x: strokeRect.maxX, y: botY - r),
        radius: r)
      border.addLine(to: CGPoint(x: strokeRect.maxX, y: strokeRect.minY))
    } else {
      border.move(to: CGPoint(x: strokeRect.minX, y: strokeRect.minY))
      border.addLine(to: CGPoint(x: strokeRect.minX, y: strokeRect.maxY))
      border.move(to: CGPoint(x: strokeRect.maxX, y: strokeRect.minY))
      border.addLine(to: CGPoint(x: strokeRect.maxX, y: strokeRect.maxY))
    }
    context.addPath(border)
    context.strokePath()
  }

  private func drawLanguageBadge(_ language: String, in rect: CGRect, context: CGContext) {
    let attributes: [NSAttributedString.Key: Any] = [
      .font: ReadingStyle.codeBadge,
      .foregroundColor: Tones.inkMuted.withAlphaComponent(0.75),
    ]
    let attributed = NSAttributedString(string: language, attributes: attributes)
    let size = attributed.size()
    guard rect.width > size.width + ReadingStyle.codePadding * 3 else { return }
    let badgeOrigin = CGPoint(x: rect.maxX - ReadingStyle.codePadding - size.width, y: rect.minY + 7)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    attributed.draw(at: badgeOrigin)
    NSGraphicsContext.restoreGraphicsState()
  }

  /// How far a code box's first line stops short of its edge, so the language in its corner never sits on the code.
  static func badgeRoom(for language: String) -> CGFloat {
    (language as NSString).size(withAttributes: [.font: ReadingStyle.codeBadge]).width + ReadingStyle.codePadding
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

/// Gives decorated paragraphs a `BlockFragment`; every other paragraph is laid out as usual.
final class BlockLayout: NSObject, NSTextLayoutManagerDelegate {
  func textLayoutManager(
    _ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: any NSTextLocation,
    in textElement: NSTextElement
  ) -> NSTextLayoutFragment {
    guard let paragraph = textElement as? NSTextParagraph, paragraph.attributedString.length > 0,
      let raw = paragraph.attributedString.attribute(BlockDecoration.key, at: 0, effectiveRange: nil) as? String,
      let decoration = BlockDecoration(rawValue: raw)
    else { return NSTextLayoutFragment(textElement: textElement, range: textElement.elementRange) }
    let style = paragraph.attributedString.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
    let language = paragraph.attributedString.attribute(.codeLanguage, at: 0, effectiveRange: nil) as? String
    return BlockFragment(
      textElement: textElement, range: textElement.elementRange, decoration: decoration,
      indent: style?.headIndent ?? 0, language: language)
  }
}

extension NSAttributedString.Key {
  /// The language label attached to the first line of a code block.
  static let codeLanguage = NSAttributedString.Key("lociCodeLanguage")
}
