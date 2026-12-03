import Foundation
import Testing

@testable import LociMobileUI

struct ReadingMeasureTests {
  @Test func onAPhoneTheLinesRunToTheMarginsOnEachSide() {
    #expect(ReadingMeasure.side(in: 402) == ReadingMeasure.margin)
    #expect(ReadingMeasure.column(in: 402) == 402 - ReadingMeasure.margin * 2)
  }

  @Test func onAWideWindowTheLinesStopAtAComfortableLengthInTheMiddle() {
    let width: CGFloat = 1032
    let column = ReadingMeasure.column(in: width)
    let side = ReadingMeasure.side(in: width)

    #expect(column == ReadingMeasure.longest)
    #expect(side * 2 + column <= width)
    #expect(abs(side * 2 + column - width) <= 1)
  }
}
