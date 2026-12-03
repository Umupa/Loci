import LociGlance
import LociModel
import LociReaderKit
import SwiftUI

#if canImport(UIKit)
  import UIKit
  import WebKit
#endif

/// A book turned a page at a time, as on the Mac and with the Mac's own reader: a tap on the right of the page or
/// a swipe to the left turns forward, the left the other way, and a tap in the middle brings the bars with the
/// contents, the place in the whole book and Aa. Where the reader is is kept on the Mac as a place in the book, so
/// either picks up where the other left off.
struct BookPages: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.host) private var host
  @Environment(\.mac) private var mac
  @Environment(\.colorScheme) private var scheme
  @Environment(\.readerStart) private var opening
  @AppStorage(ReadingLook.key) private var look = ReadingLook.standard
  let item: Item
  let start: Locator?
  @State private var reader: BookReader?
  @State private var saving: Task<Void, Never>?
  @State private var unreachable: Unreachable?
  @State private var chrome = ReaderChrome()
  @State private var contentsOpen = false
  @State private var lookOpen = false

  var body: some View {
    GeometryReader { proxy in
      ZStack(alignment: .top) {
        Backdrop()
        if let reader {
          PageView(reader: reader)
            .gesture(turning(width: proxy.size.width))
        } else {
          ReaderNote(unreachable: unreachable)
        }
        ReaderBars(chrome: chrome, title: item.title, back: { shell.reading = nil }, foot: reader.map(foot))
      }
      .sheet(isPresented: $contentsOpen) {
        if let reader {
          BookContentsSheet(reader: reader) { entry in
            contentsOpen = false
            chrome.moved()
            Task { await reader.show(entry) }
          }
          .presentationDetents([.medium, .large])
          .presentationDragIndicator(.visible)
        }
      }
      .sheet(isPresented: $lookOpen) {
        LookPanel(look: $look)
          .presentationDetents([.height(164)])
          .presentationDragIndicator(.visible)
      }
      .task(id: item.id) { await begin(width: proxy.size.width) }
      .onChange(of: reader?.share, initial: true) { _, share in chrome.share = share?.value ?? 0 }
      .onChange(of: scheme) { Task { await reader?.relayout(style(width: proxy.size.width)) } }
      .onChange(of: look) { Task { await reader?.relayout(style(width: proxy.size.width)) } }
      .onChange(of: proxy.size.width) { _, width in Task { await reader?.relayout(style(width: width)) } }
    }
  }

  private func foot(_ reader: BookReader) -> ReaderBars.Foot {
    ReaderBars.Foot(
      contents: { contentsOpen = true },
      look: { lookOpen = true },
      preview: { reader.contents.title(at: Fraction($0)) },
      jump: { share in Task { await reader.show(share: Fraction(share)) } })
  }

  /// A tap on either side turns that way and one in the middle brings the bars; a swipe turns against it.
  private func turning(width: CGFloat) -> some Gesture {
    DragGesture(minimumDistance: 0).onEnded { value in
      let moved = value.translation.width
      let step: Int
      if abs(moved) > 40 {
        chrome.moved()
        step = moved < 0 ? 1 : -1
      } else if abs(moved) < 8 {
        step = chrome.tap(at: value.location.x, in: width, turns: true)
      } else {
        step = 0
      }
      guard step != 0 else { return }
      Task { await reader?.turn(step) }
    }
  }

  /// A chapter is laid out at the phone's own width, not a desktop browser's.
  private static func fitToScreen(_ reader: BookReader) {
    #if canImport(UIKit)
      let script = """
        var meta = document.createElement('meta');
        meta.name = 'viewport';
        meta.content = 'width=device-width, initial-scale=1, maximum-scale=1';
        document.head.appendChild(meta);
        """
      reader.webView.configuration.userContentController.addUserScript(
        WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    #endif
  }

  private func style(width: CGFloat) -> BookPageStyle {
    let dark = scheme == .dark
    let paint = BookPageStyle.Paint(
      paper: "transparent", ink: Ink.ink.css(dark: dark) ?? "#1D1B18",
      muted: Ink.inkMuted.css(dark: dark) ?? "#6E6B66", well: Ink.nest.css(dark: dark) ?? "#F5F3EE", dark: dark)
    return look.book(paint: paint, width: width)
  }

  private func begin(width: CGFloat) async {
    guard reader == nil, width > 0 else { return }
    let contents: BookContents
    do throws(HostError) {
      contents = try await host.run(ReadBookContents(item: item.id))
    } catch {
      unreachable = Unreachable(error)
      return
    }
    let reader = BookReader(
      item: item.id, contents: contents, files: BookFiles(item: item.id, host: host), style: style(width: width))
    Self.fitToScreen(reader)
    reader.moved = { spot in
      saving?.cancel()
      saving = Task { [host, id = item.id, offline = mac?.isOffline == true] in
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled, !offline else { return }
        _ = try? await host.run(SaveReadingPosition(content: .item(id), position: .item(id, .spot(spot))))
      }
    }
    reader.finished = { [host, id = item.id] in Task { _ = try? await host.run(MarkRead(content: .item(id))) } }
    self.reader = reader
    var left = start
    if left == nil, let state = try? await host.run(ReadReadingState(content: .item(item.id))) {
      left = state.position
    }
    if case .item(_, .spot(let spot)) = left {
      await reader.open(at: spot)
    } else {
      await reader.open(at: nil)
    }
    if opening != .text { chrome.show() }
    contentsOpen = opening == .contents
    lookOpen = opening == .look
  }
}

/// The reader's web view, on the page's own paper.
private struct PageView: View {
  let reader: BookReader

  var body: some View {
    #if canImport(UIKit)
      WebHost(view: reader.webView)
    #else
      Color.clear
    #endif
  }
}

#if canImport(UIKit)
  private struct WebHost: UIViewRepresentable {
    let view: WKWebView

    func makeUIView(context: Context) -> WKWebView {
      view.isOpaque = false
      view.backgroundColor = .clear
      view.scrollView.isScrollEnabled = false
      return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}
  }
#endif
