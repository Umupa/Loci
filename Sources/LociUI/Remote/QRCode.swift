import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// A QR code of a link, one pixel per module with a quiet margin, to be enlarged without smoothing.
enum QRCode {
  static func image(of text: String) -> CGImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(text.utf8)
    filter.correctionLevel = "M"
    guard let code = filter.outputImage else { return nil }
    return CIContext(options: [.useSoftwareRenderer: false]).createCGImage(code, from: code.extent)
  }
}
