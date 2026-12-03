import AVFoundation
import Foundation
import LociModel
import Synchronization
import Testing

@testable import LociReaderKit

/// R-S6: media downloaded on another Mac plays by reading ranges of it from that Mac's host.
@MainActor
struct RangedMediaTests {
  /// Two seconds of silence as a WAV file: 16-bit mono at 8 kHz.
  static let twoSeconds = silence(seconds: 2)

  static func silence(seconds: Int) -> Data {
    let rate: UInt32 = 8_000
    let samples = Data(count: Int(rate) * 2 * seconds)
    var header = Data()
    func append(_ text: String) { header.append(contentsOf: Array(text.utf8)) }
    func append<T: FixedWidthInteger>(_ value: T) {
      withUnsafeBytes(of: value.littleEndian) { header.append(contentsOf: $0) }
    }
    append("RIFF")
    append(UInt32(36 + samples.count))
    append("WAVEfmt ")
    append(UInt32(16))
    append(UInt16(1))
    append(UInt16(1))
    append(rate)
    append(rate * 2)
    append(UInt16(2))
    append(UInt16(16))
    append("data")
    append(UInt32(samples.count))
    return header + samples
  }

  @Test func aDownloadIsReadInChunksUpToWhereItEnds() {
    let chunk = Int64(RangedMedia.chunk)
    let ranges = RangedMedia.chunks(from: 100, to: 100 + chunk + 10)

    #expect(ranges.map(\.offset) == [100, 100 + chunk])
    #expect(ranges.map(\.length) == [RangedMedia.chunk, 10])
  }

  @Test func aRequestIsAnsweredFromTheChunksItFallsIn() {
    let chunk = Int64(RangedMedia.chunk)

    #expect(MediaChunks.covering(from: 100, to: 100 + chunk + 10, size: RangedMedia.chunk) == 0...1)
    #expect(MediaChunks.covering(from: chunk, to: chunk + 1, size: RangedMedia.chunk) == 1...1)
    #expect(MediaChunks.covering(from: 0, to: 2, size: RangedMedia.chunk) == 0...0)
    #expect(MediaChunks.covering(from: 5, to: 5, size: RangedMedia.chunk) == nil)
  }

  @Test func mediaOnAnotherMacPlaysThroughItsHost() async throws {
    let host = BytesHost(bytes: Self.twoSeconds)
    let source = await PlayerSource.of(.downloaded, item: EntityID(), on: host)
    guard case .ranges(let media) = source else {
      Issue.record("expected ranges, got \(String(describing: source))")
      return
    }

    let duration = try await media.asset().load(.duration)

    #expect(abs(duration.seconds - 2) < 0.01)
    #expect(host.reads.withLock { $0 } > 0)
  }
}

extension RangedMediaTests {
  /// R-S6, IP-S50: through a relay every read costs a round trip whatever its size, so an episode starts within
  /// about one of them: the first chunk is read as soon as the player is made, the next ones at the same time.
  @Test(.timeLimit(.minutes(1))) func anEpisodeStartsWithinAboutOneRoundTripOfTheRelay() async throws {
    let host = BytesHost(bytes: try Self.tone(seconds: 90), delay: .seconds(2), fileExtension: "m4a")
    let (player, media) = try await Self.player(for: host)

    player.play()
    var played = 0.0
    for _ in 0..<16 where played < 1 {
      try await Task.sleep(for: .milliseconds(250))
      played = player.currentTime().seconds
    }

    #expect(played >= 1, "played \(played) s in 4 s; read \(host.ranges.withLock { $0 })")
    withExtendedLifetime(media) {}
  }

  /// IP-S50: the host is asked for whole chunks, each once, however the player cuts up what it asks for.
  @Test(.timeLimit(.minutes(1))) func eachChunkIsReadFromTheHostOnce() async throws {
    let bytes = try Self.tone(seconds: 600)
    let host = BytesHost(bytes: bytes, delay: .milliseconds(100), fileExtension: "m4a")
    let (player, media) = try await Self.player(for: host)

    player.play()
    var played = 0.0
    for _ in 0..<40 where played < 2 {
      try await Task.sleep(for: .milliseconds(250))
      played = player.currentTime().seconds
    }

    let reads = host.ranges.withLock { $0 }
    withExtendedLifetime(media) {}
    #expect(played >= 2)
    #expect(Set(reads.map(\.offset)).count == reads.count, "read again: \(reads)")
    #expect(reads.allSatisfy { $0.offset % Int64(RangedMedia.chunk) == 0 }, "not whole chunks: \(reads)")
    #expect(
      reads.allSatisfy { $0.length == RangedMedia.chunk || $0.offset + Int64($0.length) >= Int64(bytes.count) })
  }

  /// A player reading through `host`, and the reader, which the asset holds only weakly.
  static func player(for host: BytesHost) async throws -> (AVPlayer, RangedMedia) {
    let source = await PlayerSource.of(.downloaded, item: EntityID(), on: host)
    guard case .ranges(let media) = source else { throw HostError.offline }
    return (AVPlayer(playerItem: AVPlayerItem(asset: media.asset())), media)
  }

  /// A 440 Hz tone, AAC in an m4a file, as podcasts come.
  static func tone(seconds: Int) throws -> Data {
    let file = FileManager.default.temporaryDirectory.appending(path: "tone-\(UUID().uuidString).m4a")
    defer { try? FileManager.default.removeItem(at: file) }
    let rate = 44_100.0
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
    let frames = AVAudioFrameCount(rate) * AVAudioFrameCount(seconds)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
    buffer.frameLength = frames
    let samples = try #require(buffer.floatChannelData?[0])
    for index in 0..<Int(frames) { samples[index] = Float(sin(Double(index) * 2 * .pi * 440 / rate) * 0.25) }
    try AVAudioFile(
      forWriting: file,
      settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1]
    ).write(from: buffer)
    return try Data(contentsOf: file)
  }
}

/// A host on another Mac with one downloaded file and nothing else.
final class BytesHost: LociModel.Host {
  let bytes: Data
  let delay: Duration
  let fileExtension: String
  let reads = Mutex(0)
  let ranges = Mutex<[(offset: Int64, length: Int)]>([])

  init(bytes: Data, delay: Duration = .zero, fileExtension: String = "wav") {
    self.bytes = bytes
    self.delay = delay
    self.fileExtension = fileExtension
  }

  func run<C: Command>(_ command: C) async throws(HostError) -> C.Reply {
    let reply: Any
    switch command {
    case is ReadMediaFileInfo:
      reply = MediaFileInfo(byteCount: Int64(bytes.count), fileExtension: fileExtension)
    case let read as ReadMediaBytes:
      reads.withLock { $0 += 1 }
      ranges.withLock { $0.append((read.offset, read.length)) }
      try? await Task.sleep(for: delay)
      let start = min(Int(read.offset), bytes.count)
      reply = bytes.subdata(in: start..<min(start + read.length, bytes.count))
    default:
      throw .offline
    }
    guard let typed = reply as? C.Reply else { throw .offline }
    return typed
  }

  func subscribe<S: Subscription>(_ subscription: S) -> AsyncStream<Feed<S.Value>> {
    AsyncStream { $0.finish() }
  }

  func upload(_ file: LocalFile) async throws(HostError) -> Upload { throw .offline }

  func upload(_ bytes: Data, named name: String) async throws(HostError) -> Upload { throw .offline }

  func localFile(_ place: LocalPlace) async -> LocalFile? { nil }
}
