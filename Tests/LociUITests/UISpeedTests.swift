import AppKit
import ImageIO
import LociModel
import SwiftUI
import Synchronization
import Testing
import UniformTypeIdentifiers

@testable import LociUI

@MainActor
struct UISpeedTests {
  private final class CountingCoverHost: LociModel.Host {
    let payload: Data
    let reads = Mutex(0)

    init(payload: Data) {
      self.payload = payload
    }

    func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
      if command is ReadCover, let reply = Optional<Data>.some(payload) as? C.Reply {
        reads.withLock { $0 += 1 }
        return reply
      }
      throw .offline
    }

    func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> {
      AsyncStream { $0.finish() }
    }

    func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .offline }
    func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload { throw .offline }
    func localFile(_ place: LocalPlace) async -> LocalFile? { nil }
    func modelSettingsAccess() async -> (any ModelSettingsAccess)? { nil }
  }

  private static func samplePNG(side: Int = 640) throws -> Data {
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
      CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(srgbRed: 0.92, green: 0.65, blue: 0.23, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    let cgImage = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, cgImage, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
  }

  private static func sampleHash(_ char: Character) throws -> ContentHash {
    try #require(ContentHash("sha256:" + String(repeating: char, count: 64)))
  }

  @Test func coverCacheReusesCoarseBucketsWithoutRedecodingAndInvalidatesOnHashChange() async throws {
    let png = try Self.samplePNG(side: 800)
    let host = CountingCoverHost(payload: png)
    let covers = Covers()
    let id = EntityID()
    let h1 = try Self.sampleHash("a")
    let h2 = try Self.sampleHash("b")

    let loaded = try #require(await covers.load(id, contentHash: h1, pixels: 480, from: host))
    #expect(loaded.wash != nil)
    #expect(host.reads.withLock { $0 } == 1)

    for size in [96, 112, 240, 384, 416, 512] {
      #expect(covers.cachedPicture(for: id, contentHash: h1, pixels: size) === loaded)
    }
    #expect(covers.bestPicture(for: id, contentHash: h1) === loaded)
    #expect(host.reads.withLock { $0 } == 1)

    _ = try #require(await covers.load(id, contentHash: h2, pixels: 480, from: host))
    #expect(host.reads.withLock { $0 } == 2)
  }

  @Test func readingTextPlanReusesUnchangedBlocksAndMatchesFullRenderBitForBit() throws {
    var sections: [String] = ["# Distributed Consensus at 120Hz"]
    var allTranslations: [String: String] = ["# Distributed Consensus at 120Hz": "# 120Hz 下的分布式共识"]
    for index in 1...80 {
      if index == 20 {
        sections.append("```go\nfunc tick(n int) int {\n  return n + 1\n}\n```")
      } else if index == 40 {
        sections.append("| Metric | Budget |\n|---|---|\n| Frame | 8.3ms |")
      } else if index == 60 {
        sections.append("$$\\sum_{i=1}^{n} x_i$$")
      } else {
        let english = "Paragraph \(index) measures **tail latency** under `load`."
        sections.append(english)
        allTranslations[english] = "第 \(index) 段测量高负载下的**长尾延迟**。"
      }
    }
    let markdown = sections.joined(separator: "\n\n")
    let plan = ReadingTextPlan()

    let firstPassages = ["# Distributed Consensus at 120Hz": "# 120Hz 下的分布式共识"]
    let first = plan.render(
      markdown: markdown, byline: nil, images: [:], serif: true, bodySize: ReadingStyle.bodySize,
      dark: true, translation: ShownTranslation(passages: firstPassages, mode: .both), cite: nil, diagrams: [:])
    let firstFragments = try #require(first.fragments)
    #expect(firstFragments.count == 81)

    var secondPassages = firstPassages
    let targetSource = "Paragraph 45 measures **tail latency** under `load`."
    secondPassages[targetSource] = allTranslations[targetSource]
    let start = ContinuousClock.now
    let second = plan.render(
      markdown: markdown, byline: nil, images: [:], serif: true, bodySize: ReadingStyle.bodySize,
      dark: true, translation: ShownTranslation(passages: secondPassages, mode: .both), cite: nil, diagrams: [:])
    let elapsed = ContinuousClock.now - start
    let secondFragments = try #require(second.fragments)

    let reusedCount = zip(firstFragments, secondFragments).filter { $0 === $1 }.count
    #expect(reusedCount == 80)
    #expect(elapsed < .milliseconds(25))

    for mode in SubtitleMode.allCases {
      for order in SubtitleStyle.BilingualOrder.allCases {
        let shown = ShownTranslation(passages: allTranslations, mode: mode, order: order)
        let incremental = plan.render(
          markdown: markdown, byline: nil, images: [:], serif: true, bodySize: ReadingStyle.bodySize,
          dark: false, translation: shown, cite: nil, diagrams: [:])
        let full = ReadingText(
          markdown: markdown, byline: nil, images: [:], serif: true, bodySize: ReadingStyle.bodySize,
          dark: false, translation: shown, cite: nil, diagrams: [:])
        #expect(incremental.plain == full.plain)
        #expect(incremental.map == full.map)
        #expect(incremental.codeBlocks == full.codeBlocks)
      }
    }
  }

  @Test func readerTextViewAppliesSurgicalRangeUpdateOnStreamingTranslation() throws {
    let paragraphs = (1...30).map { "Sentence \($0) stays in place while reading." }
    let markdown = (["# Streaming Reader"] + paragraphs).joined(separator: "\n\n")
    let plan = ReadingTextPlan()
    let initial = plan.render(
      markdown: markdown, byline: nil, images: [:], serif: true, bodySize: ReadingStyle.bodySize,
      dark: false, translation: nil, cite: nil, diagrams: [:])

    let textView = ReaderTextView()
    textView.setFrameSize(NSSize(width: 720, height: 600))
    _ = textView.applyText(initial, replacing: nil)
    #expect(textView.string == initial.plain)

    let updatedTranslation = ShownTranslation(
      passages: ["Sentence 15 stays in place while reading.": "第 15 句在阅读时保持原位。"],
      mode: .both)
    let updated = plan.render(
      markdown: markdown, byline: nil, images: [:], serif: true, bodySize: ReadingStyle.bodySize,
      dark: false, translation: updatedTranslation, cite: nil, diagrams: [:])

    let editedRange = try #require(textView.applyText(updated, replacing: initial))
    #expect(editedRange.location > 0)
    #expect(editedRange.length < initial.string.length / 10)
    #expect(textView.string == updated.plain)
  }

  @Test func itemPageCacheServesFrameOneDataAndInvalidatesWhenContentHashChanges() throws {
    let cache = ItemPageCache(capacity: 4)
    let id = EntityID()
    let h1 = try Self.sampleHash("1")
    let h2 = try Self.sampleHash("2")
    let v1 = try Item(id: id, kind: .article, title: "Initial", contentHash: h1)
    let page = ItemPage(item: v1, text: "Hello world")
    cache.rememberPage(page)
    let marker = NSImage(size: NSSize(width: 10, height: 10))
    cache.rememberImages(["images/a.png": marker], for: id)

    #expect(cache.page(for: id)?.text == "Hello world")
    #expect(cache.images(for: id)["images/a.png"] === marker)

    let renamed = try Item(id: id, kind: .article, title: "Renamed", contentHash: h1)
    cache.syncItems([renamed])
    #expect(cache.page(for: id)?.item.title == "Renamed")
    #expect(cache.images(for: id)["images/a.png"] === marker)

    let v2 = try Item(id: id, kind: .article, title: "Edited", contentHash: h2)
    cache.syncItems([v2])
    #expect(cache.page(for: id) == nil)
    #expect(cache.item(for: id)?.contentHash == h2)
  }
}

@MainActor
@Suite(.serialized, .onStage)
struct SelfHostedRelaySnapshots {
  @Test(arguments: Snapshot.Appearance.allCases)
  func remoteSettingsWithSelfHostedRelay(appearance: Snapshot.Appearance) async throws {
    let machines = try RemoteSnapshots.machines(studio: .connected(.direct), mini: .connected(.relay))
    _ = try await machines.setRelaySettings(
      SetRelaySettings(url: "wss://relay.kumi.im", registrationKey: .set("secret-relay-key")))
    try await RemoteSnapshots.shoot(
      "self-hosted-relay", machines, at: WindowState(place: .settings(.remote)),
      standIns: StandIns(pointerOnFirstPairedMac: true, relayExpanded: true), appearance: appearance)
  }

  @Test(arguments: Snapshot.Appearance.allCases)
  func relayConfigurationSheet(appearance: Snapshot.Appearance) async throws {
    let machines = try RemoteSnapshots.machines(alone: true)
    _ = try await machines.setRelaySettings(
      SetRelaySettings(url: "wss://relay.kumi.im", registrationKey: .set("secret-relay-key")))
    try await RemoteSnapshots.shoot(
      "relay-sheet", machines, at: WindowState(place: .settings(.remote)),
      sheet: .relay(returnToAdd: false), appearance: appearance)
  }
}
