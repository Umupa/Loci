import Foundation

/// Reads the GitHub CLI (`gh`) auth token on this Mac for submitting feedback issues.
public struct GitHubToken: Sendable {
  private let runner: any ProgramRunner
  private let clock: any Clock<Duration>
  private let searchPaths: [URL]
  private let isExecutable: @Sendable (URL) -> Bool
  private let timeout: Duration

  public init(
    runner: any ProgramRunner = SystemRunner(), clock: any Clock<Duration> = ContinuousClock(),
    searchPaths: [URL] = GitHubToken.searchPaths(),
    isExecutable: @escaping @Sendable (URL) -> Bool = GitHubToken.defaultIsExecutable, timeout: Duration = .seconds(10)
  ) {
    self.runner = runner
    self.clock = clock
    self.searchPaths = searchPaths
    self.isExecutable = isExecutable
    self.timeout = timeout
  }

  /// Homebrew prefixes, `PATH` entries, and common system and per-user executable folders, deduplicated.
  public static func searchPaths(
    environment: [String: String] = ProcessInfo.processInfo.environment, home: URL = URL.homeDirectory
  ) -> [URL] {
    let extras = [home.appending(path: ".local/bin"), URL(filePath: "/usr/bin"), URL(filePath: "/bin")]
    var seen: Set<String> = []
    return (ComponentLocator.systemSearchPaths(environment: environment) + extras).filter {
      seen.insert($0.path(percentEncoded: false)).inserted
    }
  }

  /// Whether `url` resolves to an executable regular file.
  public static func defaultIsExecutable(_ url: URL) -> Bool {
    guard
      let values = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey, .isExecutableKey])
    else { return false }
    return values.isRegularFile == true && values.isExecutable == true
  }

  /// Runs `gh auth token` and returns the trimmed token, or `nil` when `gh` is missing, unsigned-in, fails, or
  /// times out.
  public func read() async -> String? {
    guard let executable = searchPaths.map({ $0.appending(path: "gh") }).first(where: isExecutable) else { return nil }
    let call = ProgramCall(executable: executable, arguments: ["auth", "token"])
    let result = await run(call)
    guard let result, result.succeeded else { return nil }
    let token = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !token.isEmpty, !token.contains(where: \.isWhitespace) else { return nil }
    return token
  }

  private func run(_ call: ProgramCall) async -> ProgramResult? {
    let runner = runner
    let clock = clock
    let timeout = timeout
    return await withTaskGroup(of: ProgramResult?.self) { group in
      group.addTask { try? await runner.run(call) }
      group.addTask {
        try? await clock.sleep(for: timeout)
        return nil
      }
      let first = await group.next() ?? nil
      group.cancelAll()
      return first
    }
  }
}
