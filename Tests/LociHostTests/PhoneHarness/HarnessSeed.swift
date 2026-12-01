import Foundation
import LociModel

@testable import LociHost

/// What the Mac has before the phone first opens it, in groups by what the phone shows. Each group is a
/// function of the host, so a test of one page only needs its own group to be right.
enum HarnessSeed {
  static let companion = "阿岩"

  static func plant(on mac: HarnessMac) async throws {
    let host = mac.local
    _ = try await host.run(RenameCompanion(companion))
    try await homePanels(on: host)
    try await nextUps(on: host, now: mac.world.now)
    try await HarnessLibrary.plant(on: mac)
  }

  /// The companion's answers: quick unless the question asks it to take its time, then a sentence a second.
  static let agent = FakeAgent { prompt in
    if let touch = TouchSeed.reply(to: prompt) { return touch }
    if prompt.contains("慢慢说") {
      return .paced(["第一句，先说结论。", "第二句，讲原因。", "第三句，说取舍。", "第四句，收尾。"], every: .seconds(1))
    }
    return .reply("好的，我记下了。")
  }

  static let today = Panel(
    name: "today", title: "今天", follow: "盯着今天要做的事",
    body: .rows([
      .sentence("今天还有 **三件事**。"),
      .items(
        PanelItems(
          id: "today", adds: true, checks: true,
          items: [
            PanelItem(id: "1", text: "读完 E2B 的快照复盘", by: .you),
            PanelItem(id: "2", text: "给 CubeSandbox 提 vsock 的 issue", by: .you),
            PanelItem(id: "3", text: "看一眼 Firecracker 的新版说明", by: .loci, proposed: true, why: "和冷启动有关"),
            PanelItem(id: "4", text: "周五 18:00 前回 E2B", by: .you, pinned: true),
            PanelItem(id: "5", text: "整理上周的笔记", by: .you, done: true),
          ])),
    ]))

  static let radar = Panel(
    name: "sandbox-radar", title: "沙箱雷达", sources: ["github.com"], follow: "盯着 CubeSandbox 的新版本",
    body: .rows([
      .sentence("**v0.8.0** 发布。"),
      .cells([PanelCell(label: "最新版本", value: "v0.8.0"), PanelCell(label: "新 issue", value: "3")]),
      .label("最近合并"),
      .list([
        PanelListItem(title: "#2394 修复客户机重置后 shim 挂起", at: "周三"),
        PanelListItem(title: "#2391 按节点池限制并发快照", at: "周二"),
        PanelListItem(title: "#2388 运维标签的取值说明", at: "周一"),
        PanelListItem(title: "#2385 去掉旧的快照格式", at: "周日"),
      ]),
    ]))

  static let tracks = Panel(
    name: "tracks", title: "沙箱赛道", follow: "盯着沙箱赛道",
    body: .pages([
      PanelPage(name: "microsandbox", rows: [.sentence("**v0.8.2** 两天连发两版。")]),
      PanelPage(name: "E2B", rows: [.sentence("公开了 **冷启动** 复盘。")]),
    ]))

  static func homePanels(on host: LocalHost) async throws {
    for panel in [today, radar, tracks] {
      _ = try await host.run(SavePanel(panel, in: .chat))
    }
  }

  static func nextUps(on host: LocalHost, now: Timestamp) async throws {
    let soon = Timestamp(millisecondsSince1970: now.millisecondsSince1970 + 22 * 3_600_000)
    _ = try await host.run(AddNextUp("E2B 回信了", asking: "要不要今天回 E2B？", key: "e2b", deadline: soon))
    _ = try await host.run(AddNextUp("CubeSandbox 发了 v0.8.0", asking: "要看看升级说明吗？", key: "cube"))
    _ = try await host.run(AddNextUp("Firecracker 有新版", asking: "要我读一遍再讲给你听吗？", key: "firecracker"))
  }
}
