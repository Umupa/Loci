import Foundation

/// How a reader asks to see a book: pages as the window allows, always one page, or each chapter as one scroll.
public enum BookFlow: String, CaseIterable, Sendable {
  case auto, onePage, scroll
}

/// How a book's pages are set: the style sheet laid over its chapters, the margin beside the text, how wide the
/// page is and whether it turns or scrolls. Each reader makes its own from its settings and its colors.
public struct BookPageStyle: Hashable, Sendable {
  /// What the reader moves through: pages side by side, turned a spread at a time, or one column that scrolls.
  public enum Shape: Hashable, Sendable {
    case pages(columns: Int)
    case scroll
  }

  public let css: String
  public let margin: Double
  public let width: Double
  public let shape: Shape

  /// Two pages side by side once a page is wide enough for two comfortable columns.
  public static let twoPagesFrom = 960.0
  /// The room above and below the text.
  public static let top = 56.0
  /// The longest a line of a single column runs, in ems of its type.
  public static let measure = 36.0

  /// The colors of a page, as `#RRGGBB`, for light or dark.
  public struct Paint: Hashable, Sendable {
    public let paper: String
    public let ink: String
    public let muted: String
    public let well: String
    public let dark: Bool

    public init(paper: String, ink: String, muted: String, well: String, dark: Bool) {
      self.paper = paper
      self.ink = ink
      self.muted = muted
      self.well = well
      self.dark = dark
    }
  }

  /// A page `width` wide, in `face` at `size` with `lineHeight`, in a reader's own paint, shaped as `flow` asks.
  /// A single column keeps at least `margin` beside its text and never runs longer than `measure`.
  public init(
    paint: Paint, face: String, size: Int, lineHeight: Double, width: Double, margin single: Double = 48,
    flow: BookFlow = .auto
  ) {
    let shape: Shape =
      switch flow {
      case .scroll: .scroll
      case .onePage: .pages(columns: 1)
      case .auto: .pages(columns: width >= Self.twoPagesFrom ? 2 : 1)
      }
    let margin =
      shape == .pages(columns: 2) ? 72 : max(single, ((width - Double(size) * Self.measure) / 2).rounded(.down))
    self.shape = shape
    self.margin = margin
    self.width = width
    let body =
      switch shape {
      case .pages(let columns):
        """
        height: calc(100vh - \(Self.top * 2)px) !important; padding: \(Self.top)px \(margin)px !important;
          box-sizing: content-box !important; column-count: \(columns) !important; column-gap: \(margin * 2)px !important;
          column-fill: auto !important;
        """
      case .scroll:
        """
        position: fixed !important; top: \(Self.top)px; bottom: \(Self.top)px; left: 0; right: 0;
          padding: 0 \(margin)px !important; box-sizing: border-box !important; overflow-x: hidden !important;
          overflow-y: auto !important;
        """
      }
    css = """
        :root { color-scheme: \(paint.dark ? "dark" : "light"); }
        html { height: 100vh; overflow: hidden; background: \(paint.paper) !important; }
        body { background: \(paint.paper) !important; color: \(paint.ink) !important; margin: 0 !important;
          \(body) font-size: \(size)px !important;
          line-height: \(lineHeight) !important; -webkit-font-smoothing: antialiased;
          hanging-punctuation: allow-end; overflow-wrap: break-word; }
        body * { background: transparent !important; color: inherit !important; border-color: \(paint.muted)55 !important;
          max-width: 100%; }
        body, body * { font-family: \(face) !important; }
        p { margin: 0 0 0.6em 0 !important; }
        :lang(zh) p, :lang(ja) p { text-align: justify !important; text-indent: 2em; }
        h1, h2, h3, h4, h5, h6 { font-weight: 600 !important; line-height: 1.35 !important; margin: 1.2em 0 0.8em !important;
          text-indent: 0 !important; break-after: avoid; }
        h1 { font-size: 1.6em !important; } h2 { font-size: 1.35em !important; } h3 { font-size: 1.15em !important; }
        img, svg { max-width: 100% !important; max-height: calc(100vh - \(Self.top * 2 + 8)px) !important;
          height: auto !important; object-fit: contain; break-inside: avoid; }
        img { background: #FCFBF8 !important; border-radius: 3px; }
        pre, code, kbd, tt, pre * { font-family: ui-monospace, "SF Mono", Menlo, monospace !important; }
        pre, code, kbd, tt { font-size: 0.82em !important; }
        pre { background: \(paint.well) !important; padding: 12px 14px !important; border-radius: 8px; white-space: pre-wrap;
          text-indent: 0 !important; line-height: 1.5 !important; }
        table { border-collapse: collapse; break-inside: avoid; }
        th, td { padding: 4px 8px; text-indent: 0 !important; }
        blockquote { margin: 1em 0 !important; padding-left: 1em !important; border-left: 2px solid \(paint.muted)88 !important; }
        a { color: inherit !important; text-decoration-color: \(paint.muted) !important; }
        sup, sub { line-height: 0 !important; }
        hr { border: 0 !important; border-top: 1px solid \(paint.muted)66 !important; }
      """
  }

  public var scrolls: Bool { shape == .scroll }
}
