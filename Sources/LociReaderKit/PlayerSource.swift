import Foundation
import LociModel
import UniformTypeIdentifiers

/// What a player opens: a file on this device, media downloaded on another Mac, or the site's stream.
public enum PlayerSource {
  case file(LocalFile)
  case ranges(RangedMedia)
  case online(OnlineStream)

  /// Whether there is a picture to play over the cover: not for a file of sound alone, such as a video kept
  /// as audio only, nor for a stream of its sound.
  public var showsPicture: Bool {
    switch self {
    case .file(let file): !Self.isSound(file.url.pathExtension)
    case .ranges(let media): !Self.isSound(media.fileExtension)
    case .online(let stream): !stream.audioOnly
    }
  }

  public static func isSound(_ fileExtension: String) -> Bool {
    UTType(filenameExtension: fileExtension)?.conforms(to: .audio) == true
  }

  /// `nil` when the host can say neither where the file is nor how big it is.
  @MainActor
  public static func of(_ playback: Playback, item: EntityID, on host: any LociModel.Host) async -> PlayerSource? {
    switch playback {
    case .downloaded:
      if let file = await host.localFile(.media(item)) { return .file(file) }
      guard let info = try? await host.run(ReadMediaFileInfo(item: item)) else { return nil }
      return RangedMedia(item: item, info: info, host: host).map(PlayerSource.ranges)
    case .online(let stream): return .online(stream)
    }
  }
}
