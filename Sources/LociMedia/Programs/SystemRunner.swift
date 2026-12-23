import Foundation

/// Starts real programs.
public struct SystemRunner: ProgramRunner {
  public init() {}

  public func run(_ call: ProgramCall, line: @escaping @Sendable (String) -> Void) async throws(ProgramError)
    -> ProgramResult
  {
    let process = Process()
    let output = Pipe()
    let diagnostics = Pipe()
    process.executableURL = call.executable
    process.arguments = call.arguments
    process.environment = call.environment
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = diagnostics
    let (exits, exited) = AsyncStream.makeStream(of: Int32.self)
    process.terminationHandler = { ended in
      exited.yield(ended.terminationStatus)
      exited.finish()
    }
    let lines = Self.chunks(from: output.fileHandleForReading)
    let errors = Self.chunks(from: diagnostics.fileHandleForReading)
    do {
      try process.run()
    } catch {
      throw ProgramError(reason: error.localizedDescription)
    }
    let identifier = process.processIdentifier
    return await withTaskCancellationHandler {
      async let said = Self.collect(lines, dropProgressLines: true, line: line)
      async let complained = Self.collect(errors, dropProgressLines: false, line: { _ in })
      var status: Int32 = -1
      for await code in exits { status = code }
      return ProgramResult(status: status, output: await said, diagnostics: await complained)
    } onCancel: {
      Self.stopTree(of: identifier)
    }
  }

  static func collect(
    _ chunks: AsyncStream<Data>, dropProgressLines: Bool = false, line: @Sendable (String) -> Void
  ) async -> String {
    let newline = UInt8(ascii: "\n")
    let progressPrefix = Data("[loci] ".utf8)
    var kept = Data()
    var pending = Data()
    for await chunk in chunks {
      pending.append(chunk)
      var cursor = pending.startIndex
      while let end = pending[cursor...].firstIndex(of: newline) {
        let slice = pending[cursor..<end]
        let isProgress = dropProgressLines && slice.starts(with: progressPrefix)
        if !isProgress {
          kept.append(contentsOf: slice)
          kept.append(newline)
        }
        line(String(decoding: slice, as: UTF8.self))
        cursor = pending.index(after: end)
      }
      if cursor > pending.startIndex {
        if cursor == pending.endIndex {
          pending.removeAll(keepingCapacity: true)
        } else {
          pending = Data(pending[cursor...])
        }
      }
    }
    if !pending.isEmpty {
      let isProgress = dropProgressLines && pending.starts(with: progressPrefix)
      if !isProgress { kept.append(pending) }
      line(String(decoding: pending, as: UTF8.self))
    }
    return String(decoding: kept, as: UTF8.self)
  }

  private static func stopTree(of identifier: pid_t) {
    let pgid = getpgid(identifier)
    if pgid > 0, pgid != getpgrp() {
      kill(-pgid, SIGTERM)
    } else {
      kill(identifier, SIGTERM)
    }
    let children = Process()
    children.executableURL = URL(filePath: "/usr/bin/pkill")
    children.arguments = ["-TERM", "-P", "\(identifier)"]
    children.standardInput = FileHandle.nullDevice
    children.standardOutput = FileHandle.nullDevice
    children.standardError = FileHandle.nullDevice
    try? children.run()
  }

  private static func chunks(from handle: FileHandle) -> AsyncStream<Data> {
    let (chunks, continuation) = AsyncStream.makeStream(of: Data.self)
    handle.readabilityHandler = { reader in
      let data = reader.availableData
      if data.isEmpty {
        reader.readabilityHandler = nil
        continuation.finish()
      } else {
        continuation.yield(data)
      }
    }
    continuation.onTermination = { _ in handle.readabilityHandler = nil }
    return chunks
  }
}
