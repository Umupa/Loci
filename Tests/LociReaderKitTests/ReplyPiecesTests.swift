import Foundation
import LociReaderKit
import Testing

/// C-S3, C-S5, C-S6, IP-S71: what of a reply becomes a document card or a link card, and what stays in the
/// bubbles, the same on the Mac and the phone.
struct ReplyPiecesTests {
  private static let kata = URL(string: "https://github.com/kata-containers/kata-containers")!
  private static let e2b = URL(string: "https://github.com/e2b-dev/infra")!

  @Test func aDocumentBlockBecomesADocumentWithItsTitleAndBody() {
    let bubble = """
      ```loci-doc
      # jailer 隔离了什么

      | | 没有 jailer | 有 jailer |
      |---|---|---|
      | 文件 | 宿主整个根目录 | chroot |
      ```
      """

    let pieces = ReplyPiece.pieces(in: bubble)

    #expect(
      pieces == [
        .document(
          LociDocument(
            title: "jailer 隔离了什么", body: "| | 没有 jailer | 有 jailer |\n|---|---|---|\n| 文件 | 宿主整个根目录 | chroot |"))
      ])
  }

  @Test func aDocumentFencedWithFourBackticksKeepsTheCodeInside() {
    let pieces = ReplyPiece.pieces(in: "````loci-doc\n# 启动\n\n```sh\njailer --id vm-42\n```\n````")

    #expect(pieces == [.document(LociDocument(title: "启动", body: "```sh\njailer --id vm-42\n```"))])
  }

  @Test func aDocumentStillBeingWrittenIsADocumentAlready() {
    let pieces = ReplyPiece.pieces(in: "就是这样：\n```loci-doc\n# 标题\n\n第一段")

    #expect(pieces == [.words("就是这样："), .document(LociDocument(title: "标题", body: "第一段"))])
  }

  @Test func aLinkOnALineOfItsOwnBecomesALinkAndTheWordsAroundItStay() {
    let pieces = ReplyPiece.pieces(
      in: "挑了两个：\n\(Self.kata.absoluteString)\n[e2b](\(Self.e2b.absoluteString))\n都是 microVM。")

    #expect(pieces == [.words("挑了两个："), .links([Self.kata, Self.e2b]), .words("都是 microVM。")])
  }

  @Test func aLinkInsideASentenceOrACodeBlockStaysInTheWords() {
    let sentence = "看 \(Self.kata.absoluteString) 这个"
    let code = "```\n\(Self.kata.absoluteString)\n```"

    #expect(ReplyPiece.pieces(in: sentence) == [.words(sentence)])
    #expect(ReplyPiece.pieces(in: code) == [.words(code)])
    #expect(ReplyPiece.pieces(in: "[两个](\(Self.kata.absoluteString)) 和 [另一个](\(Self.e2b.absoluteString))").count == 1)
  }

  @Test func aDocumentFencedWithFourBackticksKeepsADiagramInsideAndTheBoldAfterItInTheWords() {
    let reply = """
      先看结构：

      ````loci-doc
      # unkernel 怎么跑起来

      ```text
      ┌──────────────┐
      │ Node 进程     │
      └──────────────┘
      ```

      来源：https://docs.unkernel.dev/raw/index.md
      ````

      关键在于分工：**内核原生跑，只有用户程序是模拟的。**
      """

    let pieces = ReplyPiece.pieces(in: reply)

    #expect(
      pieces == [
        .words("先看结构："),
        .document(
          LociDocument(
            title: "unkernel 怎么跑起来",
            body:
              "```text\n┌──────────────┐\n│ Node 进程     │\n└──────────────┘\n```\n\n来源：https://docs.unkernel.dev/raw/index.md"
          )),
        .words("关键在于分工：**内核原生跑，只有用户程序是模拟的。**"),
      ])
  }

  @Test func aTildeFenceIsClosedOnlyByTildes() {
    let pieces = ReplyPiece.pieces(in: "~~~loci-doc\n# 步骤\n\n```\nls\n```\n~~~\n完")

    #expect(pieces == [.document(LociDocument(title: "步骤", body: "```\nls\n```")), .words("完")])
  }

  @Test func aRunShorterThanTheOpeningOneDoesNotCloseTheDocument() {
    let pieces = ReplyPiece.pieces(in: "````loci-doc\n# 例子\n\n```\n````")

    #expect(pieces == [.document(LociDocument(title: "例子", body: "```"))])
  }

  @Test func aReplysDocumentAndLinksOnTheirOwnLinesBecomeCards() throws {
    let pieces = ReplyPiece.pieces(in: "看这个\n\nhttps://github.com/a/b\n\n```loci-doc\n# 计划\n先读\n```\n就这样")
    let link = try #require(URL(string: "https://github.com/a/b"))

    #expect(
      pieces == [.words("看这个"), .links([link]), .document(LociDocument(title: "计划", body: "先读")), .words("就这样")])
  }
}
