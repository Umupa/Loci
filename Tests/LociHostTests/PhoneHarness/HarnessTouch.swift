import Foundation
import GRDB
import LociModel

@testable import LociHost
@testable import LociStore

extension HarnessCommand {
  /// What the touch tests add to the seed, planted afresh each time it is asked for, and what they read back:
  /// the order and marks of the home's panels, what the companion was asked, and the panels the person asked to
  /// be refreshed, whether or not the refresh has run. A word said in the touch project from the Mac leaves a
  /// reply there the phone has not seen.
  static let touch: [HarnessCommand] = [
    doing("plant-touch") { mac, _ in try await TouchSeed.plant(on: mac) },
    replying("column") { mac, _ in
      let column = try await mac.now(WatchPanelColumn(of: .chat))
      return TouchColumn(
        order: column.slots.compactMap(\.name), refreshing: column.refreshing.sorted(),
        marks: column.marks.mapValues { lines in
          Dictionary(uniqueKeysWithValues: lines.map { ($0.key.rawValue, $0.value) })
        })
    },
    replying("prompts") { _, _ in HarnessSeed.agent.prompts },
    replying("asked-refreshes") { mac, _ in
      try await mac.local.database.queue.read { db in
        try String.fetchAll(db, sql: "SELECT body FROM inbox ORDER BY seq")
      }.compactMap { body -> String? in
        guard case .panel(let name, true, _) = try? StoreDatabase.decoded(Event.self, body).source else { return nil }
        return name
      }
    },
    doing("project-reply") { mac, _ in
      _ = try await mac.local.run(SendMessage(to: .project(try await TouchSeed.project(on: mac)), text: "Mac 上问了一句"))
    },
    replying("project-conversation") { mac, _ in
      try await mac.now(OneConversation(.project(try await TouchSeed.project(on: mac))))
    },
  ]
}

/// The home's panels as the touch tests read them: names top to bottom, the ones refreshing, and the person's
/// marks on list lines by panel and line.
struct TouchColumn: Encodable {
  let order: [String]
  let refreshing: [String]
  let marks: [String: [String: PanelLineMark]]
}

extension PanelSlot {
  fileprivate var name: String? {
    switch self {
    case .reading: nil
    case .panel(let panel), .pinned(_, let panel): panel.name
    }
  }
}

/// A panel with one row of every kind the phone draws, its charts reading a source the seed writes, so each
/// kind can be found, expanded and pressed on.
enum TouchSeed {
  static let source = SourceKey(.chat, "touch")
  /// The trend's last value; the line chart shows it when nothing is pressed.
  static let latest = 1.284

  /// Writes the touch panels as they first were, so each test starts from the same items and lines.
  static func plant(on mac: HarnessMac) async throws {
    try mac.local.database.recordFetch(source, records: records(now: .now), state: nil, at: Timestamp(.now))
    for panel in [kinds, swipes, lines] {
      _ = try await mac.local.run(SavePanel(panel, in: .chat))
    }
    _ = try await project(on: mac)
    for title in lineTitles {
      _ = try await mac.local.run(
        MarkPanelLine(PanelRef(lines.name, in: .chat), PanelLineKey(rawValue: title), PanelLineMark()))
    }
  }

  /// The companion's answers to the touch scenarios: a refresh of the panel of every kind that never ends, so the
  /// panel stays refreshing; twenty sentences a second apart when asked to talk longer, so there is time to stop it;
  /// and a link and a document, each on a line of its own, when asked for them.
  static func reply(to prompt: String) -> FakeAgent.Behavior? {
    if prompt.contains("Refresh the panel `kinds`") { return .hang }
    if prompt.contains("说久一点") {
      return .paced((1...20).map { "长回答第 \($0) 句。" }, every: .seconds(1))
    }
    guard prompt.contains("链接和文档") else { return nil }
    return .reply("看这两样。\n\nhttps://example.com\n\n````loci-doc\n# 冷启动笔记\n快照恢复比冷启动快一个数量级。\n````")
  }

  static let projectName = "沙箱调研"

  /// The touch project, started the first time it is asked for: named, with a panel and a card of its own.
  static func project(on mac: HarnessMac) async throws -> Project.ID {
    let bar = try await mac.now(WatchProjects())
    if let found = bar.projects.first(where: { $0.name == projectName }) { return found.id }
    let project = try await mac.local.run(StartProject("一起调研沙箱"))
    _ = try await mac.local.run(RenameProject(project.id, to: projectName))
    _ = try await mac.local.run(SavePanel(projectPanel, in: .project(project.id)))
    _ = try await mac.local.run(
      AddNextUp("调研的下一步", asking: "要先比较冷启动吗？", key: "touch-project", in: .project(project.id)))
    return project.id
  }

  static let projectPanel = Panel(
    name: "findings", title: "调研发现", follow: "盯着调研的发现",
    body: .rows([.sentence("已经比较了 **三家** 沙箱。")]))

  static let lineTitles = ["第一条消息", "第二条消息", "第三条消息", "第四条消息"]

  static let swipes = Panel(
    name: "swipes", title: "滑一滑", follow: "盯着要滑的条目",
    body: .rows([
      .sentence("还有 **四条** 要滑。"),
      .items(
        PanelItems(
          id: "swipes", adds: true, checks: true,
          items: [
            PanelItem(id: "s1", text: "往右滑就勾上", by: .you),
            PanelItem(id: "s2", text: "往左滑就置顶", by: .you),
            PanelItem(id: "s3", text: "滑一点点不算", by: .you),
            PanelItem(id: "s4", text: "伙伴提议看一眼", by: .loci, proposed: true, why: "和快照有关"),
          ])),
      .items(PanelItems(id: "notes", name: "只记着", items: [PanelItem(id: "n1", text: "不能勾的一条", by: .you)])),
    ]))

  static let lines = Panel(
    name: "lines", title: "几条消息", follow: "盯着几条消息",
    body: .rows([.sentence("来了 **四条** 消息。"), .list(lineTitles.map { PanelListItem(title: $0) })]))

  static func records(now: Date) -> [String: SourceRecord] {
    let day: [SourcePoint] = (0..<24).map { hour in
      let value: Double = hour == 23 ? latest : 1.2 + Double(hour % 7) * 0.01
      return SourcePoint(at: Timestamp(now.addingTimeInterval(Double(hour - 23) * 3_600)), value: value)
    }
    let month: [SourcePoint] = (0..<30).map { index in
      let value: Double = 1.1 + Double(index) * 0.006
      return SourcePoint(at: Timestamp(now.addingTimeInterval(Double(index - 29) * 86_400)), value: value)
    }
    let candles: [SourceCandle] = (0..<20).map { index in
      let open = 3_800 + Double(index * 9)
      let close: Double = open + (index.isMultiple(of: 3) ? -12 : 14)
      return SourceCandle(
        at: Timestamp(now.addingTimeInterval(Double(index - 19) * 86_400)), open: open, high: open + 30, low: open - 25,
        close: close)
    }
    return ["trend": ["day": .points(day), "month": .points(month)], "index": ["kline": .candles(candles)]]
  }

  static let kinds = Panel(
    name: "kinds", title: "每一种行", follow: "盯着每一种行",
    body: .rows(
      [
        .sentence("组合今天 **+0.84%**。"),
        .cells([PanelCell(label: "持仓", value: "4"), PanelCell(label: "现金", value: "12%")]),
        .label("走势"),
        .line(
          PanelLineChart(
            value: .fixed(latest), change: .fixed(0.0112),
            ranges: [.day: SourceField("touch.trend.day"), .month: SourceField("touch.trend.month")]
              .compactMapValues { $0 }, style: PanelStyle(digits: 3))),
        .prominent(title: "红利低波回到 5 日均线上方", subtitle: "连续三天放量"),
        .bars([PanelBar(name: "银行", fraction: 0.8, value: "18%"), PanelBar(name: "煤炭", fraction: 0.4, value: "9%")]),
        .quotes([
          PanelQuote(name: "沪深300", code: "000300", price: .fixed(3912.4), change: .fixed(0.0062), digits: 2),
          PanelQuote(name: "纳指100", code: "513100", price: .fixed(1.926), change: .fixed(-0.0048), digits: 3),
        ]),
        .ruler(
          PanelRuler(label: "PE 分位", value: .fixed(12.6), share: .fixed(0.38), low: .fixed(8.9), high: .fixed(18.4))),
        .allocation(
          PanelAllocation(
            total: .fixed(31.2),
            slices: [
              PanelSlice(name: "红利低波", actual: .fixed(0.4), target: .fixed(0.35)),
              PanelSlice(name: "现金", actual: .fixed(0.6), target: .fixed(0.65)),
            ], style: PanelStyle(digits: 1, unit: "万"))),
        .heat([
          PanelHeatTile(code: "银行", weight: .fixed(18), change: .fixed(0.021)),
          PanelHeatTile(code: "地产", weight: .fixed(3), change: .fixed(-0.045)),
        ]),
        .zones(
          PanelZones(
            stops: [0, 0.03, 0.10, 0.20], rows: [PanelZoneRow(name: "纳指100", note: "513100", value: .fixed(0.064))],
            style: PanelStyle(format: .percent, digits: 1))),
      ] + candles))

  private static var candles: [PanelRow] {
    SourceField("touch.index.kline").map { [.candles(PanelCandles(series: $0))] } ?? []
  }
}
