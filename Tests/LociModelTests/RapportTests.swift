import Testing

@testable import LociModel

/// RA-S2, RA-S3: what the person said is noted where it was said, and the rapport cites it by day and time.
struct RapportTests {
  static let day = Day("2026-12-02")!

  @Test func aNoteTaggedHeardIsWhatThePersonSaidWithItsDayAndTime() {
    let notes = """
      # 2026-12-02

      - 14:07 [courses/01a22f69-42c3-7ec4-859a-f244bdba4e2c] Wrote lesson 3.
      - 16:36 [courses/01a22f69-42c3-7ec4-859a-f244bdba4e2c] [heard] 「怎么理解这一节」→ 术语太早，先给画面
      - 16:44 [main] [heard] 「为什么你的日报从来不发」→ 停了要当天说
      - [heard] no time, not citable
      """

    let heard = HeardNote.all(in: notes, of: Self.day)

    #expect(heard.map(\.stamp) == ["2026-12-02 16:36", "2026-12-02 16:44"])
    #expect(heard.first?.words == "「怎么理解这一节」→ 术语太早，先给画面")
  }

  @Test func theRapportCitesWhatItWasTakenFrom() {
    let rapport = Rapport("# Rapport\n\n## How\n- 先给画面再上术语。〔你说的〕2026-12-02 16:36「怎么理解这一节」\n")
    let heard = HeardNote.all(in: "- 16:36 [main] [heard] a\n- 16:44 [main] [heard] b\n", of: Self.day)

    #expect(heard.map(rapport.cites) == [true, false])
  }

  @Test func aRapportWithOnlyItsHeadingsHasNoEntryYet() {
    #expect(Rapport(Rapport.starting).isEmpty)
    #expect(Rapport("").isEmpty)
    #expect(!Rapport("# Rapport\n\n## How\n- 先给画面\n").isEmpty)
  }

  @Test func aTurnIsGivenTheFirstLinesAndToldWhenThereAreMore() {
    let long = Rapport("# Rapport\n" + (1...70).map { "- rule \($0)" }.joined(separator: "\n"))

    #expect(long.forTurn.contains("- rule 59\n") && !long.forTurn.contains("- rule 60\n"))
    #expect(long.forTurn.contains("RAPPORT.md has 71 lines; only the first 60 are here"))
    #expect(Rapport("# Rapport\n- one\n").forTurn == "# Rapport\n- one\n")
  }
}
