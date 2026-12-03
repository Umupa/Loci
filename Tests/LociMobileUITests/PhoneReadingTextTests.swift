import Foundation
import Testing

@testable import LociMobileUI

#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

struct PhoneReadingTextTests {
  static func attribute<T>(_ key: NSAttributedString.Key, at words: String, in text: NSAttributedString) throws -> T? {
    let location = (text.string as NSString).range(of: words).location
    try #require(location != NSNotFound)
    return text.attribute(key, at: location, effectiveRange: nil) as? T
  }

  @Test func aCodeBlockIsOnePieceOfPaperOpenedByItsFirstLineAndClosedByItsLast() throws {
    let text = PhoneReadingText(markdown: "Before.\n\n```rust\nfn a() {\n    b();\n}\n```\n\nAfter.").string

    #expect(try Self.attribute(CodeLine.key, at: "fn a()", in: text) == CodeLine.first.rawValue)
    #expect(try Self.attribute(CodeLine.key, at: "b();", in: text) == CodeLine.middle.rawValue)
    #expect(try Self.attribute(CodeLine.key, at: "}", in: text) == CodeLine.last.rawValue)
    #expect(try Self.attribute(CodeLine.key, at: "After", in: text) as String? == nil)
    #expect(try Self.attribute(.backgroundColor, at: "fn a()", in: text) as PlatformColor? == nil)
  }

  @Test func aCodeBlockOfOneLineBothOpensAndClosesIt() throws {
    let text = PhoneReadingText(markdown: "```\nonly\n```").string

    #expect(try Self.attribute(CodeLine.key, at: "only", in: text) == CodeLine.only.rawValue)
  }

  @Test func aTablesColumnsStartPastTheWidestCellBeforeThem() throws {
    let text = PhoneReadingText(markdown: "| 隔离 | 没有 jailer |\n|---|---|\n| 文件 | 宿主根目录 |\n| 身份 | root |").string

    let header: NSParagraphStyle = try #require(try Self.attribute(.paragraphStyle, at: "隔离", in: text))
    let row: NSParagraphStyle = try #require(try Self.attribute(.paragraphStyle, at: "文件", in: text))
    let widest = NSAttributedString(string: "隔离", attributes: [.font: PlatformFont.systemFont(ofSize: 14)]).size().width
    #expect(header.tabStops.count == 1)
    #expect(header.tabStops == row.tabStops)
    #expect(try #require(header.tabStops.first).location > widest)
  }

  @Test func aQuoteHasARuleDownItsSideThatStopsAtItsLastParagraph() throws {
    let text = PhoneReadingText(markdown: "Before.\n\n> First.\n>\n> Last.\n\nAfter.").string

    #expect(try Self.attribute(ReadingRule.quote, at: "First", in: text) as CGFloat? != nil)
    #expect(try Self.attribute(ReadingRule.quoteEnds, at: "First", in: text) as Bool? == nil)
    #expect(try Self.attribute(ReadingRule.quoteEnds, at: "Last", in: text) == true)
    #expect(try Self.attribute(ReadingRule.quote, at: "After", in: text) as CGFloat? == nil)
  }

  @Test func aSectionBreakIsAHairlineWithoutAddingACharacter() throws {
    let text = PhoneReadingText(markdown: "Before.\n\n---\n\nAfter.").string

    #expect(text.string == "Before.\n\nAfter.")
    let breakAt = (text.string as NSString).range(of: "\n\n").location + 1
    #expect(text.attribute(ReadingRule.sectionBreak, at: breakAt, effectiveRange: nil) as? Bool == true)
  }

  @Test func codeWrapsBetweenWordsRatherThanInsideThem() throws {
    let text = PhoneReadingText(markdown: "```\nlet cid = vm.cid\n```").string

    let style: NSParagraphStyle = try #require(try Self.attribute(.paragraphStyle, at: "let cid", in: text))
    #expect(style.lineBreakMode == .byWordWrapping)
  }

  #if canImport(UIKit)
    @Test func aPictureIsNoWiderThanTheColumn() throws {
      let picture = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 600)).image { _ in }
      let text = PhoneReadingText(markdown: "![chart](a.png)", images: ["a.png": picture], column: 300).string

      let attachment: NSTextAttachment = try #require(
        text.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment)
      #expect(attachment.bounds.width == 300)
      #expect(attachment.bounds.height == 150)
    }
  #endif
}
