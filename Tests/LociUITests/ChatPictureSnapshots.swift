import AppKit
import Foundation
import LociModel
import SwiftUI
import Testing

@testable import LociUI

/// Pictures for conversations in the tests: each sent picture stands for one of the covers drawn for them.
enum SampleChatPictures {
  static let pictures: [String: ChatPicture] = [
    "pingora": picture(1, 960, 540), "kube": picture(2, 960, 540), "etcd": picture(3, 960, 540),
    "uring": picture(4, 960, 540), "ebpf": picture(5, 960, 540),
    "firecracker-microvm-firecracker": picture(6, 600, 300),
  ]

  static func picture(_ seed: UInt64, _ width: Int, _ height: Int) -> ChatPicture {
    var entropy = Sample.Seeded(state: seed)
    let id = EntityID(at: Date(timeIntervalSince1970: 1_764_700_000 + Double(seed)), entropy: &entropy)
    return ChatPicture(id: id, fileExtension: "jpg", width: width, height: height)
  }

  /// The cover a sent picture stands for, by its name beside the conversation.
  static func cover(named name: String) -> String {
    pictures.first { $0.value.name == name }?.key ?? name
  }

  static func of(_ covers: String...) -> [ChatPicture] {
    covers.compactMap { pictures[$0] }
  }

  static func trayPicture(_ cover: String) -> PictureTray.Picture? {
    SampleLibrary.picture(cover).flatMap(NSImage.init(data:)).map {
      PictureTray.Picture(source: .bytes(Data()), preview: $0)
    }
  }

  static func conversation(turn: Bool = false) -> Conversation {
    var entropy = Sample.Seeded(state: 9)
    func message(_ second: Double, _ body: Message.Body) -> Message {
      let date = Date(timeIntervalSince1970: 1_764_700_000 + second)
      return Message(
        id: EntityID(at: date, entropy: &entropy),
        at: Timestamp(millisecondsSince1970: Int64(date.timeIntervalSince1970 * 1000)),
        body: body)
    }
    let first = message(0, .prompt(Prompt(text: "这张图里的连接池是怎么复用的？", purpose: .chat, pictures: of("pingora"))))
    let answer = message(
      4, .reply("左边每个 worker 各开各的连接，右边所有线程共用一只池子：同样的流量只要三分之一左右的连接。"))
    let pair = message(
      60, .prompt(Prompt(text: "", purpose: .chat, pictures: of("ebpf", "firecracker-microvm-firecracker"))))
    let pairAnswer = message(64, .reply("一张是 eBPF 挂在内核里的位置，一张是 Firecracker 的 microVM 边界，两者隔离的层次不同。"))
    let deck = message(
      120, .prompt(Prompt(text: "这是我整理的调度流程，哪里不对？", purpose: .chat, pictures: of("kube", "etcd", "uring"))))
    let deckAnswer = message(
      126,
      .reply("大体对。Filter 之后直接画到了 Bind，中间少了 Score：过滤剩下的节点要先打分，挑最高的那台。抢占只在 Filter 一台都不剩时才触发。"))
    let said = [first, answer, pair, pairAnswer] + (turn ? [] : [deck, deckAnswer])
    let entries = said.map(Conversation.Entry.message)
    let live = turn ? LiveTurn(startedAt: deck.at, messages: [deck]) : nil
    return Conversation(ref: .main, entries: entries, turn: live)
  }
}

@MainActor
@Suite(.onStage)
struct ChatPictureSnapshots {
  private static func view(
    _ conversation: Conversation, tray: PictureTray? = nil, scale: TalkScale = .main, opened: PictureShow? = nil
  ) throws -> some View {
    ConversationView(
      conversation: conversation, draft: .constant(nil), revealPassage: { _ in },
      send: { (_: OutgoingMessage) async throws(HostError) -> Done in Done() }, stop: {}, scale: scale,
      attach: scale == .main ? {} : nil
    )
    .environment(\.pictureTray, tray)
    .showingPictures(opened: opened)
    .lociHost(FakeHost(try Sample(problems: false)))
  }

  private static func tray(_ covers: String...) -> PictureTray {
    let tray = PictureTray()
    covers.compactMap(SampleChatPictures.trayPicture).forEach(tray.add)
    return tray
  }

  /// PI-S1, PI-S3: one picture as it is, two side by side, more in a fanned stack; pictures waiting in the composer.
  @Test(arguments: Snapshot.Appearance.allCases)
  func chatPictures(appearance: Snapshot.Appearance) async throws {
    let tray = Self.tray("tokenizer", "attention", "latent")
    let view = try Self.view(SampleChatPictures.conversation(), tray: tray)
    let file = try await Snapshot.render(
      view, named: "chat-pictures", size: CGSize(width: 760, height: 1200), appearance: appearance)
    #expect(try Data(contentsOf: file).count > 10_000)
  }

  /// PI-S2: a drag holding pictures lights the composer and fades the conversation back.
  @Test(arguments: Snapshot.Appearance.allCases)
  func chatPictureDrop(appearance: Snapshot.Appearance) async throws {
    let tray = PictureTray()
    tray.dragging = true
    let view = try Self.view(SampleChatPictures.conversation(turn: true), tray: tray)
    let file = try await Snapshot.render(
      view, named: "chat-picture-drop", size: CGSize(width: 760, height: 900), appearance: appearance)
    #expect(try Data(contentsOf: file).count > 10_000)
  }

  /// PI-S5: a picture opened over the window, with the others of its message in a row at the foot.
  @Test(arguments: Snapshot.Appearance.allCases)
  func pictureViewer(appearance: Snapshot.Appearance) async throws {
    let show = PictureShow(pictures: SampleChatPictures.of("kube", "etcd", "uring"), conversation: .main, at: 1)
    let view = try Self.view(SampleChatPictures.conversation(), opened: show)
    let file = try await Snapshot.render(
      view, named: "picture-viewer", size: CGSize(width: 1100, height: 760), appearance: appearance)
    #expect(try Data(contentsOf: file).count > 10_000)
  }

  /// PI-S1, PI-S3: beside something read, the pictures are smaller and a pasted one waits in the narrower composer.
  @Test(arguments: Snapshot.Appearance.allCases)
  func companionPictures(appearance: Snapshot.Appearance) async throws {
    let view = try Self.view(SampleChatPictures.conversation(), tray: Self.tray("pingora"), scale: .companion)
    let file = try await Snapshot.render(
      view, named: "companion-pictures", size: CGSize(width: 384, height: 1000), appearance: appearance)
    #expect(try Data(contentsOf: file).count > 10_000)
  }
}
