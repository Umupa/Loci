import Foundation
import LociModel
import Testing

@testable import LociHost

/// The Mac side of `script/ios-e2e`: skipped unless `LOCI_E2E_DIR`, `LOCI_RELAY_URL` and `LOCI_RELAY_KEY` are
/// set. It serves a seeded Mac through the real relay until the UI test or the script sends `stop`.
@Suite(.enabled(if: HarnessFolder.current != nil && LiveRelay.relay != nil), .timeLimit(.minutes(60)))
struct PhoneHarness {
  @Test func servesAPhoneUntilToldToStop() async throws {
    let folder = try #require(HarnessFolder.current)
    let relay = try #require(LiveRelay.relay)
    try folder.prepare()
    let bundle = ProcessInfo.processInfo.environment["LOCI_E2E_BUNDLE"] ?? "com.loci.mobile.dev"
    let mac = try await HarnessMac(
      relay: relay, pushes: FolderPushRelay(folder: folder, bundle: bundle), agent: HarnessSeed.agent)
    await mac.keepTime()
    try await HarnessSeed.plant(on: mac)
    await mac.goOnline()
    try folder.write(Data(try await mac.invite().link.utf8), to: folder.invite)
    print("harness: ready")

    var stopping = false
    while !stopping {
      for (number, request) in folder.waiting() {
        if request.name == "stop" {
          stopping = true
          try folder.answer(number, with: .done())
          break
        }
        try folder.answer(number, with: await Self.run(request, on: mac))
      }
      if !stopping { try await Task.sleep(for: .milliseconds(100)) }
    }
    await mac.close()
    print("harness: stopped")
  }

  static func run(_ request: HarnessRequest, on mac: HarnessMac) async -> HarnessReply {
    guard let command = HarnessCommand.all[request.name] else { return .failed("no command \(request.name)") }
    do {
      return .done(try await command.run(mac, request.args ?? .object([:])))
    } catch {
      return .failed(String(describing: error))
    }
  }
}
