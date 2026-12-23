import Foundation
import Testing

/// Every command and subscription travels over the wire and is registered once in `Wire`.
struct WireTests {
  @Test func everyCommandAndSubscriptionIsRegistered() throws {
    let model = try Repository.files(in: "Sources").filter { $0.module == "LociModel" }
    let registry = try #require(model.first { $0.path == Architecture.wireRegistry })
    report(Self.unregistered(in: model, registry: registry))
  }

  @Test func flagsATypeMissingFromTheRegistry() {
    let declarations = """
      public struct Listed: RemoteCommand {}
      public struct Forgotten: RemoteCommand {}
      public struct Watched: Subscription {}
      """
    let registry = "let commands = [.reads(Listed.self)]\nlet subscriptions = [Watched.self]"
    #expect(Self.problems(declarations, registry).map(\.found) == ["Forgotten"])
  }

  @Test func duplicateAndCrossRegisteredCommandsAreRejected() {
    let declarations = """
      public struct Listed: RemoteCommand {}
      public struct Duplicated: RemoteCommand {}
      """
    let registry = """
      let commands = [.writes(Listed.self), .reads(Duplicated.self), .reads(Duplicated.self)]
      let subscriptions = [Listed.self]
      """
    #expect(Self.problems(declarations, registry).map(\.found) == ["Listed", "Duplicated"])
  }

  @Test func registrationDoesNotReplaceAnExplicitCommandScope() {
    let declarations = """
      public final class BareCommand:
        Command, Sendable {}
      """
    #expect(Self.problems(declarations, "let commands = [.writes(BareCommand.self)]").map(\.found) == ["BareCommand"])
  }

  private static func problems(_ declarations: String, _ registry: String) -> [Violation] {
    let model = SourceFile(path: "Sources/LociModel/Example.swift", module: "LociModel", text: declarations)
    let wire = SourceFile(path: Architecture.wireRegistry, module: "LociModel", text: registry)
    return unregistered(in: [model], registry: wire)
  }

  static func unregistered(in files: [SourceFile], registry: SourceFile) -> [Violation] {
    let wire = registry.lines.map(\.code).joined(separator: "\n")
    var registrations: [String: [String]] = [:]
    for table in wire.matches(of: /\blet\s+(commands|subscriptions)\b[^=\n]*=\s*\[([^\]]*)\]/) {
      for registered in table.2.matches(of: /\b(\w+)\.self\b/) {
        registrations[String(registered.1), default: []].append(String(table.1))
      }
    }
    return files.flatMap { file in
      let code = file.lines.map(\.code).joined(separator: "\n")
      let declarations = code.matches(
        of: /\bpublic\s+(?:final\s+)?(?:struct|enum|class)\s+(\w+)\s*:\s*([^{}]+)\{/
      )
      return declarations.compactMap { declaration -> Violation? in
        let line = code[..<declaration.range.lowerBound].reduce(1) { $0 + ($1 == "\n" ? 1 : 0) }
        let conformances = declaration.2.split(separator: ",").map {
          $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let name = String(declaration.1)
        let allowed = ["RemoteCommand": "commands", "Subscription": "subscriptions"]
        let tables = conformances.compactMap { allowed[$0] }
        if tables.isEmpty {
          guard conformances.contains("Command") else { return nil }
          return Violation(
            file: file.path, line: line, found: name,
            fix: "Declare `\(name)` as `RemoteCommand`.")
        }
        guard tables.count != 1 || registrations[name] != tables else { return nil }
        return Violation(
          file: file.path, line: line, found: name,
          fix:
            "Register `\(name).self` exactly once in the corresponding `Wire` table: \(tables.joined(separator: ", "))."
        )
      }
    }
  }
}
