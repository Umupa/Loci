import LociMedia
import Testing

/// TD-S2, TD-S3: what a model may change about an article, and what it may not.
struct ArticleSurveyTests {
  static let article = """
    2026年11月18日

    We built the [sandbox](https://example.com/sandbox) so that commands stay inside it.

    ### Python

    ```
    def spawn(): pass
    ```

    ![A flow chart](images/flow.webp)

    The rest of the article explains, at some length, why that was worth the trouble it took to build.

    继续阅读：How performance stays fast
    """

  @Test func eachBlockIsListedOnALineWithItsNumberAndKind() {
    let lines = ArticleSurvey(Self.article).listing.split(separator: "\n")
    #expect(lines.count == 7)
    #expect(lines[1].hasPrefix("2 p We built the sandbox"))
    #expect(lines[2] == "3 h3 Python")
    #expect(lines[3] == "4 code def spawn(): pass")
    #expect(lines[4] == "5 img A flow chart")
  }

  @Test func leftoversGoHeadingsNestAndCodeGetsItsLanguage() {
    let edits = ArticleEdits(dropped: [1, 7], headings: [3: 2], languages: [4: "Python"])
    let tidied = ArticleSurvey(Self.article).applying(edits)
    #expect(!tidied.contains("2026年"))
    #expect(!tidied.contains("继续阅读"))
    #expect(tidied.contains("\n## Python\n"))
    #expect(tidied.contains("```python\ndef spawn(): pass\n```"))
    #expect(tidied.contains("[sandbox](https://example.com/sandbox)"))
  }

  @Test func noEditsLeaveEveryWord() {
    #expect(ArticleSurvey(Self.article).applying(ArticleEdits()) == Self.article + "\n")
  }

  @Test func codeAndPicturesInTheTextStay() {
    let tidied = ArticleSurvey(Self.article).applying(ArticleEdits(dropped: [4, 5]))
    #expect(tidied.contains("def spawn()"))
    #expect(tidied.contains("images/flow.webp"))
  }

  @Test func nothingGoesWhenTooMuchWould() {
    let tidied = ArticleSurvey(Self.article).applying(ArticleEdits(dropped: [1, 2, 6, 7]))
    #expect(tidied == Self.article + "\n")
  }

  @Test func numbersThatNameNoBlockAreIgnored() {
    let edits = ArticleEdits(dropped: [0, 99], headings: [99: 1, 3: 9], languages: [42: "swift"])
    #expect(ArticleSurvey(Self.article).applying(edits) == Self.article + "\n")
  }

  @Test func largeArticleSurveyBuildsFastAndCapsListingSize() {
    var blocks = ["Published: 2026-12-25"]
    for index in 1...120 {
      blocks.append("### Section \(index)")
      blocks.append(
        "Detailed systems paragraph \(index) with **formatting**, `inline_code`, and [link](https://example.com/\(index)) "
          + "explaining why single-pass AST traversal avoids quadratic Markdown re-parsing overhead.")
    }
    blocks.append("```\nlet fast = true\n```")
    blocks.append("Continue reading: Related post")
    let markdown = blocks.joined(separator: "\n\n")

    let start = ContinuousClock.now
    let survey = ArticleSurvey(markdown)
    let listing = survey.listing
    let tidied = survey.applying(
      ArticleEdits(dropped: [1, blocks.count], headings: [2: 2], languages: [blocks.count - 1: "swift"]))
    let elapsed = start.duration(to: .now)

    #expect(listing.split(separator: "\n").count == blocks.count)
    #expect(listing.count < 45_000)
    #expect(!tidied.contains("Published: 2026-12-25"))
    #expect(!tidied.contains("Continue reading: Related post"))
    #expect(tidied.contains("## Section 1"))
    #expect(tidied.contains("```swift\nlet fast = true\n```"))
    #expect(elapsed < .milliseconds(400))
  }
}
