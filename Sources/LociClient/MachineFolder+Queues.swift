import Foundation

extension MachineFolder {
  /// A list kept in one file; an unreadable file is an empty list.
  func list<Value: Decodable>(_ file: URL) -> [Value] {
    read(file).flatMap { try? JSONDecoder().decode([Value].self, from: $0) } ?? []
  }

  /// Changes a list that the app and its extensions all change, holding the file against the others while it
  /// reads and writes.
  func change<Value: Codable>(_ file: URL, _ change: ([Value]) -> [Value]) throws {
    var failure: (any Error)?
    var coordination: NSError?
    NSFileCoordinator().coordinate(writingItemAt: file, options: .forMerging, error: &coordination) { file in
      do {
        try write(JSONEncoder().encode(change(list(file))), to: file)
      } catch {
        failure = error
      }
    }
    if let error = coordination ?? failure { throw error }
  }
}
