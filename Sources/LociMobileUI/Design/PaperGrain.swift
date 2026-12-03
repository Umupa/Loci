import LociGlance
import SwiftUI

/// The fine grain pressed into the paper: a small square of noise, the same from one launch to the next, tiled
/// across the page. Drawn once; the page never redraws it as things scroll over it.
struct PaperGrain: Equatable {
  let side: Int
  /// How strongly each point of the square takes the grain's tone, row by row.
  let pixels: [UInt8]

  init(seed: UInt64, side: Int = 96) {
    self.side = side
    var state = seed
    pixels = (0..<side * side).map { _ in
      state &+= 0x9E37_79B9_7F4A_7C15
      var mixed = state
      mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
      mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
      return UInt8(truncatingIfNeeded: mixed ^ (mixed >> 31))
    }
  }

  static let paper = PaperGrain(seed: 0x4C6F_6369)

  /// The square as white seen through each point as much as the grain says, for a tone to be masked by.
  var image: CGImage? {
    let data = Data(pixels.flatMap { [$0, $0, $0, $0] }) as CFData
    guard let provider = CGDataProvider(data: data) else { return nil }
    return CGImage(
      width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
      decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }
}

/// The paper's grain across the whole of a view, in `Ink.grain`.
struct GrainLayer: View {
  private static let image = PaperGrain.paper.image

  var body: some View {
    if let image = Self.image {
      Rectangle().fill(Ink.grain)
        .mask {
          Image(decorative: image, scale: 2).resizable(resizingMode: .tile)
        }
        .allowsHitTesting(false)
    }
  }
}
