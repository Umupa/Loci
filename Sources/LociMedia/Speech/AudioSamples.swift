import AVFoundation
import Foundation
import Synchronization

/// The sound of a media file as Whisper hears it: 16 kHz, one channel, 32-bit floats, read a stretch at a
/// time so a long episode never sits in memory whole. Reuses a single `AVAudioConverter` and skips resampling
/// entirely when the input is already 16 kHz mono float32.
struct AudioSamples {
  static let rate = 16_000.0
  private let file: AVAudioFile
  private let target: AVAudioFormat
  private let converter: AVAudioConverter?
  private let isDirectFloatMono16k: Bool

  init(_ url: URL) throws(TranscribeError) {
    do {
      file = try AVAudioFile(forReading: url)
    } catch {
      throw TranscribeError(reason: error.localizedDescription, unreadableMedia: true)
    }
    guard
      let target = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: Self.rate, channels: 1, interleaved: false)
    else { throw TranscribeError(reason: "no format for recognition") }
    self.target = target
    let format = file.processingFormat
    isDirectFloatMono16k =
      format.sampleRate == Self.rate && format.channelCount == 1 && format.commonFormat == .pcmFormatFloat32
    if isDirectFloatMono16k {
      converter = nil
    } else {
      guard let converter = AVAudioConverter(from: format, to: target) else {
        throw TranscribeError(reason: "cannot prepare the sound for recognition")
      }
      self.converter = converter
    }
  }

  var duration: Duration {
    .milliseconds(Int(Double(file.length) / file.processingFormat.sampleRate * 1000))
  }

  /// The samples from `start` for `length`; empty past the end.
  func read(from start: Duration, length: Duration) throws(TranscribeError) -> [Float] {
    let sourceRate = file.processingFormat.sampleRate
    let first = AVAudioFramePosition(Double(start.roundedMillisecondsValue) / 1000 * sourceRate)
    guard first < file.length else { return [] }
    let count = AVAudioFrameCount(
      min(Double(length.roundedMillisecondsValue) / 1000 * sourceRate, Double(file.length - first)))
    guard count > 0 else { return [] }
    if isDirectFloatMono16k {
      guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count) else {
        throw TranscribeError(reason: "cannot prepare the sound for recognition")
      }
      do {
        if file.framePosition != first { file.framePosition = first }
        try file.read(into: buffer, frameCount: count)
      } catch {
        throw TranscribeError(reason: error.localizedDescription, unreadableMedia: true)
      }
      guard let channel = buffer.floatChannelData?[0] else { return [] }
      return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }
    guard let converter,
      let source = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count),
      let converted = AVAudioPCMBuffer(
        pcmFormat: target, frameCapacity: AVAudioFrameCount(Double(count) * Self.rate / sourceRate) + 1024)
    else { throw TranscribeError(reason: "cannot prepare the sound for recognition") }
    do {
      if file.framePosition != first { file.framePosition = first }
      try file.read(into: source, frameCount: count)
    } catch {
      throw TranscribeError(reason: error.localizedDescription, unreadableMedia: true)
    }
    converter.reset()
    let pending = OneBuffer(source)
    var failure: NSError?
    converter.convert(to: converted, error: &failure) { _, status in
      let next = pending.take()
      status.pointee = next == nil ? .endOfStream : .haveData
      return next
    }
    if let failure { throw TranscribeError(reason: failure.localizedDescription, unreadableMedia: true) }
    guard let channel = converted.floatChannelData?[0] else { return [] }
    return Array(UnsafeBufferPointer(start: channel, count: Int(converted.frameLength)))
  }

  /// Finds the quietest 50ms frame within `targetIndex ± windowSamples` so long audio is cut in a pause rather
  /// than mid-word.
  static func quietCutIndex(in samples: [Float], targetIndex: Int, windowSamples: Int) -> Int {
    guard !samples.isEmpty, targetIndex > 0, targetIndex < samples.count else { return samples.count }
    let frameSize = Int(rate * 0.05)
    let low = max(frameSize, targetIndex - windowSamples)
    let high = min(samples.count - frameSize, targetIndex + windowSamples)
    guard low < high else { return min(targetIndex, samples.count) }
    var bestIndex = targetIndex
    var lowestEnergy = Float.greatestFiniteMagnitude
    var position = low
    while position <= high {
      var sum: Float = 0
      let end = min(position + frameSize, samples.count)
      for index in position..<end {
        let value = samples[index]
        sum += value * value
      }
      let energy = sum / Float(max(1, end - position))
      if energy < lowestEnergy {
        lowestEnergy = energy
        bestIndex = position + (end - position) / 2
      }
      position += frameSize
    }
    return bestIndex
  }
}

/// The one buffer a conversion reads, handed over once.
private final class OneBuffer: Sendable {
  private let buffer: Mutex<AVAudioPCMBuffer?>

  init(_ buffer: sending AVAudioPCMBuffer) {
    self.buffer = Mutex(buffer)
  }

  func take() -> AVAudioPCMBuffer? {
    buffer.withLock { buffer in
      let taken = buffer
      buffer = nil
      return taken
    }
  }
}
