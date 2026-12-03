import Foundation
import LociModel

extension Samples {
  func column(of home: Home) -> PanelColumn {
    switch home {
    case .chat:
      PanelColumn(
        slots: [.panel(radar), .pinned(invest.id, holdings), .panel(todayPanel), .reading(reading)],
        readings: PanelReadings([SourceKey(.project(invest.id), "hold"): holdingsSnapshot]))
    case .project(let id) where id == invest.id:
      PanelColumn(
        slots: [
          .panel(holdings), .panel(trend), .panel(allocation), .panel(sectors), .panel(candles), .panel(premium),
          .panel(watch),
        ],
        readings: PanelReadings([SourceKey(home, "hold"): holdingsSnapshot]))
    case .project(let id) where id == trends.id:
      PanelColumn(
        slots: [.panel(trend), .panel(allocation)], readings: PanelReadings([SourceKey(home, "hold"): holdingsSnapshot])
      )
    case .project(let id) where id == board.id:
      PanelColumn(
        slots: [.panel(premium), .panel(sectors), .panel(candles)],
        readings: PanelReadings([SourceKey(home, "hold"): holdingsSnapshot]))
    case .project(let id) where id == desk.id:
      PanelColumn(slots: [.panel(todayPanel), .reading(reading), .panel(watch)])
    case .project(let id) where id == tokyo.id:
      PanelColumn(slots: [.panel(trip)])
    case .project:
      PanelColumn(slots: [])
    }
  }

  private var radar: Panel {
    Panel(
      name: "sandbox-radar", title: "沙箱雷达", sources: ["github.com", "x.com", "news.ycombinator.com"], follow: "",
      body: .pages([
        PanelPage(
          name: "CubeSandbox",
          rows: [
            .sentence("**#2351** 已合并，新增节点机型目录与运维标签。"),
            .cells([
              PanelCell(label: "最新版本", value: "v0.8.0", note: "17 天前"),
              PanelCell(label: "24h 合并 / 新 issue", value: "7 / 1"),
            ]),
            .label("最近合并"),
            .list([
              PanelListItem(title: "#2394 fix(vmm): 修复客户机重置后 shim 挂起", at: "周三"),
              PanelListItem(title: "#2391 feat: 按节点池限制并发快照", at: "周二"),
              PanelListItem(title: "#2388 docs: 运维标签的取值说明", at: "周一"),
            ]),
          ]),
        PanelPage(
          name: "沙箱赛道",
          rows: [
            .sentence("**microsandbox v0.8.2** 发布，两天连发两版。"),
            .list([
              PanelListItem(title: "microsandbox 发布 v0.8.2", subtitle: "前一天刚发 v0.8.1；HN 上 Brickie 26 分", at: "周二"),
              PanelListItem(title: "E2B 公开 Firecracker 快照的冷启动复盘", subtitle: "@e2b_dev · 4.1 万浏览", at: "周一"),
              PanelListItem(title: "Show HN: 用 WASI 做的 50ms 沙箱", subtitle: "312 分 · 148 评论", at: "周日"),
            ]),
          ]),
      ]))
  }

  private var holdings: Panel {
    let quotes = [
      ("沪深300", "000300", 3912.40, 0.0062, 3), ("红利低波", "512890", 1.284, 0.0112, 8),
      ("纳指100", "513100", 1.926, -0.0048, 5), ("黄金", "518880", 6.412, 0.0021, 12),
    ]
    return Panel(
      name: "holdings", title: "持仓", sources: ["eastmoney.com", "xueqiu.com"], follow: "",
      body: .rows([
        .sentence("**红利低波**回到 5 日均线上方，组合今天 **+0.84%**。"),
        .quotes(
          quotes.map { name, code, price, change, seed in
            PanelQuote(
              name: name, code: code, price: .fixed(price), change: .fixed(change), spark: field("hold.q\(seed).day"),
              digits: price > 100 ? 2 : 3)
          }),
        .ruler(
          PanelRuler(
            label: "沪深300 PE 分位", value: .fixed(12.6), share: .fixed(0.38), low: .fixed(8.9), high: .fixed(18.4))),
      ]))
  }

  private var holdingsSnapshot: SourceSnapshot {
    var records: [String: SourceRecord] = [:]
    for (seed, drift) in [(3, 0.12), (8, 0.15), (5, -0.08), (12, 0.03)] {
      records["q\(seed)"] = [
        "day": .points(Walk.points(seed: UInt64(seed), count: 28, from: 100, drift: drift, swing: 0.8, step: 900))
      ]
    }
    records["hs300"] = ["kline": .candles(Walk.candles(seed: 21, count: 40, from: 3800))]
    return SourceSnapshot(fetched: today(14, 30), records: records)
  }

  private var todayPanel: Panel {
    Panel(
      name: "today", title: "今天", follow: "",
      body: .rows([
        .items(
          PanelItems(
            id: "today", adds: true, checks: true,
            items: [
              PanelItem(id: "1", text: "读完 E2B 的快照复盘", by: .loci, why: "和你的冷启动问题是一件事"),
              PanelItem(id: "2", text: "给 CubeSandbox 提 vsock 的 issue", by: .you, done: true),
              PanelItem(id: "3", text: "周五 18:00 前回 E2B", by: .you),
            ]))
      ]))
  }

  private var reading: [ReadingNow] {
    let paper = try? Item(
      id: EntityID(), kind: .paper, title: "Firecracker: Lightweight Virtualization for Serverless Applications")
    let episode = try? Item(id: EntityID(), kind: .audio(duration: nil), title: "Latent Space · E112 沙箱是 agent 的新操作系统")
    return [
      paper.map { ReadingNow(item: $0, progress: 0.58, minutesLeft: 21) },
      episode.map { ReadingNow(item: $0, progress: 0.64, minutesLeft: 18) },
    ].compactMap { $0 }
  }

  /// The panels of the investing project the gallery opens out: its holdings, and its trend under them.
  var openedPanels: Set<String> { [holdings.name, trend.name] }

  private var trend: Panel {
    Panel(
      name: "trend", title: "红利低波", follow: "",
      body: .rows([
        .line(
          PanelLineChart(
            value: .fixed(1.284), change: .fixed(0.0112),
            ranges: [
              .day: SourceField("hold.trend.day"), .month: SourceField("hold.trend.month"),
              .year: SourceField("hold.trend.year"),
            ]
            .compactMapValues { $0 },
            style: PanelStyle(digits: 3)))
      ]))
  }

  private var allocation: Panel {
    Panel(
      name: "allocation", title: "配置", follow: "",
      body: .rows([
        .allocation(
          PanelAllocation(
            total: .fixed(31.2),
            slices: [
              PanelSlice(name: "红利低波", actual: .fixed(0.34), target: .fixed(0.30)),
              PanelSlice(name: "沪深300", actual: .fixed(0.24), target: .fixed(0.25)),
              PanelSlice(name: "纳指100", actual: .fixed(0.18), target: .fixed(0.20)),
              PanelSlice(name: "黄金", actual: .fixed(0.12), target: .fixed(0.10)),
              PanelSlice(name: "现金", actual: .fixed(0.12), target: .fixed(0.15)),
            ], style: PanelStyle(digits: 1, unit: "万")))
      ]))
  }

  private var sectors: Panel {
    let tiles = [
      ("银行", 18.0, 0.021), ("煤炭", 9.0, 0.034), ("电力", 8.0, 0.008), ("医药", 7.0, -0.012),
      ("半导体", 11.0, -0.026), ("消费", 6.0, 0.002), ("军工", 4.0, 0.041), ("地产", 3.0, -0.045),
    ]
    return Panel(
      name: "sectors", title: "行业", follow: "",
      body: .rows([.heat(tiles.map { PanelHeatTile(code: $0.0, weight: .fixed($0.1), change: .fixed($0.2)) })]))
  }

  private var candles: Panel {
    Panel(
      name: "kline", title: "沪深300 日线", follow: "",
      body: .rows(
        SourceField("hold.hs300.kline").map {
          [
            .candles(
              PanelCandles(
                series: $0,
                lines: [
                  PanelPriceLine(name: "止盈", price: .fixed(4150), kind: .take),
                  PanelPriceLine(name: "止损", price: .fixed(3620), kind: .stop),
                ]))
          ]
        } ?? []))
  }

  private var premium: Panel {
    Panel(
      name: "premium", title: "溢价", follow: "",
      body: .rows([
        .zones(
          PanelZones(
            stops: [0, 0.03, 0.10, 0.20],
            rows: [
              PanelZoneRow(name: "纳指100", note: "513100", value: .fixed(0.064)),
              PanelZoneRow(name: "标普500", note: "513500", value: .fixed(0.021)),
            ], style: PanelStyle(format: .percent, digits: 1)))
      ]))
  }

  private var watch: Panel {
    Panel(
      name: "watch", title: "留意", sources: ["xueqiu.com"], follow: "",
      body: .rows([
        .list([
          PanelListItem(title: "国常会：研究进一步稳市举措", subtitle: "新华社", at: "11:32"),
          PanelListItem(title: "红利低波 ETF 连续 5 日净流入", subtitle: "东方财富", at: "10:05"),
          PanelListItem(title: "美联储褐皮书：多地就业放缓", subtitle: "路透", at: "03:00"),
        ])
      ]))
  }

  private var trip: Panel {
    Panel(
      name: "trip", title: "出发", follow: "",
      body: .rows([
        .prominent(title: "还有 18 天", subtitle: "12 月 18 日 · 浦东 T2 → 羽田"),
        .label("预算"),
        .bars([
          PanelBar(name: "住宿", fraction: 0.82, value: "¥6,400"), PanelBar(name: "交通", fraction: 0.45, value: "¥3,500"),
          PanelBar(name: "吃", fraction: 0.30, value: "¥2,300"),
        ]),
      ]))
  }

  func history(_ field: SourceField, range: PanelRange?) -> SourceHistory? {
    guard field.record == "trend" else { return nil }
    let (count, step): (Int, TimeInterval) =
      switch range {
      case .month: (31, 86_400)
      case .year: (52, 7 * 86_400)
      default: (48, 300)
      }
    let points = Walk.points(seed: 8, count: count, from: 1.25, drift: 0.0008, swing: 0.006, step: step)
    return .points(points)
  }
}
