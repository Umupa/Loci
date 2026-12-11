import AppKit
import Foundation
import LociModel
import Observation
import SwiftUI
import Testing
import os

@testable import LociUI

/// Verifies panel invalidation isolation, zero-redecode layout caching, single-pass clipping layout,
/// non-destructive history caching, and fast chart figure/heat computations.
@MainActor
struct PanelEnginePerfTests {
  @Test func updatingOneSourceInvalidatesOnlyItsOwnReadingSlot() {
    let store = PanelReadingsStore()
    let now = Timestamp(millisecondsSince1970: 1_764_041_940_000)
    let keyA = SourceKey(.chat, "alpha")
    let keyB = SourceKey(.chat, "beta")
    let snapA1 = SourceSnapshot(fetched: now, records: ["r": ["v": .number(10)]])
    let snapA2 = SourceSnapshot(
      fetched: Timestamp(millisecondsSince1970: now.millisecondsSince1970 + 1000),
      records: ["r": ["v": .number(20)]])
    let snapB = SourceSnapshot(fetched: now, records: ["r": ["v": .number(99)]])

    store.update(with: PanelReadings([keyA: snapA1, keyB: snapB]))

    let aNotified = OSAllocatedUnfairLock(initialState: false)
    let bNotified = OSAllocatedUnfairLock(initialState: false)
    withObservationTracking {
      _ = store.slot(for: keyA).snapshot
    } onChange: {
      aNotified.withLock { $0 = true }
    }
    withObservationTracking {
      _ = store.slot(for: keyB).snapshot
    } onChange: {
      bNotified.withLock { $0 = true }
    }

    store.update(with: PanelReadings([keyA: snapA2, keyB: snapB]))

    #expect(aNotified.withLock { $0 })
    #expect(!bNotified.withLock { $0 })
    #expect(store.number(.field(SampleChartPanels.field("alpha.r.v")), of: .chat) == 20)
    #expect(store.number(.field(SampleChartPanels.field("beta.r.v")), of: .chat) == 99)
  }

  @Test func readingSlotCachesSortedCandlesAndSparklinesPerSnapshot() {
    let store = PanelReadingsStore()
    let now = Timestamp(millisecondsSince1970: 1_764_041_940_000)
    let key = SourceKey(.chat, "kline")
    let reversedCandles: [SourceCandle] = [
      SourceCandle(
        at: Timestamp(millisecondsSince1970: now.millisecondsSince1970), open: 11, high: 15, low: 9, close: 14),
      SourceCandle(
        at: Timestamp(millisecondsSince1970: now.millisecondsSince1970 - 86_400_000), open: 10, high: 12, low: 8,
        close: 11),
    ]
    let sparkPoints: [SourcePoint] = [
      SourcePoint(at: Timestamp(millisecondsSince1970: now.millisecondsSince1970 - 300_000), value: 1.0),
      SourcePoint(at: now, value: 1.2),
    ]
    let snapshot = SourceSnapshot(
      fetched: now,
      records: ["stock": ["daily": .candles(reversedCandles), "day": .points(sparkPoints)]])
    store.update(with: PanelReadings([key: snapshot]))

    let candleField = SampleChartPanels.field("kline.stock.daily")
    let sparkField = SampleChartPanels.field("kline.stock.day")
    let prepared = store.candles(candleField, of: .chat)
    #expect(prepared.candles.count == 2)
    #expect(prepared.candles[0].at < prepared.candles[1].at)
    #expect(prepared.low == 8)
    #expect(prepared.high == 15)
    #expect(store.candles(candleField, of: .chat) == prepared)
    #expect(store.spark(sparkField, of: .chat).count == 2)
  }

  @Test func layoutCacheDecodesOncePerPayloadAndSkipsDecodeAfterEncode() throws {
    let cache = TalkLayoutCache()
    let saved = TalkLayout.standard.holding(["a", "b"]).sizing("a", to: 220)
    let other = saved.arranged(.panelsBothSides)
    let raw = try JSONEncoder().encode(saved)
    let otherRaw = try JSONEncoder().encode(other)

    let first = cache.decode(raw)
    #expect(first == saved)
    #expect(cache.decodeCount == 1)

    for _ in 0..<25 {
      #expect(cache.decode(raw) == saved)
    }
    #expect(cache.decodeCount == 1)

    #expect(cache.decode(otherRaw) == other)
    #expect(cache.decode(raw) == saved)
    #expect(cache.decodeCount == 2)

    let updated = saved.arranged(.panelsLeft)
    let encoded = try #require(cache.encode(updated))
    #expect(cache.decode(encoded) == updated)
    #expect(cache.decodeCount == 2)
  }

  @Test func sourceHistoryCacheServesHitsInOrderAndInvalidatesWhenFetchedChanges() {
    let cache = SourceHistoryCache(capacity: 2)
    let source = SourceKey(.chat, "ndx")
    let field = SampleChartPanels.field("ndx.ndx.day")
    let t1 = Timestamp(millisecondsSince1970: 1_764_041_940_000)
    let t2 = Timestamp(millisecondsSince1970: t1.millisecondsSince1970 + 60_000)
    let keyDay = SourceHistoryCache.Key(source: source, field: field, range: .day)
    let keyWeek = SourceHistoryCache.Key(source: source, field: field, range: .fiveDays)
    let keyMonth = SourceHistoryCache.Key(source: source, field: field, range: .month)
    let p1 = [SourcePoint(at: t1, value: 100)]
    let p2 = [SourcePoint(at: t2, value: 200)]

    cache.store(p1, fetched: t1, for: keyDay)
    cache.store(p1, fetched: t1, for: keyWeek)
    #expect(cache.entry(for: keyDay)?.points == p1)
    cache.store(p2, fetched: t2, for: keyMonth)
    #expect(cache.entry(for: keyWeek) == nil)
    #expect(cache.entry(for: keyDay)?.points == p1)
    #expect(cache.entry(for: keyMonth)?.points == p2)

    let cut1 = cache.cutPoints(p1, for: keyDay, fetched: t1)
    #expect(cut1 == p1)
    let cut2 = cache.cutPoints(p2, for: keyDay, fetched: t2)
    #expect(cut2 == p2)
    #expect(cache.entry(for: keyDay)?.fetched == t2)
  }

  @Test func panelHeightsAndMarksStoresIsolateUpdatesPerPanelKey() {
    let heights = PanelHeights()
    let marks = PanelMarksStore()
    heights.sync(heights: ["a": 180, "b": 220], resize: { _, _ in })
    let lineKey = PanelLineKey(rawValue: "line-1")
    marks.update(with: ["a": [lineKey: PanelLineMark(pinned: true)]])

    let heightANotified = OSAllocatedUnfairLock(initialState: false)
    let heightBNotified = OSAllocatedUnfairLock(initialState: false)
    withObservationTracking {
      _ = heights.slot(for: "a").height
    } onChange: {
      heightANotified.withLock { $0 = true }
    }
    withObservationTracking {
      _ = heights.slot(for: "b").height
    } onChange: {
      heightBNotified.withLock { $0 = true }
    }

    let marksANotified = OSAllocatedUnfairLock(initialState: false)
    let marksBNotified = OSAllocatedUnfairLock(initialState: false)
    withObservationTracking {
      _ = marks.slot(for: "a").marks
    } onChange: {
      marksANotified.withLock { $0 = true }
    }
    withObservationTracking {
      _ = marks.slot(for: "b").marks
    } onChange: {
      marksBNotified.withLock { $0 = true }
    }

    heights.sync(heights: ["a": 260, "b": 220], resize: { _, _ in })
    marks.update(with: ["a": [lineKey: PanelLineMark(pinned: false, note: "updated")]])

    #expect(heightANotified.withLock { $0 })
    #expect(!heightBNotified.withLock { $0 })
    #expect(marksANotified.withLock { $0 })
    #expect(!marksBNotified.withLock { $0 })
  }

  @Test func panelEditorIncrementsFaceGenerationOnlyWhenNonItemFaceChanges() {
    let editor = PanelEditor()
    let panel1 = SampleItemPanels.week()
    editor.settle(on: panel1)
    #expect(editor.faceGeneration == 0)

    editor.settle(on: panel1)
    #expect(editor.faceGeneration == 0)

    let editedItems = SampleItemPanels.week(allDone: true)
    editor.settle(on: editedItems)
    #expect(editor.faceGeneration == 0)

    let reshaped = Panel(
      name: panel1.name, title: panel1.title, follow: panel1.follow,
      body: .rows([.sentence("New summary")]))
    editor.settle(on: reshaped)
    #expect(editor.faceGeneration == 1)
  }

  @Test func panelClipLayoutClipsLongAndPagedPanelsInASinglePass() {
    func measureHeight(_ view: some View, width: CGFloat = 360) -> CGFloat {
      let host = NSHostingView(rootView: view.frame(width: width).fixedSize(horizontal: false, vertical: true))
      host.layoutSubtreeIfNeeded()
      return host.fittingSize.height
    }

    let shortHeight = measureHeight(
      PanelCard(panel: SamplePanels.feed, actions: PanelSnapshots.actions, open: false))
    let pagedClosed = measureHeight(
      PanelCard(panel: SamplePanels.radar, actions: PanelSnapshots.actions, open: false))
    let pagedOpen = measureHeight(
      PanelCard(panel: SamplePanels.radar, actions: PanelSnapshots.actions, open: true))
    let stoodHeight = measureHeight(
      PanelCard(panel: SamplePanels.radar, actions: PanelSnapshots.actions, open: false)
        .environment(\.panelSizing, PanelSizing(height: 180, resize: { _ in })))

    #expect(shortHeight > 180 && shortHeight < 420)
    #expect(pagedClosed > 260 && pagedClosed < 420)
    #expect(pagedOpen > pagedClosed + 150)
    #expect(stoodHeight > 220 && stoodHeight < 290)
  }

  @Test func fastNumberFormattingMatchesReferenceICUAcrossEdgeCases() {
    let locale = Locale(identifier: "en_US")
    let samples: [Double] = [
      0, -0.0, 0.00001, -0.00001, 0.0118, -0.0186, 3.5, -3.5, 61.8, 1234.567, 20_912, 1_234_567.89,
    ]
    for value in samples {
      for digits in 0...3 {
        let expected = value.formatted(
          .number.locale(locale).grouping(.automatic).precision(.fractionLength(digits))
        ).replacing("-", with: "−")
        let normalizedExpected =
          expected == "−0" || expected == "−0.0" || expected == "−0.00" || expected == "−0.000"
          ? String(expected.dropFirst()) : expected
        #expect(PanelFigures.plain(value, digits: digits) == normalizedExpected)
      }
    }
    #expect(PanelFigures.plainUnformatted(20_261_123) == "20261123")
    #expect(PanelFigures.plainUnformatted(3.14) == "3.14")
    #expect(PanelFigures.plainUnformatted(-3.5) == "-3.5")
    #expect(PanelFigures.stop(-0.025, style: PanelStyle(format: .percent, digits: 1)) == "−2.5%")
  }

  @Test func heatFitAndZoneWidthsProduceExactCachedResults() {
    let codes = ["NVDA", "MSFT", "AAPL", "AMZN", "AVGO", "META", "GOOGL", "TSLA", "COST", "NFLX", "HC07", "HC08"]
    let sizes = HeatLayout.tiles(
      [8, 6, 5, 4, 3.5, 3, 2.6, 2.2, 1.2, 1, 0.35, 0.3], in: CGSize(width: 340, height: 150))
    let firstPass = zip(codes, sizes).map { PanelHeat.fit($0, in: $1.size) }
    let secondPass = zip(codes, sizes).map { PanelHeat.fit($0, in: $1.size) }
    #expect(firstPass == secondPass)

    for (index, code) in codes.enumerated() {
      let fit = firstPass[index]
      let size = sizes[index].size
      #expect(fit.size >= 1)
      let padding: CGFloat = PanelHeat.isRoomy(size) ? 8 : PanelHeat.inset
      let axisRoom = (fit.upward ? size.height : size.width) - 2 * padding
      if axisRoom > 0, fit.size > 1 {
        #expect(PanelHeat.width(of: code, size: fit.size) <= axisRoom + 0.01)
      }
    }

    let stopLabels = ["0", "3%", "10%", "20%"]
    let widths1 = stopLabels.map { PanelZonesView.width(of: $0) }
    let widths2 = stopLabels.map { PanelZonesView.width(of: $0) }
    #expect(widths1 == widths2)
    #expect(widths1.allSatisfy { $0 > 0 })
  }

  @Test func lineViewFetchesFullHistoryWhenSparkSharesFieldAndKeepsStreamOpenForRemoteUpdates() async throws {
    let now = SampleChartPanels.now
    let hour: Int64 = 3_600_000
    let field = SampleChartPanels.field("btc.btc.history")
    let priceField = SampleChartPanels.field("btc.btc.price")
    let source = SourceKey(.chat, "btc")
    let fullPoints = (0..<20).map { index in
      SourcePoint(
        at: Timestamp(millisecondsSince1970: now.millisecondsSince1970 - Int64(20 - index) * 24 * hour),
        value: 80_000 + Double(index) * 500)
    }
    let rawSnapshots: [SourceKey: SourceSnapshot] = [
      source: SourceSnapshot(
        fetched: now,
        records: ["btc": ["price": .number(90_000), "history": .points(fullPoints)]])
    ]
    let chart = PanelLineChart(value: .field(priceField), ranges: [.month: field])
    let panel = Panel(
      name: "btc", title: "BTC", follow: "watch btc",
      body: .rows([
        .quotes([PanelQuote(name: "BTC", price: .field(priceField), spark: field)]),
        .line(chart),
      ]))
    let projected = PanelReadings.projected(for: [(.chat, panel)], from: rawSnapshots)
    let store = PanelReadingsStore()
    store.update(with: projected)
    let cache = SourceHistoryCache()
    let streamHost = StreamingHistoryHost()
    let lineView = try #require(PanelLineView(chart: chart))
    let hostView = NSHostingView(
      rootView:
        lineView
        .frame(width: 340, height: 220)
        .environment(\.panelReadingsStore, store)
        .environment(\.panelReadingsHome, .chat)
        .environment(\.sourceHistoryCache, cache)
        .lociHost(streamHost))
    let window = NSWindow(
      contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: CGSize(width: 340, height: 220)),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = hostView
    window.orderBack(nil)
    defer { window.orderOut(nil) }

    try await eventually("line view to subscribe to WatchSourceHistory") {
      streamHost.subscriptionCount == 1
    }
    let staleCached = Array(fullPoints.prefix(2))
    streamHost.emit(.points(staleCached))
    let cacheKey = SourceHistoryCache.Key(source: source, field: field, range: .month)
    try await eventually("stale cached frame to land in history cache") {
      cache.entry(for: cacheKey)?.points == staleCached
    }

    streamHost.emit(.points(fullPoints))
    try await eventually("live remote update to replace stale frame without cancelling stream") {
      cache.entry(for: cacheKey)?.points == fullPoints && cache.entry(for: cacheKey)?.fetched == now
    }
    #expect(streamHost.subscriptionCount == 1)
  }

  @Test func historyCacheFinishesFirstFillAfterRapidSpanSwitchAndClosesStream() async throws {
    let now = SampleChartPanels.now
    let source = SourceKey(.chat, "ndx")
    let dayField = SampleChartPanels.field("ndx.ndx.day")
    let weekField = SampleChartPanels.field("ndx.ndx.week")
    let dayKey = SourceHistoryCache.Key(source: source, field: dayField, range: .day)
    let weekKey = SourceHistoryCache.Key(source: source, field: weekField, range: .fiveDays)
    let dayPoints = [SourcePoint(at: now, value: 100)]
    let weekPoints = [SourcePoint(at: now, value: 200)]

    let host = MultiKeyHistoryHost()
    let cache = SourceHistoryCache()
    let sink = HistorySink()

    cache.attach(sink, to: dayKey, fetched: now, host: host) { now }
    try await eventually("day stream to start") { host.subscriptionCount(for: dayKey) == 1 }

    cache.attach(sink, to: weekKey, fetched: now, host: host) { now }
    try await eventually("week stream to start") { host.subscriptionCount(for: weekKey) == 1 }

    host.emit(.points(dayPoints), for: dayKey)
    try await eventually("detached day stream to finish first cache fill and terminate") {
      cache.entry(for: dayKey)?.points == dayPoints && host.isTerminated(for: dayKey)
    }
    #expect(!host.isTerminated(for: weekKey))

    host.emit(.points(weekPoints), for: weekKey)
    try await eventually("active week stream to populate cache and deliver to sink") {
      cache.entry(for: weekKey)?.points == weekPoints && sink.points == weekPoints
    }

    cache.detach(sink, allowBackgroundFill: false)
    try await eventually("week stream to terminate after consumer detaches") {
      host.isTerminated(for: weekKey)
    }
  }

  @Test func pageReportPublishesPerPageMetricsWithoutMutatingInactivePages() {
    let metrics = PanelLayoutMetrics()
    let report = PanelPageReport()
    report.configure(activePage: 0, metrics: metrics, carry: nil)
    report.record(page: 0, displayedHeight: 320, hasOverflow: true)
    #expect(metrics.displayedHeight == 320)
    #expect(metrics.hasOverflow)

    report.record(page: 1, displayedHeight: 180, hasOverflow: false)
    #expect(metrics.displayedHeight == 320)
    #expect(metrics.hasOverflow)

    report.setActivePage(1)
    #expect(metrics.displayedHeight == 180)
    #expect(!metrics.hasOverflow)

    report.setActivePage(0)
    #expect(metrics.displayedHeight == 320)
    #expect(metrics.hasOverflow)
  }

  @Test func detachedBackgroundFillStreamStopsOnNilAndUnavailableDeliveries() async throws {
    let cache = SourceHistoryCache()
    let host = MultiKeyHistoryHost()
    let sink = HistorySink()
    let now = SampleChartPanels.now
    let source = SourceKey(.chat, "ndx")
    let dayKey = SourceHistoryCache.Key(source: source, field: SampleChartPanels.field("ndx.ndx.day"), range: .day)
    let weekKey = SourceHistoryCache.Key(
      source: source, field: SampleChartPanels.field("ndx.ndx.week"), range: .fiveDays)
    let monthKey = SourceHistoryCache.Key(
      source: source, field: SampleChartPanels.field("ndx.ndx.month"), range: .month)

    cache.attach(sink, to: dayKey, fetched: now, host: host) { now }
    try await eventually("day subscription to attach") {
      host.subscriptionCount(for: dayKey) == 1
    }
    cache.attach(sink, to: weekKey, fetched: now, host: host) { now }
    try await eventually("week subscription to attach") {
      host.subscriptionCount(for: weekKey) == 1
    }

    host.emit(nil, for: dayKey)
    try await eventually("detached stream to close on nil value") {
      host.isTerminated(for: dayKey)
    }

    cache.attach(sink, to: monthKey, fetched: now, host: host) { now }
    try await eventually("month subscription to attach") {
      host.subscriptionCount(for: monthKey) == 1
    }

    host.emitUnavailable(.offline, for: weekKey)
    try await eventually("detached stream to close on unavailable feed") {
      host.isTerminated(for: weekKey)
    }
    cache.detach(sink, allowBackgroundFill: false)
  }
}

private final class MultiKeyHistoryHost: LociModel.Host {
  private struct Entry {
    var count = 0
    var yieldFeed: (@Sendable (Feed<SourceHistory?>) -> Void)?
    var terminated = false
  }

  private let entries = OSAllocatedUnfairLock(initialState: [SourceHistoryCache.Key: Entry]())

  func subscriptionCount(for key: SourceHistoryCache.Key) -> Int {
    entries.withLock { $0[key]?.count ?? 0 }
  }

  func isTerminated(for key: SourceHistoryCache.Key) -> Bool {
    entries.withLock { $0[key]?.terminated ?? false }
  }

  func emit(_ history: SourceHistory?, for key: SourceHistoryCache.Key) {
    let yieldFeed = entries.withLock { $0[key]?.yieldFeed }
    yieldFeed?(.value(history))
  }

  func emitUnavailable(_ error: HostError, for key: SourceHistoryCache.Key) {
    let yieldFeed = entries.withLock { $0[key]?.yieldFeed }
    yieldFeed?(.unavailable(error))
  }

  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
    throw .invalidRequest("unused")
  }

  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> {
    AsyncStream { continuation in
      if let watch = subscription as? WatchSourceHistory {
        let key = SourceHistoryCache.Key(source: watch.source, field: watch.field, range: watch.range ?? .day)
        entries.withLock { map in
          var entry = map[key] ?? Entry()
          entry.count += 1
          entry.terminated = false
          entry.yieldFeed = { feed in
            switch feed {
            case .value(let history):
              if let value = history as? S.Value { continuation.yield(.value(value)) }
            case .unavailable(let error):
              continuation.yield(.unavailable(error))
            }
          }
          map[key] = entry
        }
        continuation.onTermination = { [entries] _ in
          entries.withLock { map in
            map[key]?.yieldFeed = nil
            map[key]?.terminated = true
          }
        }
      } else {
        continuation.finish()
      }
    }
  }

  func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .invalidRequest("unused") }
  func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload { throw .invalidRequest("unused") }
  func localFile(_ place: LocalPlace) async -> LocalFile? { nil }
  func modelSettingsAccess() async -> (any ModelSettingsAccess)? { nil }
}

private final class StreamingHistoryHost: LociModel.Host {
  private struct State {
    var count = 0
    var yield: (@Sendable (SourceHistory?) -> Void)?
  }

  private let state = OSAllocatedUnfairLock(initialState: State())

  var subscriptionCount: Int { state.withLock(\.count) }

  func emit(_ history: SourceHistory?) {
    let yield = state.withLock(\.yield)
    yield?(history)
  }

  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
    throw .invalidRequest("unused")
  }

  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> {
    AsyncStream { continuation in
      if S.self == WatchSourceHistory.self {
        state.withLock {
          $0.count += 1
          $0.yield = { history in
            if let value = history as? S.Value {
              continuation.yield(.value(value))
            }
          }
        }
        continuation.onTermination = { [state] _ in
          state.withLock { $0.yield = nil }
        }
      } else {
        continuation.finish()
      }
    }
  }

  func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .invalidRequest("unused") }
  func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload { throw .invalidRequest("unused") }
  func localFile(_ place: LocalPlace) async -> LocalFile? { nil }
  func modelSettingsAccess() async -> (any ModelSettingsAccess)? { nil }
}
