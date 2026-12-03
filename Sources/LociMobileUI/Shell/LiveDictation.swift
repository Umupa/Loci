import Foundation

#if os(iOS)
  import AVFoundation
  import Speech
#endif

enum Dictations {
  /// Speech recognized on the device, where the phone has it.
  static var live: (any Dictation)? {
    #if os(iOS)
      LiveDictation()
    #else
      nil
    #endif
  }
}

#if os(iOS)
  /// The microphone into `SpeechAnalyzer` with a `DictationTranscriber`: on the device, in the person's language,
  /// words arriving as they are said.
  struct LiveDictation: Dictation {
    func listen(in locale: Locale) -> (heard: AsyncThrowingStream<Heard, any Error>, stop: @Sendable () -> Void) {
      let (heard, out) = AsyncThrowingStream<Heard, any Error>.makeStream()
      let (stopped, stopping) = AsyncStream<Void>.makeStream()
      let task = Task {
        do {
          try await Self.run(locale, out: out, until: stopped)
          out.finish()
        } catch {
          out.finish(throwing: error)
        }
      }
      out.onTermination = { _ in
        stopping.finish()
        task.cancel()
      }
      return (heard, { stopping.finish() })
    }

    private static func run(
      _ locale: Locale, out: AsyncThrowingStream<Heard, any Error>.Continuation, until stopped: AsyncStream<Void>
    ) async throws {
      guard await AVAudioApplication.requestRecordPermission(), await speechAllowed() else {
        throw DictationRefusal.denied
      }
      guard let spoken = await DictationTranscriber.supportedLocale(equivalentTo: locale) else {
        throw DictationRefusal.unavailable
      }
      let transcriber = DictationTranscriber(locale: spoken, preset: .progressiveShortDictation)
      if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
        try await install.downloadAndInstall()
      }
      guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
        throw DictationRefusal.unavailable
      }
      let analyzer = SpeechAnalyzer(modules: [transcriber])
      let (inputs, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
      let microphone = try Microphone(format: format, feed: feed, out: out)
      try await analyzer.start(inputSequence: inputs)
      let words = Task {
        var settled = ""
        for try await result in transcriber.results {
          let said = String(result.text.characters)
          if result.isFinal {
            settled += said
            out.yield(.words(settled: settled, guess: ""))
          } else {
            out.yield(.words(settled: settled, guess: said))
          }
        }
      }
      for await _ in stopped {}
      microphone.stop()
      feed.finish()
      try await analyzer.finalizeAndFinishThroughEndOfInput()
      try await words.value
    }

    private static func speechAllowed() async -> Bool {
      await withCheckedContinuation { done in
        SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
      }
    }
  }

  /// The audio engine's input, converted to what the analyzer takes, with how loud it is on the way.
  private struct Microphone {
    private let engine = AVAudioEngine()

    init(
      format: AVAudioFormat, feed: AsyncStream<AnalyzerInput>.Continuation,
      out: AsyncThrowingStream<Heard, any Error>.Continuation
    ) throws {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
      try session.setActive(true, options: .notifyOthersOnDeactivation)
      let input = engine.inputNode
      let heard = input.outputFormat(forBus: 0)
      guard let converter = AVAudioConverter(from: heard, to: format) else { throw DictationRefusal.unavailable }
      let convert = Converter(converter: converter, format: format)
      input.installTap(onBus: 0, bufferSize: 2048, format: heard) { buffer, _ in
        out.yield(.level(Self.level(of: buffer)))
        if let converted = convert(buffer) { feed.yield(AnalyzerInput(buffer: converted)) }
      }
      engine.prepare()
      try engine.start()
    }

    func stop() {
      engine.inputNode.removeTap(onBus: 0)
      engine.stop()
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// From 0 in silence to 1 when speaking up.
    static func level(of buffer: AVAudioPCMBuffer) -> Float {
      guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
      let count = Int(buffer.frameLength)
      var sum: Float = 0
      for index in 0..<count { sum += samples[index] * samples[index] }
      let decibels = 10 * log10(max(sum / Float(count), 1e-9))
      return min(max((decibels + 55) / 45, 0), 1)
    }
  }

  /// Converts one buffer of the microphone's audio to the analyzer's format.
  private struct Converter {
    let converter: AVAudioConverter
    let format: AVAudioFormat

    func callAsFunction(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
      let ratio = format.sampleRate / buffer.format.sampleRate
      let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up))
      guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
      var given = false
      var failure: NSError?
      converter.convert(to: converted, error: &failure) { _, status in
        if given {
          status.pointee = .noDataNow
          return nil
        }
        given = true
        status.pointee = .haveData
        return buffer
      }
      return failure == nil ? converted : nil
    }
  }
#endif
