import SwiftUI

/// A symbol in a ring, with an amber dot when something there has not been seen.
struct Stamp: View {
  let symbol: String
  var size: CGFloat = 22
  var unseen = false

  init(symbol: String, size: CGFloat = 22, unseen: Bool = false) {
    self.symbol = symbol
    self.size = size
    self.unseen = unseen
  }

  var body: some View {
    Image(systemName: symbol)
      .font(.system(size: size * 0.5, weight: .medium))
      .foregroundStyle(Ink.ink)
      .frame(width: size, height: size)
      .overlay(Circle().strokeBorder(Ink.ink, lineWidth: size > 40 ? 1.7 : 1.3))
      .overlay(alignment: .topTrailing) {
        if unseen {
          Circle().fill(Ink.accent).frame(width: size * 0.24, height: size * 0.24)
            .overlay(Circle().stroke(Ink.card, lineWidth: 2.5))
        }
      }
  }
}
