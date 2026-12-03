import Foundation
import LociMobileUI
import LociModel
import SwiftUI

/// A conversation with what the chat sets on its own: a document fenced with four backticks around a diagram drawn
/// in characters, and bold words after it.
enum SampleChat {
  static let scenes: Set<String> = ["chat-document", "chat-float"]

  @MainActor
  static func screen(_ scene: String, samples: Samples, mac: Machine) -> some View {
    let host = ChatHost(base: SampleHost(samples: samples))
    let root = MobileRoot(host: host, mac: mac, link: .connected(.direct), tab: .chat)
    return Group {
      if scene == "chat-float" { root.floating(atStart: document) } else { root }
    }
  }

  static let document = """
    # unkernel 怎么跑起来

    ```text
    ┌─────────────── Node 进程 / 浏览器页面 ───────────────┐
    │  JS SDK (createKernel / exec / snapshot)             │
    │  ┌──────────────── unkernel.wasm ─────────────────┐  │
    │  │ Linux 7.x 内核：调度、内存、ext4、TCP/IP        │  │
    │  │  ┌──────── kwemu (Zig 写的 aarch64 CPU) ────┐  │  │
    │  │  │ bash、apk、python3……  ← 用户程序，模拟执行 │  │  │
    │  │  └──────────────────────────────────────────┘  │  │
    │  └────────────────────────────────────────────────┘  │
    └──────────────────────────────────────────────────────┘
    ```

    内核本身编译成 Wasm，**原生速度**跑在宿主里；只有内核之上的用户程序交给 kwemu 模拟。

    | 层 | 怎么跑 | 快慢 |
    |---|---|---|
    | 内核 | Wasm 原生 | 快 |
    | 用户程序 | 模拟 + JIT | 慢一档 |

    来源：https://docs.unkernel.dev/raw/index.md
    """

  static var conversation: Conversation {
    Conversation(
      ref: .main,
      entries: [
        said(Prompt(text: "为什么日落后的云是粉色的？", purpose: .chat), at: 21, 40),
        said(.reply("日落后太阳在地平线下，光要斜穿很厚的大气，蓝光散射掉了，剩下的红橙光从下面照亮云底，看起来就是粉的。"), at: 21, 41),
        said(Prompt(text: "unkernel 是怎么做到在浏览器里跑 Linux 的？", purpose: .chat), at: 22, 5),
        said(
          .reply(
            "先看结构：\n\n````loci-doc\n\(document)\n````\n\n关键在于分工：**内核原生跑，只有用户程序是模拟的。**"),
          at: 22, 6),
      ], turn: nil)
  }

  private static func said(_ prompt: Prompt, at hour: Int, _ minute: Int) -> Conversation.Entry {
    said(.prompt(prompt), at: hour, minute)
  }

  private static func said(_ body: Message.Body, at hour: Int, _ minute: Int) -> Conversation.Entry {
    .message(Message(id: EntityID(), at: today(hour, minute), body: body))
  }
}

/// The gallery's host, with `SampleChat`'s conversation as the main one.
private struct ChatHost: LociModel.Host {
  let base: SampleHost

  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
    try await base.run(command)
  }

  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> {
    if let watch = subscription as? OneConversation, watch.conversation == .main,
      let value = SampleChat.conversation as? S.Value
    {
      return AsyncStream { $0.yield(.value(value)) }
    }
    return base.subscribe(subscription)
  }

  func upload(_ file: LocalFile) async throws(HostError) -> Upload { try await base.upload(file) }
  func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload {
    try await base.upload(bytes, named: name)
  }

  func localFile(_ place: LocalPlace) async -> LocalFile? { nil }
}
