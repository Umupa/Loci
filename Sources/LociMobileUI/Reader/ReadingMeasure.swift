import Foundation

/// How wide a reading's lines run: the window's width less a margin on each side, and on a wide window no more
/// than a comfortable line, centred.
enum ReadingMeasure {
  static let margin: CGFloat = 22
  static let longest: CGFloat = 660

  static func column(in width: CGFloat) -> CGFloat {
    min(max(width - margin * 2, 0), longest)
  }

  static func side(in width: CGFloat) -> CGFloat {
    max(((width - column(in: width)) / 2).rounded(.down), margin)
  }
}
