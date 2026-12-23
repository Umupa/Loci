import Foundation
import Synchronization
import Testing

@testable import LociMedia

struct GitHubTokenTests {
  @Test func findsGhInSearchPathsAndReturnsTrimmedToken() async {
    let runner = ScriptedRunner(output: "  gho_exampleToken123 \n")
    let reader = GitHubToken(
      runner: runner, searchPaths: [URL(filePath: "/opt/homebrew/bin"), URL(filePath: "/usr/local/bin")],
      isExecutable: { $0.path(percentEncoded: false) == "/usr/local/bin/gh" })

    let token = await reader.read()

    #expect(token == "gho_exampleToken123")
    #expect(
      runner.calls == [ProgramCall(executable: URL(filePath: "/usr/local/bin/gh"), arguments: ["auth", "token"])])
  }

  @Test func returnsNilWhenGhIsNotFound() async {
    let runner = ScriptedRunner(output: "gho_unused\n")
    let reader = GitHubToken(
      runner: runner, searchPaths: [URL(filePath: "/opt/homebrew/bin")], isExecutable: { _ in false })

    #expect(await reader.read() == nil)
    #expect(runner.calls.isEmpty)
  }

  @Test func returnsNilWhenGhFailsOrCannotStart() async {
    let failing = GitHubToken(
      runner: ScriptedRunner(output: "gho_bad\n", status: 1), searchPaths: [URL(filePath: "/opt/homebrew/bin")],
      isExecutable: { _ in true })
    let throwing = GitHubToken(
      runner: FailingRunner(), searchPaths: [URL(filePath: "/opt/homebrew/bin")], isExecutable: { _ in true })

    #expect(await failing.read() == nil)
    #expect(await throwing.read() == nil)
  }

  @Test func returnsNilWhenOutputIsEmptyOrContainsWhitespace() async {
    let empty = GitHubToken(
      runner: ScriptedRunner(output: "  \n"), searchPaths: [URL(filePath: "/opt/homebrew/bin")],
      isExecutable: { _ in true })
    let malformed = GitHubToken(
      runner: ScriptedRunner(output: "not a token\n"), searchPaths: [URL(filePath: "/opt/homebrew/bin")],
      isExecutable: { _ in true })

    #expect(await empty.read() == nil)
    #expect(await malformed.read() == nil)
  }

  @Test func returnsNilAndCancelsWhenGhTimesOut() async {
    let runner = HangingRunner()
    let reader = GitHubToken(
      runner: runner, searchPaths: [URL(filePath: "/opt/homebrew/bin")], isExecutable: { _ in true },
      timeout: .milliseconds(30))

    #expect(await reader.read() == nil)
    #expect(runner.wasCancelled)
  }

  @Test func searchPathsIncludeCommonFoldersAndPathWithoutDuplicates() {
    let paths = GitHubToken.searchPaths(
      environment: ["PATH": "/custom/bin:/opt/homebrew/bin:/usr/bin"], home: URL(filePath: "/Users/test"))

    #expect(
      paths.map { $0.path(percentEncoded: false) } == [
        "/opt/homebrew/bin", "/usr/local/bin", "/custom/bin", "/usr/bin", "/Users/test/.local/bin", "/bin",
      ])
  }
}

private struct FailingRunner: ProgramRunner {
  func run(_ call: ProgramCall, line: @escaping @Sendable (String) -> Void) async throws(ProgramError) -> ProgramResult
  {
    throw ProgramError(reason: "could not start")
  }
}

private final class HangingRunner: ProgramRunner {
  private let cancelled = Mutex(false)

  var wasCancelled: Bool { cancelled.withLock { $0 } }

  func run(_ call: ProgramCall, line: @escaping @Sendable (String) -> Void) async throws(ProgramError) -> ProgramResult
  {
    do {
      try await Task.sleep(for: .seconds(60))
    } catch {
      cancelled.withLock { $0 = true }
    }
    return ProgramResult(status: 0, output: "gho_late")
  }
}
