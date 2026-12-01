import AVFoundation
import Foundation
import LociModel

@testable import LociHost

/// The library the phone opens: an article long enough to scroll, with a code block; a book; and a podcast
/// whose sound is a real tone, long enough to be read through the relay in several pieces.
enum HarnessLibrary {
  static let article = "沙箱的冷启动"
  static let podcast = "沙箱是 agent 的新操作系统"
  static let book = "吶喊"

  static func plant(on mac: HarnessMac) async throws {
    let host = mac.local
    _ = try await host.run(AddTextItem(fileName: "cold-start.md", text: articleText, title: article))
    _ = try await host.run(
      ImportBook(
        upload: try await BookScenarioTests.upload(BookScenarioTests.epub(), named: "x.epub", to: host, in: mac.place)))
    let sound = mac.place.root.appending(path: ".outside/podcast/\(podcast).m4a")
    try FileManager.default.createDirectory(at: sound.deletingLastPathComponent(), withIntermediateDirectories: true)
    try writeTone(seconds: 90, to: sound)
    _ = try await host.run(ImportMediaFile(upload: try await host.upload(LocalFile(sound)), mode: .copy))
  }

  static let articleText: String = {
    let paragraphs = (1...24).map { number in
      "第 \(number) 段。冷启动慢在三处：拉镜像、建网络、起进程。快照把三件事并成一次内存恢复，代价是快照本身要存、要传、要保持新鲜。"
    }
    return "# \(article)\n\n" + paragraphs.prefix(12).joined(separator: "\n\n")
      + "\n\n```swift\nlet snapshot = try await vm.snapshot()\nlet clone = try await Sandbox.restore(snapshot)\n```\n\n"
      + paragraphs.dropFirst(12).joined(separator: "\n\n")
  }()

  /// A 440 Hz tone, AAC in an m4a file at `file`, as podcasts come.
  static func writeTone(seconds: Int, to file: URL) throws {
    let rate = 44_100.0
    guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
      let buffer = AVAudioPCMBuffer(
        pcmFormat: format, frameCapacity: AVAudioFrameCount(rate) * AVAudioFrameCount(seconds)),
      let samples = buffer.floatChannelData?[0]
    else { throw HarnessFailure("no audio buffer") }
    buffer.frameLength = buffer.frameCapacity
    for index in 0..<Int(buffer.frameLength) {
      samples[index] = Float(sin(Double(index) * 2 * .pi * 440 / rate) * 0.25)
    }
    let output = try AVAudioFile(
      forWriting: file,
      settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1])
    try output.write(from: buffer)
  }
}

extension HarnessCommand {
  /// The library as the Mac has it, and what was done with one item: its highlights, and where it was read or
  /// listened to. Items are named by `title`.
  static let library: [HarnessCommand] = [
    replying("library") { mac, _ in try await mac.local.run(ListItems()) },
    replying("notes") { mac, args in
      try await mac.now(NotesOn(content: .item(try mac.item(titled: args.text("title")))))
    },
    replying("reading-state") { mac, args in
      try await mac.local.run(ReadReadingState(content: .item(try mac.item(titled: args.text("title")))))
    },
  ]
}

extension HarnessMac {
  nonisolated func item(titled title: String) async throws -> EntityID {
    guard let item = try await local.run(ListItems()).first(where: { $0.title == title }) else {
      throw HarnessFailure("no item titled \(title)")
    }
    return item.id
  }
}
