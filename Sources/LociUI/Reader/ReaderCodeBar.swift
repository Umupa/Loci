import AppKit
import SwiftUI

/// Metadata stored on a code block range in `ReadingText` so hovering can show its language badge and copy action.
struct ReaderCodeBlock: Equatable {
  let language: String?
  let code: String
  let range: NSRange
}

/// Where a code block currently sits in `ReaderTextView` coordinates.
struct ReaderCodeSpot: Equatable {
  let block: ReaderCodeBlock
  let frame: CGRect
}

/// Compact floating pill at the top-right corner of a hovered code block: optional language badge and one-click copy.
struct ReaderCodeBar: View {
  let language: String?
  let copy: () -> Void
  @State private var copied = false
  @State private var hovering = false

  var body: some View {
    HStack(spacing: Spacing.xxs) {
      if let language, !language.isEmpty {
        Text(verbatim: language)
          .font(.system(size: 11, weight: .medium, design: .monospaced))
          .foregroundStyle(Palette.inkMuted)
          .padding(.leading, Spacing.xs)
      }
      Button {
        copy()
        withAnimation(Motion.quick) { copied = true }
        Task {
          try? await Task.sleep(for: .seconds(1.8))
          withAnimation(Motion.quick) { copied = false }
        }
      } label: {
        HStack(spacing: 4) {
          Image(systemName: copied ? Symbols.done : Symbols.copy)
            .font(.system(size: 11, weight: .medium))
          Text(copied ? .loci("reader.copied") : .loci("note.copy"))
            .font(.system(size: 11.5, weight: .medium))
        }
        .foregroundStyle(copied ? Palette.accent : hovering ? Palette.ink : Palette.inkMuted)
        .padding(.horizontal, Spacing.xs)
        .frame(height: 24)
        .background(
          RoundedRectangle(cornerRadius: Radius.row - 2, style: .continuous)
            .fill(hovering ? Palette.fillStrong : .clear)
        )
        .contentShape(Rectangle())
      }
      .buttonStyle(PressStyle())
      .onHover { hovering = $0 }
    }
    .padding(2)
    .solidGlass(in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
    .fixedSize()
  }
}

/// Hosts `ReaderCodeBar` inside `ReaderTextView` over whichever code block the pointer hovers.
@MainActor
final class CodeToolsHost {
  private var shown: (spot: ReaderCodeSpot, view: NSView)?
  private static let inset: CGFloat = 8

  func show(_ spot: ReaderCodeSpot, in textView: ReaderTextView, locale: Locale) {
    if shown?.spot.block == spot.block { return }
    hide()
    let code = spot.block.code
    let bar = ReaderCodeBar(language: spot.block.language) {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(code, forType: .string)
    }
    let view = NSHostingView(rootView: bar.environment(\.locale, locale))
    view.sizingOptions = [.intrinsicContentSize]
    let size = view.fittingSize
    view.frame = CGRect(
      x: max(spot.frame.minX + Self.inset, spot.frame.maxX - Self.inset - size.width),
      y: spot.frame.minY + Self.inset,
      width: size.width, height: size.height)
    textView.addSubview(view)
    shown = (spot, view)
  }

  func hide() {
    shown?.view.removeFromSuperview()
    shown = nil
  }
}
