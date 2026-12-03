import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import LociMedia

struct SentPictureTests {
  /// A picture `width` by `height` in `type`, see-through when `clear`.
  static func picture(_ width: Int, _ height: Int, as type: UTType = .png, clear: Bool = false) throws -> Data {
    let info = clear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info.rawValue))
    context.setFillColor(CGColor(red: 0.9, green: 0.6, blue: 0.1, alpha: clear ? 0.5 : 1))
    context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
  }

  @Test func aPictureFitToSendIsKeptByteForByte() throws {
    let png = try Self.picture(800, 600)

    let sent = try #require(SentPicture(png))

    #expect(sent.bytes == png)
    #expect(sent.mediaType == "image/png")
    #expect((sent.width, sent.height) == (800, 600))
  }

  @Test func aLargePictureIsScaledDownToTheLongestSide() throws {
    let sent = try #require(SentPicture(try Self.picture(4000, 1000)))

    #expect((sent.width, sent.height) == (2048, 512))
    #expect(sent.mediaType == "image/jpeg")
    #expect(sent.fileExtension == "jpg")
  }

  @Test func aSeeThroughPictureStaysSeeThrough() throws {
    let sent = try #require(SentPicture(try Self.picture(3000, 3000, clear: true)))

    #expect(sent.mediaType == "image/png")
    #expect(sent.width == 2048)
  }

  @Test func aPictureAModelCannotReadBecomesJPEG() throws {
    let sent = try #require(SentPicture(try Self.picture(640, 480, as: .tiff)))

    #expect(sent.mediaType == "image/jpeg")
    #expect((sent.width, sent.height) == (640, 480))
  }

  @Test func whatIsNoPictureIsRefused() {
    #expect(SentPicture(Data("not a picture".utf8)) == nil)
  }
}
