import AppKit
import LociModel
import SwiftUI
import UniformTypeIdentifiers

/// The top of the import panel: the cover, the title in the serif, and the channel and length. While the link
/// is being read, shimmering placeholders stand in their places.
struct ImportHeader: View {
  @Environment(\.locale) private var locale
  let pending: PendingImport
  let reading: ImportSheet.Reading

  var body: some View {
    HStack(alignment: .center, spacing: 14) {
      art
        .frame(width: Size.importCover.width, height: Size.importCover.height)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
          RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(
            Palette.lineStrong, lineWidth: Size.hairline)
        }
        .background {
          SoftShadow(shape: RoundedRectangle(cornerRadius: 9, style: .continuous), opacity: 0.1, radius: 6, y: 3)
        }
      VStack(alignment: .leading, spacing: 7) {
        if let heading {
          heading
            .foregroundStyle(Palette.ink)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .transition(.opacity)
          if !details.isEmpty { meta.transition(.opacity) }
        } else {
          Shimmer().frame(height: 18).frame(maxWidth: .infinity)
          Shimmer().frame(width: 180, height: 18)
          Shimmer().frame(width: 110, height: 12).padding(.top, 2)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var heading: Text? {
    let face = Serif.Face(size: 18, weight: .semibold)
    if case .files(let files) = pending, files.count > 1 {
      return Text(serif: localized(.loci("import.files \(files.count)")), face)
    }
    if case .links(let links) = pending {
      return Text(serif: localized(.loci("import.videos \(links.count)")), face)
    }
    return title.map { Text(serif: $0, face) }
  }

  private func localized(_ resource: LocalizedStringResource) -> String {
    var resource = resource
    resource.locale = locale
    return String(localized: resource)
  }

  private var title: String? {
    switch (pending, reading) {
    case (.files(let files), _):
      files.first?.deletingPathExtension().lastPathComponent
    case (_, .media(let media)): media.title
    case (_, .saved(let item)): item.title
    case (.link(let url), .unread): url.host().map { $0.replacing(/^www\./, with: "") } ?? url.absoluteString
    case (.link, .waiting), (.links, _): nil
    }
  }

  @ViewBuilder private var meta: some View {
    HStack(spacing: 6) {
      Image(systemName: Symbols.kind(kind)).font(.system(size: 11))
      Text(verbatim: details.joined(separator: " · "))
    }
    .font(Typography.clock)
    .foregroundStyle(Palette.inkMuted)
    .lineLimit(1)
  }

  private var kind: ItemKind {
    switch (pending, reading) {
    case (_, .media(let media)): media.isAudio ? .audio : .video
    case (_, .saved(let item)): ItemKind(item.kind)
    case (.files(let files), _): files.allSatisfy(Self.isAudio) ? .audio : .video
    case (.link(let url), _): LinkKind(url) == .audio ? .audio : .video
    case (.links, _): .video
    }
  }

  private var details: [String] {
    switch (pending, reading) {
    case (_, .media(let media)):
      [media.site, media.duration.map(MediaTime.text)].compactMap { $0 }
    case (_, .saved(let item)):
      [item.site, Self.length(of: item).map(MediaTime.text)].compactMap { $0 }
    case (.files(let files), _):
      [files.count == 1 ? files[0].pathExtension.uppercased() : nil, Self.size(of: files).map(SpeechModel.bytes)]
        .compactMap { $0 }
    case (.link(let url), _):
      [url.absoluteString]
    case (.links(let links), _):
      [Set(links.compactMap { $0.host()?.replacing(/^www\./, with: "") }).sorted().joined(separator: ", ")]
    }
  }

  @ViewBuilder private var art: some View {
    switch reading {
    case .media(let media):
      if let data = media.cover {
        DecodedImportArt(data: data, square: media.isAudio, fallbackSymbol: Symbols.kind(kind))
      } else {
        placeholder(Symbols.kind(kind))
      }
    case .saved(let item):
      Cover(item: item, corner: 9, edge: Size.importCover.width)
    case .waiting:
      switch pending {
      case .files: placeholder(Symbols.recognizing)
      case .links: placeholder(Symbols.kind(.video))
      case .link: Shimmer()
      }
    case .unread:
      placeholder(Symbols.kind(kind))
    }
  }

  private func placeholder(_ symbol: String) -> some View {
    Rectangle().fill(Palette.coverBackdrop)
      .overlay {
        Image(systemName: symbol).font(.system(size: 26, weight: .light)).foregroundStyle(Palette.inkFaint)
      }
  }

  static func length(of item: Item) -> Duration? {
    switch item.kind {
    case .video(let duration), .audio(let duration): duration
    case .article, .paper, .repository, .book: nil
    }
  }

  static func isAudio(_ file: URL) -> Bool {
    UTType(filenameExtension: file.pathExtension)?.conforms(to: .audio) == true
  }

  /// `nil` when none of the files can be measured.
  static func size(of files: [URL]) -> Int64? {
    let sizes = files.compactMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }
    return sizes.isEmpty ? nil : Int64(sizes.reduce(0, +))
  }
}

/// Decodes probed cover bytes and color wash off the main actor once per payload.
private struct DecodedImportArt: View {
  let data: Data
  let square: Bool
  let fallbackSymbol: String
  @State private var decoded: CoverPicture?

  var body: some View {
    Group {
      if let decoded {
        CoverArt(picture: decoded, square: square)
      } else {
        Rectangle().fill(Palette.coverBackdrop)
          .overlay {
            Image(systemName: fallbackSymbol).font(.system(size: 26, weight: .light)).foregroundStyle(Palette.inkFaint)
          }
      }
    }
    .task(id: data) {
      let picture = await Covers.decodePicture(data, pixels: 256)
      if !Task.isCancelled { decoded = picture }
    }
  }
}

/// A picture read with the link: a video's frame fills the box; an episode's square art sits on a blurred
/// wash of itself.
private struct CoverArt: View {
  let picture: CoverPicture
  let square: Bool

  var body: some View {
    let image = picture.image
    if square {
      GeometryReader { frame in
        ZStack {
          if let wash = picture.wash {
            Image(nsImage: wash).resizable().scaledToFill()
              .frame(width: frame.size.width, height: frame.size.height)
          } else {
            Image(nsImage: image).resizable().scaledToFill()
              .frame(width: frame.size.width * 1.65, height: frame.size.height * 1.65)
              .blur(radius: 24).saturation(1.3).brightness(-0.14)
          }
          Image(nsImage: image).resizable().scaledToFill()
            .frame(width: frame.size.height * 0.84, height: frame.size.height * 0.84)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .background {
              SoftShadow(shape: RoundedRectangle(cornerRadius: 4, style: .continuous), opacity: 0.35, radius: 5, y: 2)
            }
        }
        .frame(width: frame.size.width, height: frame.size.height)
      }
    } else {
      Image(nsImage: image).resizable().scaledToFill()
    }
  }
}

/// A placeholder with light passing over it, for something still being read.
struct Shimmer: View {
  @Environment(\.reducesMotion) private var reduceMotion
  @Environment(\.controlActiveState) private var activeState
  @Environment(\.pageCovered) private var pageCovered

  var body: some View {
    TimelineView(
      .animation(
        minimumInterval: 1.0 / 30.0, paused: reduceMotion || activeState == .inactive || pageCovered)
    ) { context in
      let phase =
        reduceMotion ? 0.35 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
      RoundedRectangle(cornerRadius: 6, style: .continuous)
        .fill(
          LinearGradient(
            stops: [
              .init(color: Palette.fill, location: 0), .init(color: Palette.fillStrong, location: 0.5),
              .init(color: Palette.fill, location: 1),
            ],
            startPoint: UnitPoint(x: -1 + phase * 3, y: 0.5), endPoint: UnitPoint(x: phase * 3, y: 0.5))
        )
    }
  }
}

/// The line in the import panel for why something is taken in, italic for Latin text and upright for CJK.
struct WhyField: View {
  @Environment(\.locale) private var locale
  @Binding var text: String

  var body: some View {
    let prompt = Text(.loci("import.why"))
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      Image(systemName: Symbols.why)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(text.isEmpty ? Palette.inkFaint : Palette.ink)
      TextField(text: $text, prompt: prompt.foregroundStyle(Palette.inkFaint), axis: .vertical) { prompt }
        .textFieldStyle(.plain)
        .font(usesItalic ? .system(size: 14, design: .serif).italic() : .system(size: 14, design: .serif))
        .foregroundStyle(Palette.ink)
        .lineLimit(1...3)
    }
    .padding(.horizontal, Spacing.s)
    .padding(.vertical, 9)
    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.fill))
    .overlay {
      RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.line, lineWidth: Size.hairline)
    }
  }

  private var usesItalic: Bool {
    if let code = locale.language.languageCode?.identifier, ["zh", "ja", "ko"].contains(code) { return false }
    return !text.unicodeScalars.contains(where: Serif.isCJK)
  }
}
