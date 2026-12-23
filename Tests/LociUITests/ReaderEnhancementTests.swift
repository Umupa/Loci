import AppKit
import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// Verifies reader performance helpers, appearance-aware formulas, code block metadata,
/// adaptive figures, in-page find, and progress/pause states.
@MainActor
struct ReaderEnhancementTests {
  @Test func scrollProgressBoxQuantizesSmallChangesAndKeepsEndpoints() {
    let box = ScrollProgressBox()
    box.update(0.25)
    #expect(box.share == 0.25)
    box.update(0.2505)
    #expect(box.share == 0.25)
    box.update(0.253)
    #expect(box.share == 0.253)
    box.update(1.0)
    #expect(box.share == 1.0)
    box.update(0.0)
    #expect(box.share == 0.0)
  }

  @Test func formulaAttachmentRendersSeparatelyForLightAndDarkAppearances() throws {
    let light = try #require(Formula.attachment("E = mc^2", display: false, size: 17, dark: false))
    let dark = try #require(Formula.attachment("E = mc^2", display: false, size: 17, dark: true))
    let lightImage = try #require(
      (light.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment)?.image)
    let darkImage = try #require(
      (dark.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment)?.image)
    #expect(lightImage !== darkImage)
  }

  @Test func readerSearchFindsAllCaseInsensitiveOccurrences() {
    let sample = "Swift runs fast. swiftUI renders smoothly, and SWIFT stays readable."
    let matches = ReaderSearch.matches(of: "swift", in: sample)
    #expect(matches.count == 3)
    #expect(ReaderSearch.matches(of: "   ", in: sample).isEmpty)
  }

  @Test func readingTextRecordsCodeBlocksAndDynamicFigureBounds() throws {
    let markdown = """
      # Intro

      ## Section One

      ```swift
      let answer = 42
      ```

      ## Section Two

      ![](images/diagram.png)
      """
    let picture = NSImage(size: NSSize(width: 800, height: 400), flipped: false) { _ in true }
    let text = ReadingText(markdown: markdown, images: ["images/diagram.png": picture])

    #expect(text.headings.count == 3)
    let block = try #require(text.codeBlocks.first)
    #expect(block.language == "swift")
    #expect(block.code.contains("let answer = 42"))

    let pictureRange = (text.plain as NSString).range(of: "\u{FFFC}")
    let attachment = try #require(
      text.string.attribute(.attachment, at: pictureRange.location, effectiveRange: nil) as? ReaderFigureAttachment)
    let narrow = attachment.attachmentBounds(
      for: [:], location: DummyLocation(), textContainer: nil,
      proposedLineFragment: CGRect(x: 0, y: 0, width: 320, height: 20), position: .zero)
    let wide = attachment.attachmentBounds(
      for: [:], location: DummyLocation(), textContainer: nil,
      proposedLineFragment: CGRect(x: 0, y: 0, width: 900, height: 20), position: .zero)
    #expect(narrow.width == 320)
    #expect(narrow.height == 160)
    #expect(wide.width == 800)
    #expect(wide.height == 400)
  }

  @Test func binarySearchTranslationMapStaysExactAcrossManyPassages() throws {
    let paragraphs = (1...120).map { "Paragraph \($0) describes distributed systems." }
    let markdown = paragraphs.joined(separator: "\n\n")
    let passages = Dictionary(uniqueKeysWithValues: paragraphs.enumerated().map { ($1, "第 \($0 + 1) 段介绍分布式系统。") })

    for order in SubtitleStyle.BilingualOrder.allCases {
      for mode in [SubtitleMode.both, .translation] {
        let original = ReadingText(markdown: markdown)
        let translated = ReadingText(
          markdown: markdown,
          translation: ShownTranslation(passages: passages, mode: mode, order: order))
        for target in [1, 37, 89, 120] {
          let needle = "Paragraph \(target) describes"
          let quoteRange = (original.plain as NSString).range(of: needle)
          let passage = try #require(original.quote(quoteRange))
          let shownRange = try #require(translated.range(of: passage.quote))
          let shown = (translated.plain as NSString).substring(with: shownRange)
          if mode == .translation {
            #expect(shown == "第 \(target) 段介绍分布式系统。")
          } else {
            #expect(shown == needle)
          }
        }
      }
    }
  }

  @Test func articleProgressStatesExposePausedAndRunningFlags() {
    let pausedTidy = ArticleTidiness(progress: .paused(Fraction(0.4), done: 3, total: 8))
    #expect(!pausedTidy.running)
    #expect(pausedTidy.active)

    let pausedLang = ArticleLanguage(
      translation: nil, progress: .paused(Fraction(0.3), done: 48, total: 160))
    #expect(!pausedLang.running)
    #expect(pausedLang.paused)
    #expect(pausedLang.active)
  }
}

private final class DummyLocation: NSObject, NSTextLocation {
  func compare(_ location: any NSTextLocation) -> ComparisonResult { .orderedSame }
}
