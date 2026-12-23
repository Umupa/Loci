import Foundation

/// What the Mac has before the phone first opens it.
enum HarnessSeed {
  static func plant(on mac: HarnessMac) async throws {
    try await HarnessLibrary.plant(on: mac)
  }
}
