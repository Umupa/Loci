import LociGlance
import LociModel
import SwiftUI

#if canImport(UIKit)
  import PDFKit
  import UIKit
#endif

/// A paper read as its PDF, the pages starting under the bar, with the way back at the top left and keeping it on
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
        PDFPages(data: data)
          .padding(.top, insets.top + Metrics.chrome + 8)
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

/// PDFKit's view of a PDF, page after page on the reader's backdrop.
private struct PDFPages: View {
  let data: Data

  var body: some View {
    #if canImport(UIKit)
      PDFHost(data: data)
    #else
      Color.clear
    #endif
  }
}

#if canImport(UIKit)
  private struct PDFHost: UIViewRepresentable {
    let data: Data

    func makeUIView(context: Context) -> PDFView {
      let view = PDFView()
      view.autoScales = true
      view.displayMode = .singlePageContinuous
      view.backgroundColor = .clear
      view.document = PDFDocument(data: data)
      return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
  }
#endif
