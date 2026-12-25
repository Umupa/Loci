import Markdown
import SwiftUI

/// A model's answer set from its Markdown: paragraphs, headings, lists, quotes and code, with bold, slanted,
/// code and links inside them. It is read again as it grows.
struct AnswerText: View {
  let markdown: String

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      ForEach(Array(AnswerBlock.blocks(of: markdown).enumerated()), id: \.offset) { _, block in
        view(of: block)
      }
    }
    .textSelection(.enabled)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private func view(of block: AnswerBlock) -> some View {
    switch block {
    case .paragraph(let text):
      Text(text).font(Self.body).foregroundStyle(Palette.ink).lineSpacing(3.5)
        .fixedSize(horizontal: false, vertical: true)
    case .heading(let text):
      Text(text).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Palette.ink).padding(.top, 3)
    case .list(let items, let ordered):
      VStack(alignment: .leading, spacing: 5) {
        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
          HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(verbatim: ordered ? "\(index + 1)." : "•")
              .font(ordered ? Self.body.monospacedDigit() : Self.body)
              .foregroundStyle(Palette.inkMuted)
              .frame(minWidth: 12, alignment: .trailing)
            Text(item).font(Self.body).foregroundStyle(Palette.ink).lineSpacing(3)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
    case .quote(let text):
      HStack(alignment: .top, spacing: 9) {
        RoundedRectangle(cornerRadius: 1).fill(Palette.lineStrong).frame(width: 2)
        Text(text).font(Self.body).foregroundStyle(Palette.inkMuted).lineSpacing(3)
          .fixedSize(horizontal: false, vertical: true)
      }
    case .code(let code):
      ScrollView(.horizontal) {
        Text(verbatim: code).font(.system(size: 12, design: .monospaced)).foregroundStyle(Palette.ink)
          .padding(.horizontal, 10).padding(.vertical, 8)
      }
      .scrollIndicators(.never)
      .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.fill))
    case .rule:
      Rectangle().fill(Palette.line).frame(height: Size.hairline).padding(.vertical, 2)
    }
  }

  private static let body = Font.system(size: 13.5)
}

/// One block of an answer.
enum AnswerBlock: Equatable {
  case paragraph(AttributedString)
  case heading(AttributedString)
  case list([AttributedString], ordered: Bool)
  case quote(AttributedString)
  case code(String)
  case rule

  static func blocks(of markdown: String) -> [AnswerBlock] {
    Document(parsing: markdown).children.compactMap { child in
      switch child {
      case let heading as Heading: .heading(inline(heading.children.map { $0.format() }.joined()))
      case let list as UnorderedList: .list(list.listItems.map(item), ordered: false)
      case let list as OrderedList: .list(list.listItems.map(item), ordered: true)
      case let quote as BlockQuote: .quote(inline(quote.children.map { $0.format() }.joined(separator: "\n")))
      case let code as CodeBlock: .code(code.code.trimmingCharacters(in: .newlines))
      case is ThematicBreak: .rule
      default: .paragraph(inline(child.format()))
      }
    }
  }

  private static func item(_ item: ListItem) -> AttributedString {
    inline(item.children.map { $0.format() }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
  }

  private static func inline(_ markdown: String) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    return (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
  }
}
