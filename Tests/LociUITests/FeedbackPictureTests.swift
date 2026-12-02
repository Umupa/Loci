import AppKit
import LociModel
import Testing

@testable import LociUI

/// FB-S4: the boxes drawn on the card are drawn into the picture that is sent.
struct FeedbackPictureTests {
  @Test func boxesDrawnOnTheCardAreInThePictureThatIsSent() throws {
    let white = try Self.white(width: 200, height: 100)
    let png = try #require(
      FeedbackPicture.png(of: white, boxes: [CGRect(x: 0.25, y: 0.2, width: 0.5, height: 0.6)], line: 4))
    let sent = try #require(NSBitmapImageRep(data: png))
    #expect(sent.pixelsWide == 200)
    #expect(Self.amber(try #require(sent.colorAt(x: 51, y: 50))))
    #expect(Self.amber(try #require(sent.colorAt(x: 100, y: 21))))
    #expect(!Self.amber(try #require(sent.colorAt(x: 100, y: 50))))
    #expect(!Self.amber(try #require(sent.colorAt(x: 10, y: 10))))
  }

  @Test func feedbackNeedsATitle() {
    let window = FeedbackWindow(place: "talk", machine: nil, width: 10, height: 10, dark: false)
    #expect(Feedback(kind: .bug, title: " \n ", details: "it froze", window: window) == nil)
    #expect(Feedback(kind: .bug, title: " It froze\n", window: window)?.title == "It froze")
  }

  @Test @MainActor func anImageOnThePasteboardIsTakenAsAPicture() throws {
    let board = NSPasteboard(name: NSPasteboard.Name("loci-feedback-\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    let white = try Self.white(width: 20, height: 10)
    board.clearContents()
    board.setData(NSBitmapImageRep(cgImage: white).representation(using: .png, properties: [:]), forType: .png)
    let picture = try #require(FeedbackImages.pasted(from: board))
    #expect(NSBitmapImageRep(data: picture)?.pixelsWide == 20)
  }

  @Test @MainActor func textOnThePasteboardIsLeftToBePastedAsText() {
    let board = NSPasteboard(name: NSPasteboard.Name("loci-feedback-\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    board.clearContents()
    board.setString("the sidebar jumps", forType: .string)
    #expect(FeedbackImages.pasted(from: board) == nil)
  }

  private static func amber(_ color: NSColor) -> Bool {
    guard let color = color.usingColorSpace(.sRGB) else { return false }
    return color.redComponent > 0.7 && color.blueComponent < 0.4
  }

  private static func white(width: Int, height: Int) throws -> CGImage {
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return try #require(context.makeImage())
  }
}
