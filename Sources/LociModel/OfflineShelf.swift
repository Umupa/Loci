import Foundation

/// What one device keeps of another Mac's library to read and listen to while that Mac cannot be reached. Text,
/// pictures and highlights stay readable because the device keeps every reply it read; the shelf remembers which
/// items the person chose to keep and holds the media files themselves.
public protocol OfflineShelf: Sendable {
  /// The items the person chose to keep on this device.
  func kept() -> Set<EntityID>
  /// Marks an item kept, once what it needs has been read.
  func keep(_ item: EntityID) throws
  /// Writes an item's media from `pieces` and marks it kept. A download that fails part way leaves nothing behind.
  func keepMedia(_ item: EntityID, fileExtension: String, pieces: AsyncThrowingStream<Data, any Error>) async throws
  /// Lets the item go and deletes its media.
  func remove(_ item: EntityID) throws
  /// The item's media on this device, when it was kept.
  func media(of item: EntityID) -> LocalFile?
}
