import Foundation
import Testing

@testable import LociModel

struct PanelSwitchModelTests {
  @Test func projectSeenAffectsOnlyWatchProjects() {
    let project = Fixture.item
    let changes: Set<ContentChange> = [.projectSeen(project)]

    #expect(WatchProjects().isAffected(by: changes))
    #expect(!WatchPanelColumn(of: .chat).isAffected(by: changes))
    #expect(!WatchPanelColumn(of: .project(project)).isAffected(by: changes))
    #expect(!WatchNextUps(of: .chat).isAffected(by: changes))
    #expect(!WatchNextUps(of: .project(project)).isAffected(by: changes))
    #expect(!OneConversation(.project(project)).isAffected(by: changes))
    #expect(!OneConversation(.main).isAffected(by: changes))
    #expect(!HealthReport().isAffected(by: changes))
    #expect(!WatchTimers().isAffected(by: changes))
    #expect(!LociWorking().isAffected(by: changes))
    #expect(!RuntimeOverview().isAffected(by: changes))
  }

  @Test func scopedPanelChangesAndItemOrSourceChangesOnlyAffectRelevantHomes() {
    let projectA = EntityID()
    let projectB = EntityID()

    #expect(WatchPanelColumn(of: .chat).isAffected(by: [.panels(.chat)]))
    #expect(!WatchPanelColumn(of: .project(projectA)).isAffected(by: [.panels(.chat)]))
    #expect(!WatchProjects().isAffected(by: [.panels(.chat)]))
    #expect(WatchTimers().isAffected(by: [.panels(.chat)]))
    #expect(LociWorking().isAffected(by: [.panels(.chat)]))

    #expect(WatchPanelColumn(of: .project(projectA)).isAffected(by: [.panels(.project(projectA))]))
    #expect(!WatchPanelColumn(of: .project(projectB)).isAffected(by: [.panels(.project(projectA))]))
    #expect(!WatchPanelColumn(of: .chat).isAffected(by: [.panels(.project(projectA))]))
    #expect(WatchProjects().isAffected(by: [.panels(.project(projectA))]))

    #expect(WatchPanelColumn(of: .chat).isAffected(by: [.item(Fixture.item)]))
    #expect(!WatchPanelColumn(of: .project(projectA)).isAffected(by: [.item(Fixture.item)]))

    let sourceA = SourceKey(.project(projectA), "mkt")
    #expect(WatchPanelColumn(of: .project(projectA)).isAffected(by: [.source(sourceA)]))
    #expect(WatchPanelColumn(of: .chat).isAffected(by: [.source(sourceA)]))
    #expect(!WatchPanelColumn(of: .project(projectB)).isAffected(by: [.source(sourceA)]))
  }

  @Test func sourceValueDirectCodableRoundTripsAndRejectsInvalidInputs() throws {
    let base = Fixture.instant.millisecondsSince1970
    let values: [SourceValue] = [
      .number(123.45),
      .number(0),
      .text("hello"),
      .points([]),
      .points([
        SourcePoint(at: Timestamp(millisecondsSince1970: base), value: 1.5),
        SourcePoint(at: Timestamp(millisecondsSince1970: base + 60_000), value: 2.25),
      ]),
      .candles([
        SourceCandle(at: Timestamp(millisecondsSince1970: base), open: 10, high: 12, low: 9, close: 11),
        SourceCandle(at: Timestamp(millisecondsSince1970: base + 86_400_000), open: 11, high: 13, low: 10, close: 12),
      ]),
    ]
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    for value in values {
      let encoded = try encoder.encode(value)
      let decoded = try decoder.decode(SourceValue.self, from: encoded)
      #expect(decoded == value)
      #expect(SourceValue(json: try JSONValue(decoding: encoded)) == value)
    }

    let invalid = [
      "true",
      "false",
      "null",
      "{}",
      #"[[1700000000000, 1, 2]]"#,
      #"[[1700000000000, 1], [1700000000000, 1, 2, 3, 4]]"#,
      #"[[1e16, 1.0]]"#,
      #"[[1700000000000, true]]"#,
      #"[[1700000000000, "x"]]"#,
    ]
    for sample in invalid {
      #expect(throws: (any Error).self) {
        _ = try decoder.decode(SourceValue.self, from: Data(sample.utf8))
      }
    }
  }

  @Test func sourceHistoryCutAndNewestCandlesMatchAcrossSortedAndUnsortedSeries() {
    let base = Fixture.instant.millisecondsSince1970
    let orderedPoints = (0..<400).map { i in
      SourcePoint(at: Timestamp(millisecondsSince1970: base + Int64(i) * 600_000), value: Double(i))
    }
    let shuffledPoints = Array(orderedPoints.reversed())

    let cutOrdered = SourceHistory.cut(orderedPoints, to: .day, most: 60)
    let cutShuffled = SourceHistory.cut(shuffledPoints, to: .day, most: 60)
    #expect(cutOrdered == cutShuffled)
    #expect(cutOrdered.count == 60)
    #expect(cutOrdered.last == orderedPoints.last)
    #expect(SourceHistory.cut([], to: .day).isEmpty)

    let orderedCandles: [SourceCandle] = (0..<100).map { (i: Int) in
      let value = Double(i)
      let at = Timestamp(millisecondsSince1970: base + Int64(i) * 86_400_000)
      return SourceCandle(at: at, open: value, high: value + 1, low: value - 1, close: value)
    }
    let newestOrdered = SourceHistory.newestCandles(orderedCandles)
    let newestReversed = SourceHistory.newestCandles(Array(orderedCandles.reversed()))
    #expect(newestOrdered == newestReversed)
    #expect(newestOrdered.count == SourceHistory.mostCandles)
    #expect(newestOrdered.first == orderedCandles[40])
    #expect(newestOrdered.last == orderedCandles[99])
  }

  @Test func panelReadingsProjectionKeepsOnlyDrawnFieldsAndPreservesPanelTime() throws {
    let base = Fixture.instant.millisecondsSince1970
    let points = (0..<200).map { i in
      SourcePoint(at: Timestamp(millisecondsSince1970: base - Int64(200 - i) * 300_000), value: Double(i))
    }
    let candles = (0..<90).map { i in
      SourceCandle(
        at: Timestamp(millisecondsSince1970: base - Int64(90 - i) * 86_400_000),
        open: 1, high: 2, low: 0.5, close: 1.5)
    }
    let price = try #require(SourceField("mkt.etf.price"))
    let change = try #require(SourceField("mkt.etf.change"))
    let spark = try #require(SourceField("mkt.etf.spark"))
    let series = try #require(SourceField("hist.etf.series"))
    let candleField = try #require(SourceField("mkt.etf.candles"))
    let unused = try #require(SourceField("mkt.etf.unused"))

    let panel = Panel(
      name: "etf", title: "ETF", follow: "Track",
      body: .rows([
        .quotes([PanelQuote(name: "ETF", price: .field(price), change: .field(change), spark: spark)]),
        .line(PanelLineChart(value: .field(price), ranges: [.day: series, .month: series])),
        .candles(PanelCandles(series: candleField)),
      ]))

    let mktKey = SourceKey(.chat, "mkt")
    let histKey = SourceKey(.chat, "hist")
    let older = Timestamp(millisecondsSince1970: base - 60_000)
    let snapshots: [SourceKey: SourceSnapshot] = [
      mktKey: SourceSnapshot(
        fetched: Fixture.instant, tried: Fixture.instant, failures: 0,
        records: [
          "etf": [
            "price": .number(1.85), "change": .number(0.02), "spark": .points(points),
            "candles": .candles(candles), "unused": .points(points),
          ],
          "dropped": ["x": .number(99)],
        ],
        state: .object(["cursor": .string("opaque")]),
        breakage: SourceBreakage(since: older, failures: 1, problems: [SourceProblem("", "err")])),
      histKey: SourceSnapshot(
        fetched: older, tried: Fixture.instant, failures: 2,
        records: ["etf": ["series": .points(points)]]),
    ]

    let projected = PanelReadings.projected(for: [(.chat, panel)], from: snapshots)

    #expect(projected.number(.field(price), of: .chat) == 1.85)
    #expect(projected.number(.field(change), of: .chat) == 0.02)
    #expect(projected.value(unused, of: .chat) == nil)
    #expect(projected.value(series, of: .chat) == nil)
    #expect(projected.snapshots[mktKey]?.records["dropped"] == nil)
    #expect(projected.snapshots[mktKey]?.state == nil)
    #expect(projected.snapshots[mktKey]?.breakage == nil)
    if case .points(let trimmedSpark)? = projected.value(spark, of: .chat) {
      #expect(trimmedSpark == SourceHistory.cut(points, to: .day, most: 60))
      #expect(trimmedSpark.count <= 60)
    } else {
      Issue.record("Expected trimmed sparkline points")
    }
    if case .candles(let trimmedCandles)? = projected.value(candleField, of: .chat) {
      #expect(trimmedCandles.count == SourceHistory.mostCandles)
    } else {
      Issue.record("Expected trimmed candles")
    }
    #expect(projected.time(of: panel, in: .chat) == PanelDataTime(fetched: older, stale: true))
  }
}
