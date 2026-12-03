import CoreGraphics
import Foundation
import ImageIO
import LociModel
import UniformTypeIdentifiers

/// A picture made ready to show a model: JPEG, PNG, GIF or WebP, its longest side at most
/// `ChatPicture.longestSide`. Anything else the system can read, such as HEIC or TIFF, becomes JPEG, or PNG when
/// it has transparency; a picture already fit to send is kept byte for byte.
public struct SentPicture: Hashable, Sendable {
  public let bytes: Data
  public let mediaType: String
  public let fileExtension: String
  public let width: Int
  public let height: Int

  /// `nil` when `data` is not a picture the system can read.
  public init?(_ data: Data, longestSide: Int = ChatPicture.longestSide) {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      CGImageSourceGetCount(source) > 0,
      let type = CGImageSourceGetType(source) as String?,
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      var width = properties[kCGImagePropertyPixelWidth] as? Int,
      var height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
    else { return nil }
    let turned = (properties[kCGImagePropertyOrientation] as? Int).map { (5...8).contains($0) } ?? false
    if turned { swap(&width, &height) }
    let oriented = (properties[kCGImagePropertyOrientation] as? Int ?? 1) == 1
    if let kept = Self.kept[type], max(width, height) <= longestSide, oriented {
      self.init(bytes: data, mediaType: kept.mediaType, fileExtension: kept.fileExtension, width: width, height: height)
      return
    }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), longestSide),
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    let clear = [.first, .last, .premultipliedFirst, .premultipliedLast].contains(image.alphaInfo)
    let target = clear ? UTType.png : UTType.jpeg
    let output = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(output, target.identifier as CFString, 1, nil) else {
      return nil
    }
    CGImageDestinationAddImage(
      destination, image, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    self.init(
      bytes: output as Data, mediaType: clear ? "image/png" : "image/jpeg", fileExtension: clear ? "png" : "jpg",
      width: image.width, height: image.height)
  }

  init(bytes: Data, mediaType: String, fileExtension: String, width: Int, height: Int) {
    self.bytes = bytes
    self.mediaType = mediaType
    self.fileExtension = fileExtension
    self.width = width
    self.height = height
  }

  private static let kept: [String: (mediaType: String, fileExtension: String)] = [
    UTType.jpeg.identifier: ("image/jpeg", "jpg"), UTType.png.identifier: ("image/png", "png"),
    UTType.gif.identifier: ("image/gif", "gif"), UTType.webP.identifier: ("image/webp", "webp"),
  ]

  /// The media type of a picture kept beside a conversation, by its file's extension.
  public static func mediaType(ofExtension fileExtension: String) -> String? {
    kept.values.first { $0.fileExtension == fileExtension.lowercased() }?.mediaType
  }
}
