import Foundation
import LociModel

/// The gallery's made-up library, as in the design: a sandbox radar, holdings, a day's to-dos, four projects
/// and a morning's talk.
struct Samples {
  let invest = Project(id: EntityID(), name: "投资", summary: "红利低波回到 5 日均线上方", createdAt: today(9, 0, daysAgo: 40))
  let job = Project(
    id: EntityID(), name: "求职", summary: "E2B 想约周四下午聊", icon: "briefcase", createdAt: today(9, 0, daysAgo: 30))
  let learning = Project(
    id: EntityID(), name: "沙箱学习", summary: "读到 Firecracker 快照", icon: "cube", createdAt: today(9, 0, daysAgo: 20))
  let tokyo = Project(
    id: EntityID(), name: "东京", summary: "12 月 18 日出发", icon: "airplane", createdAt: today(9, 0, daysAgo: 10))

  /// Pages only the gallery opens, so the chart rows lower down the invest page can be photographed too.
  let trends = Project(id: EntityID(), name: "走势", icon: "chart.xyaxis.line", createdAt: today(9, 0, daysAgo: 5))
  let desk = Project(id: EntityID(), name: "手边", icon: "checklist", createdAt: today(9, 0, daysAgo: 5))
  let board = Project(id: EntityID(), name: "盘面", icon: "square.grid.2x2", createdAt: today(9, 0, daysAgo: 5))

  /// The library the phone reads and listens to.
  let shelf = try? SampleShelf()

  var projects: [Project] { [invest, job, learning, tokyo] }

  var bar: ProjectBar { ProjectBar(projects: projects, unseen: [job.id]) }

  func deck(of home: Home) -> [NextUp] {
    let cards = [
      card(.project(learning.id), "E2B 发了 Firecracker 快照的复盘，和你周二问的冷启动是同一件事。", at: today(8, 40)),
      card(.project(job.id), "E2B 回信想约周四下午聊，周五 18:00 前要回。", at: today(9, 15)),
      card(.project(invest.id), "红利低波连续三天跑赢沪深300，差距到了 2.1%。", at: today(10, 2)),
    ]
    return home == .chat ? cards.reversed() : cards.filter { $0.home == home }
  }

  private func card(_ home: Home, _ what: String, at: Timestamp) -> NextUp {
    NextUp(id: EntityID(), home: home, key: what, kind: .ask(question: what), what: what, shownAt: at)
  }

  func conversation(_ ref: ConversationRef) -> Conversation {
    switch ref {
    case .project: Conversation(ref: ref, entries: projectTalk, turn: nil)
    default: Conversation(ref: ref, entries: mainTalk, turn: liveTurn)
    }
  }

  private var mainTalk: [Conversation.Entry] {
    [
      told("早。CubeSandbox 合了 **#2351**，节点机型目录有了，你上周卡住的调度可以接着往下看。", at: today(9, 12)),
      told(
        "microsandbox 两天连发两版，我放进沙箱雷达了。\n\nhttps://github.com/zerocore-ai/microsandbox/releases",
        at: today(9, 13)),
      asked(
        "> #2394 fix(vmm): 修复客户机重置后 shim 挂起\n\n这个和我们碰到的挂起是一回事吗？", at: today(9, 20)),
      reply(
        "是同一类。重置时 vmm 先收回了 vsock，shim 还在等心跳，就一直挂着。\n\n| 哪次 | 触发 | 挂在哪 |\n|---|---|---|\n| 你那次 | **快照恢复** | 连旧 CID |\n| 这次 | **客户机重置** | 等心跳 |\n\n> 路径不同，症状一样：shim 等一个永远不会回来的 vsock。\n\n```rust\nfn restore(vm: &Vm) -> Result<()> {\n    vm.vsock.reset(vm.cid)?; // 先换新的 CID\n    Ok(())\n}\n```",
        at: today(9, 20)),
    ]
  }

  private var liveTurn: LiveTurn {
    LiveTurn(
      startedAt: today(9, 24),
      messages: [
        Message(id: EntityID(), at: today(9, 24), body: .prompt(Prompt(text: "那快照恢复那条路径要怎么修？", purpose: .chat))),
        Message(
          id: EntityID(), at: today(9, 24),
          body: .reply("先看恢复时 vsock 的顺序。快照里记的是旧的 CID，恢复后 shim 拿着旧的去连，")),
      ])
  }

  private var projectTalk: [Conversation.Entry] {
    [
      asked("红利低波这三天为什么跑赢？", at: today(10, 5)),
      reply("主要是银行和煤炭在涨，红利低波里这两类占了四成多；沪深300 里科技权重大，这三天在回调。", at: today(10, 5)),
    ]
  }

  private func told(_ text: String, at: Timestamp) -> Conversation.Entry {
    .message(Message(id: EntityID(), at: at, body: .told(text)))
  }

  private func reply(_ text: String, at: Timestamp) -> Conversation.Entry {
    .message(Message(id: EntityID(), at: at, body: .reply(text)))
  }

  private func asked(_ text: String, at: Timestamp) -> Conversation.Entry {
    .message(Message(id: EntityID(), at: at, body: .prompt(Prompt(text: text, purpose: .chat))))
  }

  func preview(of url: URL) -> LinkPreview {
    LinkPreview(url: url, title: "microsandbox v0.8.2", site: "GitHub", summary: nil, image: nil)
  }
}
