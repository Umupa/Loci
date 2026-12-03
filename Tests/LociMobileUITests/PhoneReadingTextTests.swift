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
}
