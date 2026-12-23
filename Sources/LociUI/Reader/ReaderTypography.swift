import SwiftUI

/// Whether the article reader sets body text in the serif or sans-serif face.
enum ReaderTypeface: String, CaseIterable {
  case serif, sans

  static let key = "readerTypeface"

  var name: LocalizedStringResource {
    switch self {
    case .serif: .loci("reader.typefaceSerif")
    case .sans: .loci("reader.typefaceSans")
    }
  }
}

/// Persistent article reader typography preferences (font size, line width, and typeface).
enum ReaderTypography {
  static let fontSizeKey = "readerFontSize"
  static let defaultSize = 17
  static let sizes = 15...22
}

/// Top-right `Aa` button and popover for adjusting article font size, typeface, and reading width in place.
struct ReaderTypographyButton: View {
  @Binding var fontSize: Int
  @Binding var typeface: ReaderTypeface
  @Binding var readingWidth: ReadingWidth
  @State private var showing = false
  @State private var hovering = false

  var body: some View {
    Button {
      showing.toggle()
    } label: {
      Image(systemName: Symbols.textSize)
        .environment(\.locale, Symbols.latinGlyphs)
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(showing || hovering ? Palette.ink : Palette.inkMuted)
        .frame(width: Size.iconButton, height: Size.iconButton)
        .background(RoundedRectangle(cornerRadius: Radius.row).fill(hovering || showing ? Palette.fillStrong : .clear))
        .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
    .onHover { hovering = $0 }
    .help(Text(.loci("reader.typography")))
    .accessibilityLabel(Text(.loci("reader.typography")))
    .popover(isPresented: $showing, arrowEdge: .bottom) {
      ReaderTypographyForm(fontSize: $fontSize, typeface: $typeface, readingWidth: $readingWidth)
    }
  }
}

/// Popover form for article font size, typeface, and measure, matching the design language of `CapsulePicker`.
struct ReaderTypographyForm: View {
  @Binding var fontSize: Int
  @Binding var typeface: ReaderTypeface
  @Binding var readingWidth: ReadingWidth

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.s) {
      HStack(spacing: Spacing.s) {
        IconButton(symbol: Symbols.textSmaller, title: .loci("book.smaller"), glyphLocale: Symbols.latinGlyphs) {
          fontSize = max(ReaderTypography.sizes.lowerBound, fontSize - 1)
        }
        .disabled(fontSize <= ReaderTypography.sizes.lowerBound)
        Text(verbatim: "\(fontSize) pt")
          .font(Typography.body.monospacedDigit())
          .foregroundStyle(Palette.ink)
          .frame(maxWidth: .infinity)
        IconButton(symbol: Symbols.textLarger, title: .loci("book.larger"), glyphLocale: Symbols.latinGlyphs) {
          fontSize = min(ReaderTypography.sizes.upperBound, fontSize + 1)
        }
        .disabled(fontSize >= ReaderTypography.sizes.upperBound)
      }
      CapsulePicker(
        selection: $typeface,
        options: ReaderTypeface.allCases.map { ($0, $0.name) },
        compact: true
      )
      .frame(maxWidth: .infinity)
      CapsulePicker(
        selection: $readingWidth,
        options: ReadingWidth.allCases.map { ($0, $0.name) },
        compact: true
      )
      .frame(maxWidth: .infinity)
    }
    .padding(Spacing.m)
    .frame(width: 236)
  }
}

/// Top-right glass action capsule over an article: key-points switch, typography, tidy, and translate.
struct ContentReaderCorner: View {
  let hasPoints: Bool
  let showTypography: Bool
  let tidiness: ArticleTidiness?
  let language: ArticleLanguage?
  @Binding var onlyKeyPoints: Bool
  @Binding var fontSize: Int
  @Binding var typeface: ReaderTypeface
  @Binding var readingWidth: ReadingWidth
  @Binding var mode: SubtitleMode
  @Binding var order: SubtitleStyle.BilingualOrder
  let panelOpen: Bool
  let tidy: () -> Void
  let translate: () -> Void
  let pause: () -> Void
  let resume: () -> Void
  let cancel: () -> Void

  var body: some View {
    let hasControls =
      hasPoints || showTypography || (tidiness != nil && !onlyKeyPoints) || (language != nil && !onlyKeyPoints)
    if hasControls {
      HStack(spacing: Spacing.xxs) {
        if hasPoints { OnlyKeyPointsButton(on: $onlyKeyPoints) }
        if showTypography {
          ReaderTypographyButton(fontSize: $fontSize, typeface: $typeface, readingWidth: $readingWidth)
        }
        if let tidiness, !onlyKeyPoints {
          TidyButton(
            progress: tidiness.progress, translating: language?.running ?? false, tidy: tidy, pause: pause,
            resume: resume, cancel: cancel
          )
        }
        if let language, !onlyKeyPoints {
          TranslateButton(
            language: language, mode: $mode, order: $order, translate: translate, pause: pause, resume: resume,
            cancel: cancel
          )
          .disabled(tidiness?.running ?? false)
        }
      }
      .padding(3)
      .solidGlass(in: Capsule(style: .circular))
      .padding(.top, 11)
      .padding(.trailing, panelOpen ? Spacing.s : Spacing.s * 2 + Size.iconButton)
    }
  }
}
