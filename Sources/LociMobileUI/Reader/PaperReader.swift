import LociGlance
import LociModel
import SwiftUI

#if canImport(UIKit)
  import UIKit
  import WebKit
#endif

/// A paper read as its PDF, the pages scrolling under the bar, with the way back at the top left and keeping it on
/// this device at the top right. The PDF once seen stays readable with the Mac offline.
struct PaperReader: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.host) private var host
  @Environment(\.chromeInsets) private var insets
  let item: Item
  @State private var pdf: Result<Data, HostError>?

  var body: some View {
    ZStack(alignment: .top) {
      Backdrop()
      switch pdf {
      case .success(let data):
        PDFPages(data: data, top: insets.top + Metrics.chrome + 8)
          .ignoresSafeArea()
      case .failure(let error): ReaderNote(unreachable: Unreachable(error))
      case nil: ReaderNote(unreachable: nil)
      }
      ReaderBar(item: item) { shell.reading = nil }
        .padding(.horizontal, Metrics.gutter)
    }
    .task(id: item.id) { await fetch() }
  }

  private func fetch() async {
    do throws(HostError) {
      pdf = .success(try await host.run(ReadItemPDF(item: item.id)))
    } catch {
      pdf = .failure(error)
    }
  }
}

/// The system's own view of a PDF.
private struct PDFPages: View {
  let data: Data
  let top: CGFloat

  var body: some View {
    #if canImport(UIKit)
      PDFHost(data: data, top: top)
    #else
      Color.clear
    #endif
  }
}

#if canImport(UIKit)
  private struct PDFHost: UIViewRepresentable {
    let data: Data
    let top: CGFloat

    func makeUIView(context: Context) -> WKWebView {
      let view = WKWebView()
      view.isOpaque = false
      view.backgroundColor = .clear
      view.scrollView.contentInsetAdjustmentBehavior = .never
      view.scrollView.contentInset.top = top
      view.load(data, mimeType: "application/pdf", characterEncodingName: "", baseURL: URL(filePath: "/"))
      return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}
  }
#endif
