import AppKit
import LociModel
import LociReaderKit
import Markdown

/// A cached rendered fragment for one top-level Markdown block, keeping its attributed text and relative
/// translation and code-block offsets so unchanged paragraphs skip parsing and typography work.
final class ReadingBlockFragment {
  let attributed: NSAttributedString
  let originalText: String
  let originalLength: Int
  let replacements: [TranslationMap.Replacement]
  let codeBlocks: [ReaderCodeBlock]
  let mermaidSources: Set<String>
  let endsWithNewline: Bool

  init(
    attributed: NSAttributedString, originalText: String, originalLength: Int,
    replacements: [TranslationMap.Replacement], codeBlocks: [ReaderCodeBlock], mermaidSources: Set<String>
  ) {
    self.attributed = attributed
    self.originalText = originalText
    self.originalLength = originalLength
    self.replacements = replacements
    self.codeBlocks = codeBlocks
    self.mermaidSources = mermaidSources
    self.endsWithNewline = attributed.string.hasSuffix("\n")
  }
}

/// Incremental Markdown AST and per-block `NSAttributedString` cache for `ContentReader`.
///
/// Re-parses the Markdown AST only when `markdown` changes; on streaming translation updates or image arrivals,
/// only the blocks whose dependencies actually changed are re-rendered.
@MainActor
final class ReadingTextPlan {
  private struct BlockDependencies {
    let passageKeys: [String]
    let imageSources: [String]
    let mermaidSources: [String]
  }

  private struct BlockRenderKey: Equatable {
    let index: Int
    let atDocumentStart: Bool
    let serif: Bool
    let bodySizeTenths: Int
    let dark: Bool?
    let byline: NSAttributedString?
    let mode: SubtitleMode?
    let order: SubtitleStyle.BilingualOrder?
    let translations: [String?]
    let images: [ObjectIdentifier?]
    let diagrams: [ObjectIdentifier?]
  }

  private var cachedMarkdown: String?
  private var parsedChildren: [any Markup] = []
  private var dependencies: [BlockDependencies] = []
  private var renderedByIndex: [Int: (key: BlockRenderKey, fragment: ReadingBlockFragment)] = [:]

  func render(
    markdown: String, byline: NSAttributedString?, images: [String: NSImage], serif: Bool,
    bodySize: CGFloat, dark: Bool?, translation: ShownTranslation?, cite: ((URL) -> Int?)?,
    diagrams: [String: NSImage]
  ) -> ReadingText {
    if cite != nil {
      return ReadingText(
        markdown: markdown, byline: byline, images: images, serif: serif, bodySize: bodySize, dark: dark,
        translation: translation, cite: cite, diagrams: diagrams)
    }
    if cachedMarkdown != markdown {
      let document = Document(parsing: markdown)
      let children = Array(document.children)
      cachedMarkdown = markdown
      parsedChildren = children
      dependencies = children.map(Self.extractDependencies)
      renderedByIndex.removeAll(keepingCapacity: true)
    }
    guard !parsedChildren.isEmpty else {
      return ReadingText(
        string: NSAttributedString(), codeBlocks: [], mermaidSources: [], map: .identity, fragments: [])
    }

    let sizeTenths = Int((bodySize * 10).rounded())
    let activeTranslation = (translation?.mode == SubtitleMode.original) ? nil : translation
    var fragments: [ReadingBlockFragment] = []
    fragments.reserveCapacity(parsedChildren.count)
    var hasEmittedText = false

    for index in parsedChildren.indices {
      let deps = dependencies[index]
      let blockTranslations = deps.passageKeys.map { activeTranslation?.passages[$0] }
      let hasAnyTranslation = blockTranslations.contains { $0 != nil }
      let key = BlockRenderKey(
        index: index,
        atDocumentStart: !hasEmittedText,
        serif: serif,
        bodySizeTenths: sizeTenths,
        dark: dark,
        byline: !hasEmittedText ? byline : nil,
        mode: hasAnyTranslation ? activeTranslation?.mode : nil,
        order: hasAnyTranslation ? activeTranslation?.order : nil,
        translations: blockTranslations,
        images: deps.imageSources.map { images[$0].map(ObjectIdentifier.init) },
        diagrams: deps.mermaidSources.map { diagrams[$0].map(ObjectIdentifier.init) })

      let fragment: ReadingBlockFragment
      if let hit = renderedByIndex[index], hit.key == key {
        fragment = hit.fragment
      } else {
        let built = Self.renderBlock(
          parsedChildren[index], atDocumentStart: !hasEmittedText, byline: byline, images: images,
          serif: serif, bodySize: bodySize, dark: dark, translation: activeTranslation, diagrams: diagrams)
        renderedByIndex[index] = (key, built)
        fragment = built
      }
      if fragment.attributed.length > 0 { hasEmittedText = true }
      fragments.append(fragment)
    }

    return Self.assemble(fragments)
  }

  private static func renderBlock(
    _ markup: any Markup, atDocumentStart: Bool, byline: NSAttributedString?, images: [String: NSImage],
    serif: Bool, bodySize: CGFloat, dark: Bool?, translation: ShownTranslation?, diagrams: [String: NSImage]
  ) -> ReadingBlockFragment {
    var renderer = MarkdownRenderer(
      byline: byline, images: images, serif: serif, bodySize: bodySize, dark: dark, translation: translation,
      diagrams: diagrams, cite: nil, startsAtTop: atDocumentStart)
    renderer.renderSingleBlock(markup)
    Serif.setCJKFonts(in: renderer.output)
    return ReadingBlockFragment(
      attributed: renderer.output,
      originalText: renderer.tracker.original,
      originalLength: renderer.tracker.originalLength,
      replacements: renderer.tracker.rawReplacements,
      codeBlocks: renderer.codeBlocks,
      mermaidSources: renderer.mermaidSources)
  }

  private static func assemble(_ fragments: [ReadingBlockFragment]) -> ReadingText {
    let combined = NSMutableAttributedString()
    var original = ""
    var originalOffset = 0
    var allReplacements: [TranslationMap.Replacement] = []
    var allCodeBlocks: [ReaderCodeBlock] = []
    var allMermaid: Set<String> = []

    for fragment in fragments {
      let shownOffset = combined.length
      combined.append(fragment.attributed)
      original.append(fragment.originalText)
      for replacement in fragment.replacements {
        allReplacements.append(
          TranslationMap.Replacement(
            shown: NSRange(location: shownOffset + replacement.shown.location, length: replacement.shown.length),
            advance: replacement.advance,
            replaced: NSRange(
              location: originalOffset + replacement.replaced.location, length: replacement.replaced.length),
            source: NSRange(
              location: originalOffset + replacement.source.location, length: replacement.source.length)))
      }
      for block in fragment.codeBlocks {
        allCodeBlocks.append(
          ReaderCodeBlock(
            language: block.language, code: block.code,
            range: NSRange(location: shownOffset + block.range.location, length: block.range.length)))
      }
      if !fragment.mermaidSources.isEmpty {
        allMermaid.formUnion(fragment.mermaidSources)
      }
      originalOffset += fragment.originalLength
    }

    if combined.string.hasSuffix("\n") {
      combined.deleteCharacters(in: NSRange(location: combined.length - 1, length: 1))
    }
    if original.hasSuffix("\n") {
      original.removeLast()
    }
    let shownLength = combined.length
    let clamped = allReplacements.map { replacement in
      TranslationMap.Replacement(
        shown: NSRange(
          location: replacement.shown.location,
          length: max(min(NSMaxRange(replacement.shown), shownLength) - replacement.shown.location, 0)),
        advance: replacement.advance, replaced: replacement.replaced, source: replacement.source)
    }
    let map = TranslationMap(original: original, replacements: clamped)
    return ReadingText(
      string: combined, codeBlocks: allCodeBlocks, mermaidSources: allMermaid, map: map, fragments: fragments)
  }

  nonisolated private static func extractDependencies(_ markup: any Markup) -> BlockDependencies {
    var passages: [String] = []
    var images: [String] = []
    var mermaids: [String] = []

    func walk(_ node: any Markup) {
      switch node {
      case let heading as Heading:
        passages.append(MarkdownRenderer.source(of: heading))
        for child in heading.children { walkInline(child) }
      case let paragraph as Paragraph:
        if paragraph.childCount == 1, let picture = paragraph.child(at: 0) as? Markdown.Image {
          if let source = picture.source { images.append(source) }
        }
        if FormulaText.display(in: paragraph.plainText) == nil {
          passages.append(MarkdownRenderer.source(of: paragraph))
        }
        for child in paragraph.children { walkInline(child) }
      case let code as CodeBlock:
        if code.language?.lowercased() == "mermaid" {
          mermaids.append(code.code)
        }
      case is Markdown.Table, is HTMLBlock, is ThematicBreak:
        break
      default:
        for child in node.children { walk(child) }
      }
    }

    func walkInline(_ node: any Markup) {
      if let picture = node as? Markdown.Image, let source = picture.source {
        images.append(source)
      }
      for child in node.children { walkInline(child) }
    }

    walk(markup)
    return BlockDependencies(passageKeys: passages, imageSources: images, mermaidSources: mermaids)
  }
}

extension ReaderTextView {
  /// Updates `textStorage` surgically over only the changed block range when transitioning between block-planned
  /// versions of an article, preserving TextKit 2 layout fragments for all untouched paragraphs.
  /// Returns the edited range in the old storage when an incremental update was applied, or `nil` on full reset.
  @discardableResult
  func applyText(_ next: ReadingText, replacing previous: ReadingText?) -> NSRange? {
    guard let storage = textStorage,
      let oldFragments = previous?.fragments, !oldFragments.isEmpty,
      let newFragments = next.fragments, !newFragments.isEmpty,
      storage.length == previous?.string.length
    else {
      setText(next.string)
      return nil
    }

    let oldCount = oldFragments.count
    let newCount = newFragments.count
    let sharedCap = oldCount == newCount ? oldCount : max(min(oldCount, newCount) - 1, 0)
    var prefixCount = 0
    while prefixCount < sharedCap && oldFragments[prefixCount] === newFragments[prefixCount] {
      prefixCount += 1
    }
    if prefixCount == oldCount && oldCount == newCount {
      return NSRange(location: storage.length, length: 0)
    }

    var suffixCount = 0
    while prefixCount + suffixCount < oldCount && prefixCount + suffixCount < newCount
      && oldFragments[oldCount - 1 - suffixCount] === newFragments[newCount - 1 - suffixCount]
    {
      suffixCount += 1
    }

    guard prefixCount > 0 || suffixCount > 0 else {
      setText(next.string)
      return nil
    }

    var prefixLength = 0
    for index in 0..<prefixCount {
      prefixLength += oldFragments[index].attributed.length
    }
    if prefixCount == oldCount, oldFragments.last?.endsWithNewline == true, prefixLength > 0 {
      prefixLength -= 1
    }
    if prefixCount == newCount, newFragments.last?.endsWithNewline == true, prefixLength > 0 {
      prefixLength = min(prefixLength, next.string.length)
    }

    var suffixLength = 0
    if suffixCount > 0 {
      for index in (oldCount - suffixCount)..<oldCount {
        suffixLength += oldFragments[index].attributed.length
      }
      if oldFragments.last?.endsWithNewline == true, suffixLength > 0 {
        suffixLength -= 1
      }
    }

    guard prefixLength + suffixLength <= storage.length,
      prefixLength + suffixLength <= next.string.length
    else {
      setText(next.string)
      return nil
    }

    let oldRange = NSRange(location: prefixLength, length: storage.length - prefixLength - suffixLength)
    let newRange = NSRange(location: prefixLength, length: next.string.length - prefixLength - suffixLength)
    guard oldRange.length > 0 || newRange.length > 0 else {
      return NSRange(location: prefixLength, length: 0)
    }

    let replacement = next.string.attributedSubstring(from: newRange)
    storage.beginEditing()
    storage.replaceCharacters(in: oldRange, with: replacement)
    storage.endEditing()
    resetLayoutTrackingAfterIncrementalEdit()
    return oldRange
  }
}
