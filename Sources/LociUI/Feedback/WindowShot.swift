import AppKit
import WebKit

/// What a Loci window shows: the window itself, the panels and popovers of Loci's floating in front of it, and
/// its web views, at the screen's scale. Only Loci's own windows are drawn, so no screen recording permission is
/// asked for; video, which draws outside the views, comes out blank.
@MainActor
enum WindowShot {
  /// Draws everything but the web pages before it first waits, so what is on screen when it is called is what
  /// the picture shows.
  static func take(of window: NSWindow) async -> CGImage? {
    guard let root = window.contentView, let bitmap = blank(size: root.bounds.size, scale: window.backingScaleFactor)
    else { return nil }
    root.cacheDisplay(in: root.bounds, to: bitmap)
    draw(floatingOver: window, onto: bitmap)
    let pages = await webPages(in: root)
    guard !pages.isEmpty, let under = blank(size: root.bounds.size, scale: window.backingScaleFactor) else {
      return bitmap.cgImage
    }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: under)
    for (picture, frame) in pages { picture.draw(in: frame) }
    bitmap.draw(in: root.bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
    return under.cgImage
  }

  private static func blank(size: CGSize, scale: CGFloat) -> NSBitmapImageRep? {
    guard size.width >= 1, size.height >= 1,
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int((size.width * scale).rounded(.up)),
        pixelsHigh: Int((size.height * scale).rounded(.up)), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB)
    else { return nil }
    bitmap.size = size
    return bitmap
  }

  /// Loci's windows in front of `window` and overlapping it, back to front: popovers, menus' panels, the bar
  /// over a selection.
  private static func draw(floatingOver window: NSWindow, onto bitmap: NSBitmapImageRep) {
    let order = NSWindow.windowNumbers(options: [])?.map(\.intValue) ?? []
    guard let place = order.firstIndex(of: window.windowNumber) else { return }
    let floating = order[..<place].reversed().compactMap { NSApp.window(withWindowNumber: $0) }
      .filter { $0.isVisible && $0.frame.intersects(window.frame) }
    guard !floating.isEmpty else { return }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    for other in floating {
      guard let view = other.contentView, let picture = blank(size: view.bounds.size, scale: other.backingScaleFactor)
      else { continue }
      view.cacheDisplay(in: view.bounds, to: picture)
      picture.draw(
        in: window.convertFromScreen(other.frame), from: .zero, operation: .sourceOver, fraction: 1,
        respectFlipped: true, hints: nil)
    }
  }

  /// `cacheDisplay` leaves web views out, so they are pictured on their own and drawn underneath.
  private static func webPages(in root: NSView) async -> [(NSImage, CGRect)] {
    var pages: [(NSImage, CGRect)] = []
    for webView in webViews(in: root) where !webView.isHiddenOrHasHiddenAncestor {
      guard let picture = try? await webView.takeSnapshot(configuration: nil) else { continue }
      let frame = webView.convert(webView.bounds, to: root)
      pages.append(
        (
          picture,
          root.isFlipped
            ? CGRect(x: frame.minX, y: root.bounds.height - frame.maxY, width: frame.width, height: frame.height)
            : frame
        ))
    }
    return pages
  }

  private static func webViews(in view: NSView) -> [WKWebView] {
    if let webView = view as? WKWebView { return [webView] }
    return view.subviews.flatMap(webViews)
  }
}
