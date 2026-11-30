import SwiftUI

/// The system's springs, and plain fades when motion is reduced.
enum Motion {
  /// Things that move into place: the tab thumb, a card going to the back.
  static func spring(reduced: Bool) -> Animation {
    reduced ? .easeInOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.28)
  }

  /// Pages that glide in and out.
  static func glide(reduced: Bool) -> Animation {
    reduced ? .easeInOut(duration: 0.2) : .smooth(duration: 0.5)
  }

  /// A small thing that springs, such as a box being ticked.
  static func snap(reduced: Bool) -> Animation {
    reduced ? .easeInOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0.4)
  }
}
