import SwiftUI
import VisionKit

/// The live camera, reading QR codes with VisionKit. The text of the codes in view is handed to `found` each
/// time what is recognized changes; the system's own guidance and highlights are off, because the pairing
/// screen draws its frame.
struct QRViewfinder: UIViewControllerRepresentable {
  let found: @MainActor (String) -> Void

  func makeUIViewController(context: Context) -> DataScannerViewController {
    let scanner = DataScannerViewController(
      recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .balanced,
      recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isPinchToZoomEnabled: true,
      isGuidanceEnabled: false, isHighlightingEnabled: false)
    try? scanner.startScanning()
    context.coordinator.reading = Self.reads(scanner, into: found)
    return scanner
  }

  func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

  static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
    coordinator.reading?.cancel()
    scanner.stopScanning()
  }

  func makeCoordinator() -> Coordinator {
    Coordinator()
  }

  @MainActor final class Coordinator {
    var reading: Task<Void, Never>?
  }

  static func reads(_ scanner: DataScannerViewController, into found: @escaping @MainActor (String) -> Void)
    -> Task<Void, Never>
  {
    Task { @MainActor in
      for await items in scanner.recognizedItems {
        for case .barcode(let code) in items {
          if let text = code.payloadStringValue { found(text) }
        }
      }
    }
  }
}
