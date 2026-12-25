import CoreGraphics
import Foundation
import LociModel
import Testing

@testable import LociMobileUI

@MainActor
struct MobileSpeedTests {
  private static func sampleCGImage(side: Int = 256) throws -> CGImage {
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
      CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(srgbRed: 0.9, green: 0.62, blue: 0.2, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    return try #require(context.makeImage())
  }

  private static func sampleHash(_ char: Character) throws -> ContentHash {
    try #require(ContentHash("sha256:" + String(repeating: char, count: 64)))
  }

  @Test func mobileCoverThumbnailCacheReusesHigherBucketsAndSeparatesContentHashes() throws {
    let cgImage = try Self.sampleCGImage(side: 600)
    let id = EntityID()
    let h1 = try Self.sampleHash("1")
    let h2 = try Self.sampleHash("2")
    let stored = CoverThumbnailCache.store(cgImage, for: id, contentHash: h1, pixels: 600)

    #expect(CoverThumbnailCache.entry(for: id, contentHash: h1, pixels: 160) === stored)
    #expect(CoverThumbnailCache.entry(for: id, contentHash: h1, pixels: 320) === stored)
    #expect(CoverThumbnailCache.entry(for: id, contentHash: h1, pixels: 640) === stored)
    #expect(CoverThumbnailCache.bestImage(for: id, contentHash: h1) != nil)

    let nextCG = try Self.sampleCGImage(side: 600)
    let updated = CoverThumbnailCache.store(nextCG, for: id, contentHash: h2, pixels: 600)
    #expect(CoverThumbnailCache.entry(for: id, contentHash: h2, pixels: 320) === updated)
  }

  @Test func mobileArticleCacheServesRenderedArticleOnFrameOneAndInvalidatesOnContentChange() throws {
    let cache = MobileArticleCache(capacity: 4)
    let id = EntityID()
    let c1 = try Self.sampleHash("c")
    let c2 = try Self.sampleHash("d")
    let v1 = try Item(id: id, kind: .article, title: "Fast Reader", contentHash: c1)
    let page = ItemPage(item: v1, text: "# Fast Reader\n\nInstant frame.")
    cache.rememberPage(page)

    let signature = MobileArticleCache.RenderSignature(
      text: "# Fast Reader\n\nInstant frame.", pictures: 0, dark: true, column: 340, look: .standard)
    let rendered = NSAttributedString(string: "Fast Reader\nInstant frame.")
    cache.rememberRendered(rendered, signature: signature, for: v1)

    let hit = try #require(cache.entry(for: v1))
    #expect(hit.page == page)
    #expect(hit.rendered?.signature == signature)
    #expect(hit.rendered?.text === rendered)

    let v2 = try Item(id: id, kind: .article, title: "Fast Reader", contentHash: c2)
    #expect(cache.entry(for: v2) == nil)
  }
}
