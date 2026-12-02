import AppKit
import Testing

@testable import LociUI

/// FB-S9: Markdown written in the feedback description takes its look as it is typed, its marks kept but fainter.
@MainActor
struct MarkdownTypingTests {
  @Test func aHeadingIsLargerAndBoldAndItsHashesFainter() throws {
    let text = Self.styled("# Steps\nplain")

    let heading = try #require(text.attribute(.font, at: 3, effectiveRange: nil) as? NSFont)
    let plain = try #require(text.attribute(.font, at: 9, effectiveRange: nil) as? NSFont)
    #expect(heading.pointSize > plain.pointSize)
    #expect(heading.fontDescriptor.symbolicTraits.contains(.bold))
    #expect(Self.color(text, at: 0) == Tones.inkFaint)
    #expect(Self.color(text, at: 3) == Tones.ink)
  }

  @Test func boldAndItalicWordsShowSoWithTheirStarsFainter() throws {
    let text = Self.styled("a **bold** and *slanted*")

    let bold = try #require(text.attribute(.font, at: 5, effectiveRange: nil) as? NSFont)
    let slanted = try #require(text.attribute(.font, at: 17, effectiveRange: nil) as? NSFont)
    #expect(bold.fontDescriptor.symbolicTraits.contains(.bold))
    #expect(slanted.fontDescriptor.symbolicTraits.contains(.italic))
    #expect(Self.color(text, at: 2) == Tones.inkFaint)
    #expect(Self.color(text, at: 8) == Tones.inkFaint)
    #expect(Self.color(text, at: 5) == Tones.ink)
  }

  @Test func codeIsMonospacedAndAListMarkerFainter() throws {
    let text = Self.styled("- run `make`\n- 中文 `x`")

    let code = try #require(text.attribute(.font, at: 8, effectiveRange: nil) as? NSFont)
    #expect(code.fontDescriptor.symbolicTraits.contains(.monoSpace))
    #expect(Self.color(text, at: 0) == Tones.inkFaint)
    let wide = try #require(text.attribute(.font, at: 19, effectiveRange: nil) as? NSFont)
    #expect(wide.fontDescriptor.symbolicTraits.contains(.monoSpace))
  }

  @Test func typingAgainTakesOffALookNoLongerWritten() throws {
    let text = Self.styled("**bold**")
    text.replaceCharacters(in: NSRange(location: 0, length: 2), with: "")
    MarkdownTyping.style(text, size: 13)

    let font = try #require(text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
    #expect(!font.fontDescriptor.symbolicTraits.contains(.bold))
    #expect(Self.color(text, at: 0) == Tones.ink)
  }

  private static func styled(_ string: String) -> NSMutableAttributedString {
    let text = NSMutableAttributedString(string: string)
    MarkdownTyping.style(text, size: 13)
    return text
  }

  private static func color(_ text: NSAttributedString, at index: Int) -> NSColor? {
    text.attribute(.foregroundColor, at: index, effectiveRange: nil) as? NSColor
  }
}
