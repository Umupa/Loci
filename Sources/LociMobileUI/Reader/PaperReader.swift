import LociGlance
import LociModel
import SwiftUI

#if canImport(UIKit)
  import PDFKit
  import UIKit
#endif

/// A paper read as its PDF, its pages alone; a tap brings the bar with the way back and the title, scrolling puts
/// it away. The PDF once seen stays readable with the Mac offline.
struct PaperReader: View {
  @Environment(MobileShell.self) private var shell
  @Environment(\.host) private var host
  let item: Item
  @State private var pdf: Result<Data, HostError>?
  @State private var chrome = ReaderChrome()

  var body: some View {
    ZStack(alignment: .top) {
      Backdrop()
      switch pdf {
      case .success(let data):
        PDFPages(data: data, chrome: chrome)
          .ignoresSafeArea(edges: .bottom)
      case .failure(let error): ReaderNote(unreachable: Unreachable(error))
      case nil: ReaderNote(unreachable: nil)
      }
      ReaderBars(chrome: chrome, title: item.title, back: { shell.reading = nil })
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

/// PDFKit's view of a PDF, page after page on the reader's backdrop; a tap shows or hides the bar, scrolling
/// hides it.
private struct PDFPages: View {
  let data: Data
  let chrome: ReaderChrome

  var body: some View {
    #if canImport(UIKit)
      PDFHost(data: data, chrome: chrome)
    #else
      Color.clear
    #endif
  }
}

#if canImport(UIKit)
  private struct PDFHost: UIViewRepresentable {
    let data: Data
    let chrome: ReaderChrome

    func makeCoordinator() -> Coordinator { Coordinator(chrome: chrome) }

    func makeUIView(context: Context) -> PDFView {
      let view = PDFView()
      view.autoScales = true
      view.displayMode = .singlePageContinuous
      view.backgroundColor = .clear
      view.document = PDFDocument(data: data)
      let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
      tap.delegate = context.coordinator
      view.addGestureRecognizer(tap)
      let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
      pan.delegate = context.coordinator
      view.addGestureRecognizer(pan)
      return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
      let chrome: ReaderChrome

      init(chrome: ReaderChrome) {
        self.chrome = chrome
      }

      @objc func tap(_ recognizer: UITapGestureRecognizer) {
        guard let view = recognizer.view else { return }
        _ = chrome.tap(at: recognizer.location(in: view).x, in: view.bounds.width, turns: false)
      }

      @objc func pan(_ recognizer: UIPanGestureRecognizer) {
        if recognizer.state == .began { chrome.moved() }
      }

      func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
      ) -> Bool { true }
    }
  }
#endif
