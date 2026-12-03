import LociGlance
import LociReaderKit
import SwiftUI

/// How the reading type is set, for articles and books alike: its size and the room between its lines. Kept on
/// this phone as one setting; light or dark follows the system.
struct ReadingLook: Hashable, RawRepresentable {
  static let key = "reader.look"
  static let sizes = 15...24
  static let standard = ReadingLook(size: 18, spacing: .normal)
  /// The locale Aa's symbols are drawn in, so they show Latin letters in every language.
  static let glyphs = Locale(identifier: "en")

  var size: Int {
    didSet { size = min(max(size, Self.sizes.lowerBound), Self.sizes.upperBound) }
  }
  var spacing: Spacing

  init(size: Int, spacing: Spacing) {
    self.size = min(max(size, Self.sizes.lowerBound), Self.sizes.upperBound)
    self.spacing = spacing
  }

  init?(rawValue: String) {
    let parts = rawValue.split(separator: " ")
    guard parts.count == 2, let size = Int(parts[0]), let spacing = Spacing(rawValue: String(parts[1])) else {
      return nil
    }
    self.init(size: size, spacing: spacing)
  }

  var rawValue: String { "\(size) \(spacing.rawValue)" }

  enum Spacing: String, CaseIterable {
    case tight, normal, loose

    /// The room between an article's lines, as a share of the type's size.
    var gap: CGFloat {
      switch self {
      case .tight: 0.25
      case .normal: 4.0 / 9
      case .loose: 0.7
      }
    }

    /// A book's line height, as CSS reads it.
    var lineHeight: Double {
      switch self {
      case .tight: 1.55
      case .normal: 1.75
      case .loose: 2.0
      }
    }

    var name: LocalizedStringResource {
      switch self {
      case .tight: .mobile("reader.spacingTight")
      case .normal: .mobile("reader.spacingNormal")
      case .loose: .mobile("reader.spacingLoose")
      }
    }
  }

  /// How much larger than the standard the type is, for the headings that go with it.
  var scale: CGFloat { CGFloat(size) / CGFloat(Self.standard.size) }

  var lineSpacing: CGFloat { (CGFloat(size) * spacing.gap).rounded() }

  func book(paint: BookPageStyle.Paint, width: CGFloat) -> BookPageStyle {
    BookPageStyle(
      paint: paint, face: #"ui-serif, "Songti SC", serif"#, size: size, lineHeight: spacing.lineHeight,
      width: width, margin: 24)
  }
}

/// Aa: the size of the reading type, a step at a time, and how far apart its lines run.
struct LookPanel: View {
  @Binding var look: ReadingLook

  var body: some View {
    VStack(spacing: 18) {
      HStack(spacing: 0) {
        step(symbol: "textformat.size.smaller", label: .mobile("reader.smaller"), by: -1)
          .disabled(look.size <= ReadingLook.sizes.lowerBound)
        Text(verbatim: "\(look.size)")
          .font(Typeface.mono)
          .foregroundStyle(Ink.ink)
          .contentTransition(.numericText())
          .frame(maxWidth: .infinity)
        step(symbol: "textformat.size.larger", label: .mobile("reader.larger"), by: 1)
          .disabled(look.size >= ReadingLook.sizes.upperBound)
      }
      .frame(height: Metrics.chrome)
      .nestFace()
      Picker(selection: $look.spacing) {
        ForEach(ReadingLook.Spacing.allCases, id: \.self) { Text($0.name).tag($0) }
      } label: {
        Text(.mobile("reader.spacing"))
      }
      .pickerStyle(.segmented)
    }
    .padding(.horizontal, Metrics.gutter + 4)
    .padding(.top, 28)
    .padding(.bottom, 12)
    .frame(maxHeight: .infinity, alignment: .top)
    .animation(.snappy, value: look)
  }

  private func step(symbol: String, label: LocalizedStringResource, by change: Int) -> some View {
    Button {
      look.size += change
    } label: {
      Image(systemName: symbol)
        .font(.system(size: 19))
        .foregroundStyle(Ink.ink)
        .environment(\.locale, ReadingLook.glyphs)
        .frame(width: 72, height: Metrics.chrome)
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(label))
  }
}
