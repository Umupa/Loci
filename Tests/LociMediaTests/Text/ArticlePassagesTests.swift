import LociMedia
import Testing

struct ArticlePassagesTests {
  @Test func headingsAndParagraphsAreTranslatedWithTheirInlineMarkdown() {
    let markdown = """
      # The Tail at Scale

      Systems that respond **quickly** feel more fluid. See [the paper](https://example.com).

      ## Why Variability Exists?

      - Shared resources
      - Daemons, and `cron`

      > Queueing makes it worse.
      """
    #expect(
      ArticlePassages.of(markdown) == [
        "# The Tail at Scale",
        "Systems that respond **quickly** feel more fluid. See [the paper](https://example.com).",
        "## Why Variability Exists?",
        "Shared resources",
        "Daemons, and `cron`",
        "Queueing makes it worse.",
      ])
  }

  @Test func codePicturesTablesAndFormulasStayAsTheyAre() {
    let markdown = """
      ```swift
      let x = 1
      ```

      ![A chart](images/chart.png)

      | a | b |
      |---|---|
      | 1 | 2 |

      $$
      p = 1 - 0.99^{100}
      $$

      ---

      <div>raw</div>

      42%
      """
    #expect(ArticlePassages.of(markdown).isEmpty)
  }

  @Test func aPassageThatRepeatsIsTranslatedOnce() {
    #expect(ArticlePassages.of("Read on.\n\nMore.\n\nRead on.") == ["Read on.", "More."])
  }
}

/// Which code blocks hold words to translate: a prompt, a quote or a template is translated whole, code is not.
struct ProseBlockTests {
  @Test func aPromptWithoutALanguageIsProse() {
    let prompt = """
      You are a careful editor. Read the draft inside <draft> and rewrite it so it reads clearly.
      Keep the author's voice, and never invent facts that are not in {{source}}.

      - Fix grammar and spelling.
      - Return only the rewritten text.
      """
    #expect(ProseBlock.isProse(prompt, language: nil))
  }

  @Test func aBlockMarkedAsTextOrMarkdownIsProseWhenItReadsAsSentences() {
    let poem = "The fog comes\non little cat feet.\n\nIt sits looking\nover harbor and city\n"
    #expect(ProseBlock.isProse(poem, language: "text"))
    #expect(ProseBlock.isProse("# Summary\n\nWrite two sentences about the release.\n", language: "markdown"))
    #expect(ProseBlock.isProse(poem, language: "Prompt"))
  }

  @Test func aBlockMarkedWithAProgrammingLanguageIsCodeEvenWhenItReadsLikeWords() {
    #expect(!ProseBlock.isProse("print(\"Hello there, this is a friendly greeting\")\n", language: "python"))
    #expect(!ProseBlock.isProse("This sentence is only a comment in disguise.", language: "swift"))
  }

  @Test func codeWithoutALanguageIsStillCode() {
    let python = """
      def greet(name):
          print(f"Hello, {name}")
          return len(name)
      """
    let swift = "let x = 1\n"
    let json = #"{"name": "loci", "version": 2, "tags": ["read", "watch"]}"#
    let yaml = "name: build\non: push\njobs:\n  test:\n    runs-on: macos-26\n"
    #expect(!ProseBlock.isProse(python, language: nil))
    #expect(!ProseBlock.isProse(swift, language: nil))
    #expect(!ProseBlock.isProse(json, language: nil))
    #expect(!ProseBlock.isProse(yaml, language: nil))
  }

  @Test func aShellSessionIsCodeEvenWhenItsOutputReadsLikeWords() {
    let session = """
      $ brew install ffmpeg
      Downloading the latest version of ffmpeg and all of its dependencies now.
      Installation finished without any problems at all.
      """
    #expect(!ProseBlock.isProse(session, language: nil))
    #expect(!ProseBlock.isProse(session, language: "text"))
  }

  @Test func aLogOrAListOfNamesIsNotProse() {
    #expect(!ProseBlock.isProse("2026-12-25T10:00:01Z INFO server=api port=8080 ready\n", language: "text"))
    #expect(!ProseBlock.isProse("README.md\nPackage.swift\nSources/\n", language: nil))
  }
}

struct TranslatablePassagesTests {
  static let markdown = """
    # Prompts that work

    Give the model a role first.

    ```
    You are a patient tutor. Explain the idea in plain words, then ask one question to check understanding.
    ```

    ```python
    client.messages.create(model="claude", max_tokens=1024)
    ```
    """

  @Test func aProseBlockIsTranslatedWholeInReadingOrderAndCodeIsNot() {
    #expect(
      ArticlePassages.translatable(Self.markdown) == [
        "# Prompts that work",
        "Give the model a role first.",
        "```\nYou are a patient tutor. Explain the idea in plain words, then ask one question to check understanding.\n```",
      ])
  }

  @Test func keyPointsKeepCountingOnlyHeadingsAndParagraphs() {
    #expect(ArticlePassages.of(Self.markdown) == ["# Prompts that work", "Give the model a role first."])
  }

  @Test func aProseBlockInTheReadersLanguageNeedsNoTranslation() {
    let block = "```text\n你是一位耐心的老师。先用平实的话讲清楚这个概念，再问一个问题确认对方听懂了。\n```"
    #expect(!ArticlePassages.needsTranslation(block, into: "zh-Hans"))
    #expect(
      ArticlePassages.needsTranslation(
        "```text\nYou are a patient tutor. Explain the idea in plain words.\n```", into: "zh-Hans"))
  }
}
