import Markdown
import Testing

@testable import LociMedia

/// Finding an article's passages again after tidying, and the cleanups that need no model.
struct ArticleTidyingTests {
  @Test func passagesFindTheirTidiedSelves() {
    let old = [
      "We built the [sandbox ⁠（在新窗口中打开）](https://example.com/sandbox) so commands stay inside it.",
      "Plain words stay the same.",
      "**Bold** words became plain.",
      "A passage the tidying removed.",
    ]
    let tidied = [
      "We built the [sandbox](https://example.com/sandbox) so commands stay inside it.",
      "Plain words stay the same.",
      "Bold words became plain.",
    ]
    #expect(
      ArticleTidying.passages(old, in: tidied) == [
        "We built the [sandbox](https://example.com/sandbox) so commands stay inside it.",
        "Plain words stay the same.", "Bold words became plain.", nil,
      ])
  }

  @Test func preCleanerCleansLinksNoiseCaptionsCodeAndLatexAtZeroCost() {
    let dirty = """
      Read [broken
      link ⁠（在新窗口中打开）](https://example.com/a) and \\(x + y\\).

      \\[E = mc^2\\]

      ```
      1
      2
      3
      ```

      #### Python

      ```
      print("hi")
      ```

      ![Diagram](images/d.png)

      *Diagram*
      """
    let cleaned = ArticlePreCleaner.clean(dirty)
    #expect(cleaned.contains("[broken link](https://example.com/a)"))
    #expect(cleaned.contains("$x + y$"))
    #expect(cleaned.contains("$$E = mc^2$$"))
    #expect(cleaned.contains("```python\nprint(\"hi\")\n```"))
    #expect(!cleaned.contains("\n1\n2\n3\n"))
    #expect(!cleaned.contains("*Diagram*"))
  }

  /// X sets a whole article as the first item of a list, with every line a paragraph and a reply after it.
  @Test func anArticleSetAsAListItemComesOutOfTheList() {
    let page = """
      - [![Cover](images/a.png)](https://x.com/a)
      \t## How I use it
      \tFirst paragraph.
      \tSecond paragraph.
      \t```
      \tlet x = 1
      \t\tindented
      \t```
      \t- one
      \t- two
      \tLast paragraph.
      - A reply.
      """
    let cleaned = ArticlePreCleaner.clean(page)
    #expect(
      cleaned.contains(
        "\n\n## How I use it\n\nFirst paragraph.\n\nSecond paragraph.\n\n```\nlet x = 1\n\tindented\n```"))
    #expect(cleaned.contains("- one\n- two\n\nLast paragraph.\n\nA reply."))
    #expect(ArticlePreCleaner.clean(cleaned) == cleaned)
  }

  @Test func anOrdinaryListStaysAList() {
    let list = "- one\n- two\n- three"
    #expect(ArticlePreCleaner.clean(list) == list)
  }

  @Test func directMarkupPlainWordsMatchMarkdownParsingWithoutReformatting() {
    let sample = "## Tail **Latency** with `epoll` and [queues](https://example.com)"
    let doc = Document(parsing: sample)
    #expect(ArticleTidying.plain(doc) == ArticleTidying.plain(sample))
    #expect(ArticleTidying.plain(doc) == "Tail Latency with epoll and queues")
  }

  @Test func localZeroMsFilterSkipsCodeMathURLsAndNumbersWhileKeepingCurrencyAndProse() {
    let skipped = [
      "```rust\nfn main() {}\n```",
      "$$E = mc^2$$",
      "\\[\\sum_{i=1}^n x_i\\]",
      "$x_1 + x_2 = y$",
      "\\(a^2 + b^2 = c^2\\)",
      "`cargo test --workspace`",
      "https://example.com/docs/path",
      "[https://example.com](https://example.com)",
      "---",
      "2026-12-25 10:30",
      "42.5%",
    ]
    for block in skipped {
      #expect(!ArticlePassages.hasTranslatableWords(in: block))
      #expect(!ArticlePassages.needsTranslation(block, into: "zh-Hans"))
    }
    #expect(!ArticlePassages.needsTranslation("这是一段已经用中文写好的段落，不需要再翻译。", into: "zh-Hans"))

    let kept = [
      "Tickets cost $10 or $20 at the door.",
      "Latency improves when `TCP_NODELAY` and $p_{99}$ bounds hold.",
      "Read [the paper](https://example.com/paper.pdf).",
    ]
    for prose in kept {
      #expect(ArticlePassages.hasTranslatableWords(in: prose))
      #expect(ArticlePassages.needsTranslation(prose, into: "zh-Hans"))
    }

    let start = ContinuousClock.now
    for _ in 0..<500 {
      for block in skipped { _ = ArticlePassages.hasTranslatableWords(in: block) }
      for prose in kept { _ = ArticlePassages.hasTranslatableWords(in: prose) }
    }
    #expect(start.duration(to: .now) < .milliseconds(500))
  }
}
