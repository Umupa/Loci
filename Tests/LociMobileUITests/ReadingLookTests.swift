import Foundation
import LociReaderKit
import Testing

@testable import LociMobileUI

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// IP-S103: the size and spacing of the reading type, the same for articles and books, kept for the next opening.
struct ReadingLookTests {
  @Test func aNewReaderStartsAtTheStandardSizeAndSpacing() {
    #expect(ReadingLook.standard == ReadingLook(size: 18, spacing: .normal))
    #expect(ReadingLook(rawValue: "") == nil)
  }

  @Test func theSizeStaysWithinItsRange() {
    var look = ReadingLook(size: ReadingLook.sizes.upperBound, spacing: .normal)
    look.size += 1
    #expect(look.size == ReadingLook.sizes.upperBound)
    look = ReadingLook(size: 3, spacing: .tight)
    #expect(look.size == ReadingLook.sizes.lowerBound)
  }

  @Test func theChosenLookIsRememberedForTheNextOpening() throws {
    let defaults = try #require(UserDefaults(suiteName: "ReadingLookTests-\(UUID())"))
    let chosen = ReadingLook(size: 21, spacing: .loose)

    defaults.set(chosen.rawValue, forKey: ReadingLook.key)

    #expect(defaults.string(forKey: ReadingLook.key).flatMap(ReadingLook.init(rawValue:)) == chosen)
  }

  @Test func anArticleIsSetInTheChosenSizeAndSpacing() throws {
    let standard = PhoneReadingText(markdown: "A line.").string
    let larger = PhoneReadingText(markdown: "A line.", look: ReadingLook(size: 22, spacing: .loose)).string

    let font = try #require(larger.attribute(.font, at: 0, effectiveRange: nil) as? PlatformFont)
    let wide = try #require(larger.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
    let usual = try #require(standard.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
    #expect(font.pointSize == 22)
    #expect(wide.lineSpacing > usual.lineSpacing)
  }

  @Test func theStandardLookSetsAnArticleAsBefore() throws {
    let text = PhoneReadingText(markdown: "A line.").string

    let font = try #require(text.attribute(.font, at: 0, effectiveRange: nil) as? PlatformFont)
    let style = try #require(text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
    #expect(font.pointSize == 18)
    #expect(style.lineSpacing == 8)
  }

  @Test func aBookIsSetInTheChosenSizeAndLineHeight() {
    let look = ReadingLook(size: 20, spacing: .tight)
    let paint = BookPageStyle.Paint(
      paper: "transparent", ink: "#000000", muted: "#666666", well: "#EEEEEE", dark: false)

    let style = look.book(paint: paint, width: 390)

    #expect(style.css.contains("font-size: 20px"))
    #expect(style.css.contains("line-height: \(ReadingLook.Spacing.tight.lineHeight)"))
  }
}
