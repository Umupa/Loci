import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import LociGlance

/// The companion's picture is shrunk before it goes into a glance, so a widget can afford it.
struct ThumbnailTests {
  static func picture(side: Int) throws -> Data {
    let context = try #require(
      CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(srgbRed: 0.9, green: 0.6, blue: 0.2, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
  }

  @Test func aLargePictureBecomesASmallOne() throws {
    let thumbnail = try #require(Glance.thumbnail(of: try Self.picture(side: 1600)))
    let image = try #require(CompanionAvatar.image(thumbnail))

    #expect(max(image.width, image.height) == 120)
    #expect(thumbnail.count <= Glance.largestAvatar)
  }

  @Test func somethingThatIsNotAPictureHasNoThumbnail() {
    #expect(Glance.thumbnail(of: Data("not a picture".utf8)) == nil)
  }
}
