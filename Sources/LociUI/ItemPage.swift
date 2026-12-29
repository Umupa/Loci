import AppKit
import ImageIO
import LociModel
import SwiftUI

/// An item, read the way its kind is read: an article as text, a paper as its PDF, a video or podcast with
/// its player.
struct ItemScreen: View {
  @Environment(\.itemPages) private var itemPages
  let destination: Page
  @State private var feed: Feed<ItemPage>?

  var body: some View {
    if let item = destination.itemID {
      screen(for: item)
        .subscribing(OneItem(item: item), into: $feed)
        .onChange(of: feed?.value) { _, latest in
          if let latest { itemPages?.rememberPage(latest) }
        }
    } else {
      Palette.canvas
    }
  }

  @ViewBuilder private func screen(for itemID: EntityID) -> some View {
    if let page = feed?.value ?? itemPages?.page(for: itemID) {
      switch page.item.kind {
      case .video, .audio:
        MediaScreen(item: page.item, initialTime: destination.locator?.time?.start).id(page.item.id)
      case .paper: PaperScreen(page: page)
      case .book: BookScreen(item: page.item).id(page.item.id)
      case .article, .repository: ItemView(page: page, openingQuote: destination.locator?.quote)
      }
    } else if let known = itemPages?.item(for: itemID) {
      switch known.kind {
      case .video, .audio:
        MediaScreen(item: known, initialTime: destination.locator?.time?.start).id(known.id)
      case .book:
        BookScreen(item: known).id(known.id)
      case .paper, .article, .repository:
        Palette.canvas
      }
    } else {
      Palette.canvas
    }
  }
}

/// An item's text, with its byline under the title and its pictures, and its side panel beside it.
struct ItemView: View {
  @Environment(\.host) private var host
  @Environment(\.itemPages) private var itemPages
  @Environment(\.peekLink) private var peekLink
  @Environment(\.openPage) private var openPage
  @Environment(\.takeIn) private var takeIn
  @Environment(\.changesAllowed) private var changesAllowed
  let page: ItemPage
  let openingQuote: TextQuote?
  @State private var images: [String: NSImage] = [:]
  @State private var job: Feed<Job?>?
  @State private var itemFollow: ItemFollow?
  @State private var openedWhileFetching = false

  private var resolvedImages: [String: NSImage] {
    guard let cached = itemPages?.images(for: page.item.id), !cached.isEmpty else { return images }
    if images.isEmpty { return cached }
    return cached.merging(images) { _, fresh in fresh }
  }

  var body: some View {
    let activeImages = resolvedImages
    let offeredFollow = itemFollow.flatMap { $0.following != nil || changesAllowed ? $0 : nil }
    Group {
      if let text = page.text {
        ContentReader(
          content: .item(page.item.id), item: page.item, title: page.item.title, markdown: text,
          byline: Byline.of(page.item, follow: offeredFollow),
          images: activeImages,
          serif: true, pane: .itemPanel,
          language: page.translatable
            ? ArticleLanguage(translation: page.translation, progress: page.translating) : nil,
          tidiness: page.item.kind == .article ? ArticleTidiness(progress: page.tidying) : nil,
          openingQuote: openingQuote,
          placeholder: openedWhileFetching ? FetchingItem(item: page.item, job: nil) : nil,
          showsProgress: true
        )
        .environment(
          \.peekLink,
          PeekLink { url in
            if let offeredFollow, url == offeredFollow.link {
              if let followed = offeredFollow.following {
                openPage(.follow(followed))
              } else {
                takeIn?.follow(offeredFollow.link)
              }
            } else {
              peekLink?(url)
            }
          })
      } else {
        FetchingItem(item: page.item, job: job?.value ?? nil)
          .onAppear { openedWhileFetching = true }
      }
    }
    .subscribing(ItemJob(item: page.item.id), into: $job)
    .task(id: page.text) { await loadImages() }
    .task(id: page.item.id) { itemFollow = (try? await host.run(FollowOfItem(page.item.id))) ?? nil }
  }

  private static let imageConcurrency = 6
  private static let maxImagePixels = 1440

  /// Reads the pictures the article keeps beside it with bounded concurrency and downsamples them to the
  /// reading column width before replacing the document.
  private func loadImages() async {
    guard let text = page.text else { return }
    let currentImages = resolvedImages
    var names: [String] = []
    var seen: Set<String> = []
    for match in text.matches(of: /!\[[^\]]*\]\((images\/[^)\s]+)\)/) {
      let name = String(match.1)
      if currentImages[name] == nil, seen.insert(name).inserted { names.append(name) }
    }
    guard !names.isEmpty else { return }
    let itemID = page.item.id
    let host = host
    let loaded = await withTaskGroup(of: (String, NSImage?).self, returning: [String: NSImage].self) { group in
      var nextIndex = 0
      func startNext() {
        guard nextIndex < names.count else { return }
        let name = names[nextIndex]
        nextIndex += 1
        group.addTask {
          guard let data = try? await host.run(ReadItemImage(item: itemID, name: name)) else { return (name, nil) }
          return (name, await Self.decodeImage(data, maxPixels: Self.maxImagePixels))
        }
      }
      for _ in 0..<min(Self.imageConcurrency, names.count) { startNext() }
      var result: [String: NSImage] = [:]
      for await (name, image) in group {
        if let image { result[name] = image }
        startNext()
      }
      return result
    }
    guard !Task.isCancelled, !loaded.isEmpty else { return }
    images.merge(loaded) { _, new in new }
    itemPages?.rememberImages(loaded, for: itemID)
  }

  @concurrent
  static func decodeImage(_ data: Data, maxPixels: Int = 1440) async -> NSImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return NSImage(data: data) }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixels,
    ]
    guard
      let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        ?? CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return NSImage(data: data) }
    let scale: CGFloat = cgImage.width > 720 ? 2 : 1
    return NSImage(
      cgImage: cgImage, size: NSSize(width: CGFloat(cgImage.width) / scale, height: CGFloat(cgImage.height) / scale))
  }
}

/// An item whose text has not arrived: what is happening to it, or what would fix it.
struct FetchingItem: View {
  @Environment(\.host) private var host
  @Environment(\.changesAllowed) private var changesAllowed
  @Environment(\.openPlace) private var openPlace
  @Environment(\.browser) private var browser
  @Environment(\.showFailure) private var showFailure
  @AppStorage(ReadingWidth.key) private var readingWidth = ReadingWidth.comfortable
  let item: Item
  let job: Job?

  var body: some View {
    Group {
      if item.kind == .article {
        GeometryReader { frame in
          ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s) {
              Text(serif: item.title, Serif.Face(size: ReadingStyle.articleTitleSize, weight: .semibold))
                .foregroundStyle(Palette.ink)
              if let source = item.site ?? item.source?.host()?.replacing(/^www\./, with: "") {
                Text(verbatim: source).font(Typography.figures).foregroundStyle(Palette.inkMuted)
              }
              if case .action(_, let problem) = JobLine(job) {
                details
                if problem != nil, let source = item.source {
                  Link(destination: source) { Text(.loci("job.openInBrowser")) }
                    .buttonStyle(PushStyle())
                }
              } else {
                skeleton
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, readingWidth.margin(in: frame.size.width))
            .padding(.vertical, Size.readingTop)
          }
        }
      } else {
        VStack(spacing: Spacing.s) {
          Text(serif: item.title, Typography.mediaTitle)
            .foregroundStyle(Palette.ink)
            .multilineTextAlignment(.center)
          details
        }
        .padding(Spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .background(Palette.canvas)
  }

  private var details: some View {
    JobDetail(line: JobLine(job)) { fix in
      JobFixes(
        host: host, openPlace: openPlace, browser: browser, failed: showFailure, changesAllowed: changesAllowed
      ).apply(fix, to: item)
    }
  }

  private var skeleton: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      HStack(spacing: Spacing.xs) {
        ProgressView().controlSize(.mini)
        Text(.loci("article.fetching"))
          .font(Typography.caption)
          .foregroundStyle(Palette.inkMuted)
      }
      VStack(alignment: .leading, spacing: 13) {
        ForEach([1.0, 0.93, 0.59, 0.98, 0.87, 0.68], id: \.self) { width in
          GeometryReader { line in
            Shimmer()
              .clipShape(Capsule())
              .frame(width: line.size.width * width)
          }
          .frame(height: 8)
        }
      }
      .accessibilityHidden(true)
    }
    .padding(.top, Spacing.l)
  }
}

/// The line under an article's title: its authors, then site and date, then a link to the
/// original; below it, why the reader took it in, in the serif's italic.
enum Byline {
  static func of(_ item: Item, follow: ItemFollow? = nil) -> NSAttributedString? {
    let line = NSMutableAttributedString()
    let small = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .regular)
    let muted: [NSAttributedString.Key: Any] = [.font: small, .foregroundColor: Tones.inkMuted]
    func separate() {
      if line.length > 0 { line.append(NSAttributedString(string: " · ", attributes: muted)) }
    }
    if !item.authors.isEmpty {
      line.append(
        NSAttributedString(
          string: item.authors.joined(separator: ", "),
          attributes: [.font: NSFont.systemFont(ofSize: 12.5), .foregroundColor: Tones.inkMuted]))
    }
    let place = item.site ?? item.source?.host()?.replacing(/^www\./, with: "")
    if let place {
      separate()
      line.append(NSAttributedString(string: place, attributes: muted))
    }
    if let published = item.published {
      separate()
      line.append(
        NSAttributedString(string: published.date.formatted(.iso8601.year().month().day()), attributes: muted))
    }
    if let source = item.source,
      let symbol = NSImage(systemSymbolName: Symbols.external, accessibilityDescription: nil)?
        .withSymbolConfiguration(
          .init(pointSize: 12, weight: .regular).applying(.init(hierarchicalColor: Tones.inkMuted)))
    {
      let attachment = NSTextAttachment()
      attachment.image = symbol
      attachment.bounds = CGRect(x: 0, y: -2, width: symbol.size.width, height: symbol.size.height)
      line.append(NSAttributedString(string: "  ", attributes: muted))
      let link = NSMutableAttributedString(attachment: attachment)
      link.addAttribute(.link, value: source, range: link.fullRange)
      line.append(link)
    }
    if let follow,
      let symbol = NSImage(systemSymbolName: Symbols.rss, accessibilityDescription: nil)?
        .withSymbolConfiguration(
          .init(pointSize: 12, weight: .regular)
            .applying(.init(hierarchicalColor: follow.following != nil ? Tones.ink : Tones.inkMuted)))
    {
      let attachment = NSTextAttachment()
      attachment.image = symbol
      attachment.bounds = CGRect(x: 0, y: -2, width: symbol.size.width, height: symbol.size.height)
      line.append(NSAttributedString(string: "  ", attributes: muted))
      let link = NSMutableAttributedString(attachment: attachment)
      link.addAttribute(.link, value: follow.link, range: link.fullRange)
      line.append(link)
    }
    if let why = item.why {
      let serif = NSFont.serif(ofSize: 14.5)
      let italic = NSFont(descriptor: serif.fontDescriptor.withSymbolicTraits(.italic), size: 14.5) ?? serif
      line.append(
        NSAttributedString(
          string: (line.length > 0 ? "\n" : "") + why, attributes: [.font: italic, .foregroundColor: Tones.inkMuted]))
    }
    return line.length > 0 ? line : nil
  }
}
